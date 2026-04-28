local buffer = require("smart-tree.buffer")
local renderer = require("smart-tree.renderer")

local M = {}

local config = {
  auto_refresh = true,
  debounce_ms = 150,
  lsp_timeout_ms = 3000,
  max_history = 20,
  mode = "lsp",
  keymaps = {
    open = "<CR>",
    quit = "q",
    toggle_mode = "m",
    reset = "R",
  },
}

local last_file = nil
local debounce_timer = nil
local history = {}

M.config = config

local function get_backend()
  return require("smart-tree." .. config.mode)
end

local function is_trackable_buf(bufnr)
  if vim.bo[bufnr].buftype ~= "" then return false end
  if vim.api.nvim_buf_get_name(bufnr) == "" then return false end
  if buffer.exists() and bufnr == buffer.get_bufnr() then return false end
  return true
end

local function history_upsert(filepath, refs)
  for i, entry in ipairs(history) do
    if entry.filepath == filepath then
      table.remove(history, i)
      break
    end
  end

  table.insert(history, 1, { filepath = filepath, refs = refs })

  while #history > config.max_history do
    table.remove(history)
  end
end

local function refresh(bufnr, force)
  local filepath = vim.api.nvim_buf_get_name(bufnr)
  if not force and filepath == last_file then return end
  last_file = filepath

  get_backend().get_upstream_references(bufnr, config.lsp_timeout_ms, function(refs)
    history_upsert(filepath, refs)
    renderer.render(history, filepath, config)
  end)
end

function M.reset()
  history = {}
  last_file = nil

  local prev = vim.fn.bufnr("#")
  if prev > 0 and is_trackable_buf(prev) then
    refresh(prev, true)
  else
    renderer.render(history, "", config)
  end
end

local function on_buf_enter()
  local bufnr = vim.api.nvim_get_current_buf()
  if not is_trackable_buf(bufnr) then return end
  if not buffer.exists() then return end

  if debounce_timer then debounce_timer:stop() end
  debounce_timer = vim.defer_fn(function() refresh(bufnr) end, config.debounce_ms)
end

function M.toggle()
  if buffer.is_visible() then
    buffer.hide()
    return
  end

  buffer.show(config)
  local prev = vim.fn.bufnr("#")
  if prev > 0 and is_trackable_buf(prev) then
    last_file = nil
    refresh(prev)
  end
end

function M.toggle_mode()
  config.mode = config.mode == "lsp" and "grep" or "lsp"
  last_file = nil

  local prev = vim.fn.bufnr("#")
  if prev > 0 and is_trackable_buf(prev) then
    refresh(prev, true)
  end
  vim.notify("smart-tree: " .. config.mode .. " mode", vim.log.levels.INFO)
end

function M.setup(opts)
  config = vim.tbl_deep_extend("force", config, opts or {})

  if config.auto_refresh then
    vim.api.nvim_create_autocmd("BufEnter", {
      group = vim.api.nvim_create_augroup("SmartTree", { clear = true }),
      callback = on_buf_enter,
    })
  end
end

return M
