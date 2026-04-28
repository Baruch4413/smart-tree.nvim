if vim.g.loaded_smart_tree then
  return
end
vim.g.loaded_smart_tree = true

vim.api.nvim_create_user_command("SmartTree", function(opts)
  local arg = opts.args
  if arg == "lsp" or arg == "grep" then
    require("smart-tree").config.mode = arg
    vim.notify("smart-tree: " .. arg .. " mode", vim.log.levels.INFO)
  else
    require("smart-tree").toggle()
  end
end, {
  nargs = "?",
  complete = function() return { "grep", "lsp" } end,
  desc = "Toggle Smart Tree buffer or set mode",
})
