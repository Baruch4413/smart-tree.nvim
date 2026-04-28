local M = {}

local LOG_PATH = vim.fn.stdpath("data") .. "/smart-tree.log"
local git_root_cache = nil
local barrel_cache = {}

local REEXPORT_PATTERNS = {
  "^%s*export%s+{.-}%s+from%s+",
  "^%s*export%s+type%s+{.-}%s+from%s+",
  "^%s*export%s+%*%s+from%s+",
  "^%s*export%s+%*%s+as%s+%w+%s+from%s+",
  "^%s*export%s+{%s*default%s+as%s+%w+%s*}%s+from%s+",
}

local KEYWORD_PATTERNS = {
  "^export%s+const%s+([%w_]+)",
  "^export%s+function%s+([%w_]+)",
  "^export%s+interface%s+([%w_]+)",
  "^export%s+type%s+([%w_]+)%s*=",
}

function M.log(msg)
  local f = io.open(LOG_PATH, "a")
  if f then
    f:write(os.date("%H:%M:%S ") .. msg .. "\n")
    f:close()
  end
end

function M.git_root()
  if git_root_cache then return git_root_cache end
  local result = vim.fn.systemlist("git rev-parse --show-toplevel")
  if vim.v.shell_error == 0 and result[1] then
    git_root_cache = result[1]
  end
  return git_root_cache
end

function M.basename(filepath)
  return vim.fn.fnamemodify(filepath, ":t")
end

function M.is_reexport_line(line)
  for _, pat in ipairs(REEXPORT_PATTERNS) do
    if line:match(pat) then return true end
  end
  return false
end

function M.is_barrel_file(filepath)
  if vim.fn.fnamemodify(filepath, ":t:r") ~= "index" then return false end
  if barrel_cache[filepath] ~= nil then return barrel_cache[filepath] end

  local f = io.open(filepath, "r")
  if not f then return false end

  local total, reexport_count = 0, 0
  for line in f:lines() do
    if line:match("%S") then
      total = total + 1
      if M.is_reexport_line(line) then reexport_count = reexport_count + 1 end
    end
    if total > 50 then break end
  end
  f:close()

  local is_barrel = total > 0 and (reexport_count / total) >= 0.8
  barrel_cache[filepath] = is_barrel
  return is_barrel
end

function M.is_consumer(filepath, line_text)
  return not M.is_reexport_line(line_text) and not M.is_barrel_file(filepath)
end

local function parse_exports(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local names = {}
  local positions = {}

  for i, line in ipairs(lines) do
    if M.is_reexport_line(line) then goto continue end

    local braced = line:match("^export%s+type%s+{(.+)}") or line:match("^export%s+{(.+)}")
    if braced then
      for name in braced:gmatch("([%w_]+)") do
        names[name] = true
        local col = line:find(name, line:find("{"), true)
        if col then
          table.insert(positions, { name = name, line = i - 1, col = col - 1, grouped = true })
        end
      end
    end

    for _, pat in ipairs(KEYWORD_PATTERNS) do
      local kw_name = line:match(pat)
      if kw_name then
        names[kw_name] = true
        local col = line:find(kw_name, 1, true)
        if col then
          table.insert(positions, { name = kw_name, line = i - 1, col = col - 1, grouped = false })
        end
        break
      end
    end

    ::continue::
  end

  return names, positions
end

function M.find_export_names(bufnr)
  local names = parse_exports(bufnr)
  return names
end

function M.find_export_positions(bufnr)
  local _, positions = parse_exports(bufnr)
  return positions
end

function M.read_file_line(filepath, line_nr)
  local f = io.open(filepath, "r")
  if not f then return nil end
  local i = 0
  for line in f:lines() do
    i = i + 1
    if i == line_nr then
      f:close()
      return line
    end
  end
  f:close()
  return nil
end

function M.sort_refs(refs)
  table.sort(refs, function(a, b)
    if a.filepath == b.filepath then return a.line_nr < b.line_nr end
    return a.filepath < b.filepath
  end)
end

function M.dedup_refs(refs)
  local seen = {}
  local result = {}
  for _, ref in ipairs(refs) do
    local key = ref.filepath .. ":" .. ref.line_nr
    if not seen[key] then
      seen[key] = true
      table.insert(result, ref)
    end
  end
  return result
end

return M
