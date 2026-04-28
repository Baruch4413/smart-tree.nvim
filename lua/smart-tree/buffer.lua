local M = {}

local bufnr = nil
local line_metadata = {}

local function ensure_buf()
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    return bufnr
  end

  bufnr = vim.api.nvim_create_buf(true, true)
  vim.api.nvim_buf_set_name(bufnr, "smart-tree")
  vim.bo[bufnr].buftype = "nofile"
  vim.bo[bufnr].swapfile = false
  vim.bo[bufnr].filetype = "smart-tree"

  return bufnr
end

local function setup_keymaps(km)
  vim.keymap.set("n", km.open, function()
    local meta = line_metadata[vim.api.nvim_win_get_cursor(0)[1]]
    if not meta or not meta.filepath then return end

    local cmd = meta.line_nr
      and ("edit +" .. meta.line_nr .. " " .. vim.fn.fnameescape(meta.filepath))
      or ("edit " .. vim.fn.fnameescape(meta.filepath))
    vim.cmd(cmd)
  end, { buffer = bufnr, nowait = true })

  vim.keymap.set("n", km.quit, function()
    M.hide()
  end, { buffer = bufnr, nowait = true })

  vim.keymap.set("n", km.toggle_mode, function()
    require("smart-tree").toggle_mode()
  end, { buffer = bufnr, nowait = true })

  vim.keymap.set("n", km.reset, function()
    require("smart-tree").reset()
  end, { buffer = bufnr, nowait = true })
end

function M.exists()
  return bufnr ~= nil and vim.api.nvim_buf_is_valid(bufnr)
end

function M.get_bufnr()
  return bufnr
end

function M.is_visible()
  if not M.exists() then return false end
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_buf(win) == bufnr then return true end
  end
  return false
end

function M.show(config)
  ensure_buf()
  setup_keymaps(config.keymaps)
  vim.api.nvim_win_set_buf(vim.api.nvim_get_current_win(), bufnr)
end

function M.hide()
  vim.cmd("bprevious")
end

function M.update(lines, metadata, highlights)
  if not M.exists() then return end
  vim.bo[bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].modifiable = false
  line_metadata = metadata
  local ns = vim.api.nvim_create_namespace("smart_tree")
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  for _, hl in ipairs(highlights) do
    vim.api.nvim_buf_add_highlight(bufnr, ns, hl.group, hl.line, hl.col_start, hl.col_end)
  end
end

return M
