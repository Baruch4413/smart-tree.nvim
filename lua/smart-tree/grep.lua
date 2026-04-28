local util = require("smart-tree.util")

local M = {}

local function find_search_dir(filepath)
  local dir = filepath
  for _ = 1, 20 do
    dir = vim.fn.fnamemodify(dir, ":h")
    if dir == "/" or dir == "" then break end
    if vim.fn.filereadable(dir .. "/package.json") == 1 then
      return dir
    end
  end
  return util.git_root() or vim.fn.fnamemodify(filepath, ":h")
end

local function run_grep_async(pattern, search_dir, callback)
  local stdout_data = {}
  local stdout = vim.uv.new_pipe()

  local handle
  handle = vim.uv.spawn("grep", {
    args = { "-rn", "--include=*.tsx", "--include=*.ts", "--include=*.jsx", "--include=*.js", "-E", pattern, search_dir },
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

  stdout:read_start(function(_, data)
    if data then table.insert(stdout_data, data) end
  end)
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
  local pattern = "from.*['\"].*" .. basename .. "['\"]"

  run_grep_async(pattern, search_dir, function(lines)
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

    local refs = vim.tbl_values(by_file)
    util.sort_refs(refs)
    callback(refs)
  end)
end

return M
