local buffer = require("smart-tree.buffer")
local tree = require("smart-tree.tree")
local util = require("smart-tree.util")

local M = {}

local SEPARATOR = string.rep("━", 40)

local function collect_paths(history, current_file)
  local all_paths = {}
  local parent_paths = {}
  local by_file = {}

  for _, entry in ipairs(history) do
    by_file[entry.filepath] = entry
    table.insert(all_paths, entry.filepath)
    for _, ref in ipairs(entry.refs or {}) do
      table.insert(all_paths, ref.filepath)
      if entry.filepath == current_file then
        parent_paths[ref.filepath] = true
      end
    end
  end

  return all_paths, parent_paths, by_file
end

local function hl_for_file(filepath, current_file, parent_paths)
  if filepath == current_file then return "Bold" end
  if parent_paths[filepath] then return "String" end
  return "Directory"
end

function M.render(history, current_file, config)
  local lines = {}
  local metadata = {}
  local highlights = {}

  local function add(text, meta, hl_group, hl_col_start)
    table.insert(lines, text)
    local idx = #lines
    if meta then metadata[idx] = meta end
    if hl_group then
      table.insert(highlights, { line = idx - 1, col_start = hl_col_start or 0, col_end = -1, group = hl_group })
    end
  end

  local function add_entry_header(entry)
    local marker = entry.filepath == current_file and " ◀" or ""
    local hl = entry.filepath == current_file and "Bold" or "Comment"
    add(" " .. util.basename(entry.filepath) .. marker, { filepath = entry.filepath }, hl)
  end

  local all_paths, parent_paths, by_file = collect_paths(history, current_file)

  add(" smart-tree [" .. config.mode .. "]", nil, "Bold")
  add(SEPARATOR, nil, "NonText")
  add("")
  add(" References", nil, "Title")
  add("")

  if #history == 0 then
    add(" No files tracked", nil, "Comment")
  else
    local is_chained = {}
    for _, entry in ipairs(history) do
      for _, ref in ipairs(entry.refs or {}) do
        if by_file[ref.filepath] then
          is_chained[ref.filepath] = true
        end
      end
    end

    local rendered = {}
    local seen_refs = {}
    local block_count = 0

    local function render_refs(entry, depth, visited)
      for _, ref in ipairs(entry.refs or {}) do
        if not visited[ref.filepath] and not seen_refs[ref.filepath] then
          seen_refs[ref.filepath] = true
          local indent = string.rep("  ", depth)
          local marker = ref.filepath == current_file and " ◀" or ""
          local hl = hl_for_file(ref.filepath, current_file, parent_paths)

          add(indent .. " ↳ imported by " .. util.basename(ref.filepath) .. ":" .. ref.line_nr .. marker,
              { filepath = ref.filepath, line_nr = ref.line_nr }, hl, #indent + 1)

          local ref_entry = by_file[ref.filepath]
          if ref_entry then
            visited[ref.filepath] = true
            rendered[ref.filepath] = true
            render_refs(ref_entry, depth + 1, visited)
          end
        end
      end
    end

    -- Render roots (have refs, not chained) first, then remainder
    local ordered = {}
    for _, entry in ipairs(history) do
      if not is_chained[entry.filepath] and entry.refs and #entry.refs > 0 then
        table.insert(ordered, entry)
      end
    end
    for _, entry in ipairs(history) do
      if is_chained[entry.filepath] or not entry.refs or #entry.refs == 0 then
        table.insert(ordered, entry)
      end
    end

    for _, entry in ipairs(ordered) do
      if not rendered[entry.filepath] then
        if block_count > 0 then add("") end
        block_count = block_count + 1
        add_entry_header(entry)
        rendered[entry.filepath] = true
        seen_refs[entry.filepath] = true

        if not entry.refs then
          add("   No LSP available", nil, "Comment")
        elseif #entry.refs == 0 then
          add("   No upstream refs", nil, "Comment")
        else
          render_refs(entry, 1, { [entry.filepath] = true })
        end
      end
    end
  end

  add("")
  add(SEPARATOR, nil, "NonText")
  add(" File Tree", nil, "Title")
  add("")

  local tree_lines, tree_meta = tree.render(current_file, all_paths)
  for i, tl in ipairs(tree_lines) do
    local hl = tree_meta[i] and hl_for_file(tree_meta[i].filepath, current_file, parent_paths) or nil
    add(tl, tree_meta[i], hl)
  end

  buffer.update(lines, metadata, highlights)
end

return M
