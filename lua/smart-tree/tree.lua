local util = require("smart-tree.util")

local M = {}

local function find_common_ancestor(paths)
  if #paths <= 1 then
    return vim.fn.fnamemodify(paths[1] or "", ":h")
  end

  local parts = vim.tbl_map(function(p) return vim.split(p, "/", { plain = true }) end, paths)
  local common = {}

  for i = 1, #parts[1] do
    local seg = parts[1][i]
    for j = 2, #parts do
      if not parts[j][i] or parts[j][i] ~= seg then
        return table.concat(common, "/")
      end
    end
    table.insert(common, seg)
  end

  return table.concat(common, "/")
end

local function build_tree(relative_paths)
  local root = {}
  for _, entry in ipairs(relative_paths) do
    local segments = vim.split(entry.rel, "/", { plain = true })
    local node = root
    for i, seg in ipairs(segments) do
      if i == #segments then
        node[seg] = { _file = true, _path = entry.abs, _current = entry.current }
      else
        node[seg] = node[seg] or {}
        node = node[seg]
      end
    end
  end
  return root
end

local function render_node(node, prefix, lines, metadata)
  local entries = {}
  for name, child in pairs(node) do
    if not vim.startswith(name, "_") then
      table.insert(entries, { name = name, node = child, is_file = child._file == true })
    end
  end

  table.sort(entries, function(a, b)
    if a.is_file ~= b.is_file then return not a.is_file end
    return a.name < b.name
  end)

  for i, entry in ipairs(entries) do
    local is_last = (i == #entries)
    local connector = is_last and "└── " or "├── "
    local child_prefix = prefix .. (is_last and "    " or "│   ")

    if entry.is_file then
      local marker = entry.node._current and " ◀" or ""
      table.insert(lines, prefix .. connector .. entry.name .. marker)
      metadata[#lines] = { filepath = entry.node._path }
    else
      table.insert(lines, prefix .. connector .. entry.name .. "/")
      render_node(entry.node, child_prefix, lines, metadata)
    end
  end
end

function M.render(current_file, all_paths)
  local deduped = {}
  local seen = {}
  for _, p in ipairs(all_paths) do
    if not seen[p] then
      seen[p] = true
      table.insert(deduped, p)
    end
  end
  all_paths = deduped

  if #all_paths == 0 then
    return { " (empty)" }, {}
  end

  local ancestor = find_common_ancestor(all_paths)
  if vim.fn.isdirectory(ancestor) == 0 then
    ancestor = vim.fn.fnamemodify(ancestor, ":h")
  end

  local git_root = util.git_root() or ""
  local relative_paths = {}
  for _, abs in ipairs(all_paths) do
    table.insert(relative_paths, {
      abs = abs,
      rel = abs:sub(#ancestor + 2),
      current = (abs == current_file),
    })
  end

  local short_root = ancestor
  if git_root ~= "" and vim.startswith(ancestor, git_root) then
    short_root = ancestor:sub(#git_root + 2)
  end

  local lines = { " " .. (short_root ~= "" and short_root .. "/" or "./") }
  local metadata = {}

  render_node(build_tree(relative_paths), " ", lines, metadata)
  return lines, metadata
end

return M
