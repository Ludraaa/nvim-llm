local M = {}

local sidebar = require('nvim-llm.ui.sidebar')

function M.setup(opts)
  opts = opts or {}

  local keymap = opts.keymap or '<leader>lm'
  vim.keymap.set('n', keymap, function()
    sidebar.open_sidebar()
  end, { desc = 'Open LLM Sidebar' })
end

return M
