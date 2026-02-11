local M = {}

local commands = { '!session', '!model', '!delete' }

function M:is_available()
  --local llm = require('nvim-llm')
  --return vim.api.nvim_get_current_buf() == llm.in_buf
  return true
end

function M:get_trigger_characters()
  return { '!' }
end

function M:complete(params, callback)
  local llm = require('nvim-llm')
  local line = params.context.cursor_before_line or ''

  -- remove the "> " prompt if present
  if line:sub(1, 2) == '> ' then
    line = line:sub(3)
  end

  -- only trigger when line starts with !
  if not line:match('^!') then
    callback({})
    return
  end

  local prefix = line
  local items = {}

  for _, cmd in ipairs(commands) do
    if cmd:sub(1, #prefix) == prefix then
      table.insert(items, { label = cmd })
    end
  end

  callback(items)
end

require('cmp').register_source('llmCMD', M)
