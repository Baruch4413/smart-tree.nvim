local util = require("smart-tree.util")

local M = {}

local function get_lsp_client(bufnr)
  local clients = vim.lsp.get_clients({ bufnr = bufnr, method = "textDocument/references" })
  return clients[1]
end

local function make_params(bufnr, line, col)
  return {
    textDocument = vim.lsp.util.make_text_document_params(bufnr),
    position = { line = line, character = col },
  }
end

local function query_references(client, bufnr, line, col, current_filepath, callback)
  local params = vim.tbl_extend("force", make_params(bufnr, line, col), {
    context = { includeDeclaration = false },
  })

  client:request("textDocument/references", params, function(err, result)
    if err or not result then
      callback({})
      return
    end

    local external = {}
    for _, ref in ipairs(result) do
      local ref_path = vim.uri_to_fname(ref.uri)
      if ref_path ~= current_filepath then
        local line_text = util.read_file_line(ref_path, ref.range.start.line + 1) or ""
        if util.is_consumer(ref_path, line_text) then
          table.insert(external, { filepath = ref_path, line_nr = ref.range.start.line + 1 })
        end
      end
    end
    callback(external)
  end, bufnr)
end

local function get_references_at(client, bufnr, pos, current_filepath, callback)
  if not pos.grouped then
    query_references(client, bufnr, pos.line, pos.col, current_filepath, callback)
    return
  end

  client:request("textDocument/definition", make_params(bufnr, pos.line, pos.col), function(err, result)
    if err or not result or #result == 0 then
      query_references(client, bufnr, pos.line, pos.col, current_filepath, callback)
      return
    end

    local def = result[1]
    local def_path = vim.uri_to_fname(def.uri or def.targetUri)
    if def_path ~= current_filepath then
      query_references(client, bufnr, pos.line, pos.col, current_filepath, callback)
      return
    end

    local def_range = def.range or def.targetSelectionRange
    query_references(client, bufnr, def_range.start.line, def_range.start.character, current_filepath, callback)
  end, bufnr)
end

local function find_barrel_index(filepath)
  local dir = vim.fn.fnamemodify(filepath, ":h")
  for _, ext in ipairs({ ".ts", ".tsx" }) do
    local index_path = dir .. "/index" .. ext
    if vim.fn.filereadable(index_path) == 1 then
      return index_path
    end
  end
  return nil
end

local function collect_refs(client, bufnr, exports, current_filepath, timeout_ms, callback)
  if #exports == 0 then
    callback({})
    return
  end

  local all_refs = {}
  local pending = #exports
  local timed_out = false

  local timer = vim.uv.new_timer()
  timer:start(timeout_ms, 0, vim.schedule_wrap(function()
    if pending > 0 then
      timed_out = true
      timer:stop()
      timer:close()
      callback(util.dedup_refs(all_refs))
    end
  end))

  for _, exp in ipairs(exports) do
    get_references_at(client, bufnr, exp, current_filepath, function(refs)
      if timed_out then return end

      vim.list_extend(all_refs, refs)
      pending = pending - 1

      if pending == 0 then
        timer:stop()
        timer:close()
        all_refs = util.dedup_refs(all_refs)
        util.sort_refs(all_refs)
        callback(all_refs)
      end
    end)
  end
end

function M.get_upstream_references(bufnr, timeout_ms, callback)
  local client = get_lsp_client(bufnr)
  if not client then
    callback(nil)
    return
  end

  local current_filepath = vim.api.nvim_buf_get_name(bufnr)
  local exports = util.find_export_positions(bufnr)

  if #exports == 0 then
    callback({})
    return
  end

  collect_refs(client, bufnr, exports, current_filepath, timeout_ms, function(refs)
    if refs and #refs > 0 then
      callback(refs)
      return
    end

    if not find_barrel_index(current_filepath) then
      callback(refs or {})
      return
    end

    local grep = require("smart-tree.grep")
    grep.get_upstream_references(bufnr, timeout_ms, function(grep_refs)
      callback(grep_refs or {})
    end)
  end)
end

return M
