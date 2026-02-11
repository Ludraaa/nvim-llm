return {
  {
    'hrsh7th/nvim-cmp',
    opts = function(_, opts)
      local cmp = require('cmp')
      -- prepend your custom source for paths
      opts.sources = cmp.config.sources({
        { name = 'llmCMD', group_index = 1 }, -- path source for input buffer of llm chat
      }, opts.sources) -- keep all default sources

      -- optionally override other options
      opts.completion = { autocomplete = false }

      return opts
    end,
  },
}
