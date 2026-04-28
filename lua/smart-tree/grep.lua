local util = require("smart-tree.util")

local M = {}

local function find_search_dir(filepath)
  local root = util.git_root()
  if root then return root end

  local dir = filepath
  for _ = 1, 20 do
    dir = vim.fn.fnamemodify(dir, ":h")
    if dir == "/" or dir == "" then break end
    if vim.fn.filereadable(dir .. "/package.json") == 1 then
      return dir
    end
  end
  return vim.fn.fnamemodify(filepath, ":h")
end

local function run_grep_async(pattern, search_dir, callback)
  local stdout_data = {}
  local stdout = vim.uv.new_pipe()

  local handle, err
  handle, err = vim.uv.spawn("grep", {
    args = { "-rn", "--exclude-dir=node_modules", "--include=*.tsx", "--include=*.ts", "--include=*.jsx", "--include=*.js", "-E", pattern, search_dir },
    stdio = { nil, stdout, nil },
  }, function(code)
    stdout:close()
    handle:close()
    vim.schedule(function()
      if code ~= 0 then
        callback({})
        return
      end
      callback(vim.split(table.concat(stdout_data), "\n", { trimempty = true }))
    end)
  end)

  if not handle then
    util.log("grep spawn failed: " .. (err or "unknown"))
    callback({})
    return
  end

  stdout:read_start(function(_, data)
    if data then table.insert(stdout_data, data) end
  end)
end

local function parse_grep_results(lines, current_filepath, export_names)
  local by_file = {}
  for _, line in ipairs(lines) do
    local file, lnum, content = line:match("^(.+):(%d+):(.*)")
    if file and file ~= current_filepath and not by_file[file] then
      if util.is_consumer(file, content) then
        for name in pairs(export_names) do
          if line:find(name, 1, true) then
            by_file[file] = { filepath = file, line_nr = tonumber(lnum) }
            break
          end
        end
      end
    end
  end
  return by_file
end

function M.get_upstream_references(bufnr, _, callback)
  local current_filepath = vim.api.nvim_buf_get_name(bufnr)
  local export_names = util.find_export_names(bufnr)

  if not next(export_names) then
    callback({})
    return
  end

  local basename = vim.fn.fnamemodify(current_filepath, ":t:r")
  local search_dir = find_search_dir(current_filepath)
  local path_pattern = "from.*['\"].*" .. basename .. "['\"]"

  run_grep_async(path_pattern, search_dir, function(lines)
    local by_file = parse_grep_results(lines, current_filepath, export_names)

    if next(by_file) then
      local refs = vim.tbl_values(by_file)
      util.sort_refs(refs)
      callback(refs)
      return
    end

    local name_list = {}
    for name in pairs(export_names) do
      table.insert(name_list, name)
    end
    local name_pattern = table.concat(name_list, "|")

    run_grep_async(name_pattern, search_dir, function(name_lines)
      local name_by_file = parse_grep_results(name_lines, current_filepath, export_names)
      local refs = vim.tbl_values(name_by_file)
      util.sort_refs(refs)
      callback(refs)
    end)
  end)
end

return M
