local M = {}

function M.setup(opts)
  M.out_buf, M.out_win = nil, nil
  M.in_buf, M.in_win = nil, nil

  M.history = {}

  local keymap = opts.keymap or '<leader>lm'
  vim.keymap.set('n', keymap, function()
    M.open_sidebar()
  end, { desc = 'Open LLM Sidebar' })
end

function M.open_sidebar()
  -- toggle: if output window exists, close both windows
  if M.out_win and vim.api.nvim_win_is_valid(M.out_win) then
    if M.in_win and vim.api.nvim_win_is_valid(M.in_win) then
      vim.api.nvim_win_close(M.in_win, true)
      M.in_win = nil
    end
    vim.api.nvim_win_close(M.out_win, true)
    M.out_win = nil
    return
  end

  -- create output buffer if needed
  if not M.out_buf or not vim.api.nvim_buf_is_valid(M.out_buf) then
    M.out_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[M.out_buf].buftype = 'nofile'
    vim.bo[M.out_buf].bufhidden = 'wipe'
    vim.api.nvim_buf_set_lines(M.out_buf, 0, -1, false, { 'LLM Sidebar', '==============', '' })
  end

  -- create input buffer if needed
  if not M.in_buf or not vim.api.nvim_buf_is_valid(M.in_buf) then
    M.in_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[M.in_buf].buftype = 'nofile'
    vim.bo[M.in_buf].bufhidden = 'wipe'
    vim.api.nvim_buf_set_lines(M.in_buf, 0, -1, false, { '> ' })
  end

  -- open output window in vertical split
  if not M.out_win or not vim.api.nvim_win_is_valid(M.out_win) then
    vim.cmd('vsplit')
    M.out_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(M.out_win, M.out_buf)
    vim.api.nvim_win_set_width(M.out_win, math.floor(vim.o.columns * 0.3))

    vim.api.nvim_win_set_option(M.out_win, 'wrap', true)
    vim.api.nvim_win_set_option(M.out_win, 'linebreak', true)
    vim.api.nvim_win_set_option(M.out_win, 'breakindent', true)
    vim.api.nvim_win_set_option(M.out_win, 'number', false)
    vim.api.nvim_win_set_option(M.out_win, 'relativenumber', false)
    vim.api.nvim_win_set_option(M.out_win, 'signcolumn', 'no')
  end

  -- open input buffer at bottom of out_win
  if not M.in_win or not vim.api.nvim_win_is_valid(M.in_win) then
    vim.cmd('split')
    M.in_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(M.in_win, M.in_buf)
    vim.api.nvim_win_set_height(M.in_win, 5)

    vim.api.nvim_win_set_option(M.in_win, 'wrap', true)
    vim.api.nvim_win_set_option(M.in_win, 'linebreak', true)
    vim.api.nvim_win_set_option(M.in_win, 'breakindent', true)
    vim.api.nvim_win_set_option(M.in_win, 'number', false)
    vim.api.nvim_win_set_option(M.in_win, 'relativenumber', false)
    vim.api.nvim_win_set_option(M.in_win, 'signcolumn', 'no')

    -- focus input
    vim.api.nvim_set_current_win(M.in_win)
    vim.api.nvim_win_set_cursor(M.in_win, { 1, 2 })
    vim.cmd('startinsert')

    -- Enter key to send input
    vim.api.nvim_buf_set_keymap(
      M.in_buf,
      'i',
      '<CR>',
      [[<C-\><C-N>:lua require'nvim-llm'.send_input()<CR>]],
      { noremap = true, silent = true }
    )
  end
end

function M.send_input()
  -- get all lines from input buffer
  local user_text_lines = vim.api.nvim_buf_get_lines(M.in_buf, 0, -1, false)
  if #user_text_lines == 0 then
    return
  end

  -- remove '> ' prefix from first line only
  user_text_lines[1] = user_text_lines[1]:gsub('^>%s*', '')

  -- join lines with newline for the model (history)
  local user_text = table.concat(user_text_lines, '\n')

  -- ignore empty input
  if user_text:match('^%s*$') then
    return
  end

  -- append user message to history
  table.insert(M.history, { role = 'user', content = user_text })

  -- append user message to output buffer safely, splitting lines
  local lines_to_append = { 'User >' }
  for _, line in ipairs(user_text_lines) do
    table.insert(lines_to_append, '  ' .. line) -- indent all user lines
  end
  table.insert(lines_to_append, '') -- blank line after user

  vim.api.nvim_buf_set_lines(M.out_buf, -1, -1, false, lines_to_append)

  -- reset input buffer
  vim.api.nvim_buf_set_lines(M.in_buf, 0, -1, false, { '> ' })
  vim.api.nvim_win_set_cursor(M.in_win, { 1, 2 })
  vim.api.nvim_set_current_win(M.in_win)
  vim.cmd('startinsert')

  -- streaming assistant response
  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)
  local handle
  local assistant_content = ''
  local model_name = 'Assistant'
  handle = vim.loop.spawn('curl', {
    args = {
      '-s',
      '-N',
      '-X',
      'POST',
      'http://localhost:8000/chat/chat',
      '-H',
      'Content-Type: application/json',
      '-d',
      vim.fn.json_encode({ messages = M.history, model = 'mistral' }),
    },
    stdio = { nil, stdout, stderr },
  }, function(code, signal)
    stdout:close()
    stderr:close()
    handle:close()

    -- append assistant final entry to history
    if assistant_content ~= '' then
      table.insert(M.history, { role = 'assistant', content = assistant_content })
    end

    -- scroll to bottom at end
    vim.schedule(function()
      if M.out_win and vim.api.nvim_win_is_valid(M.out_win) then
        vim.api.nvim_win_set_cursor(M.out_win, { vim.api.nvim_buf_line_count(M.out_buf), 0 })
      end
    end)
  end)

  stdout:read_start(function(err, data)
    assert(not err, err)
    if not data then
      return
    end

    vim.schedule(function()
      local line_count = vim.api.nvim_buf_line_count(M.out_buf)
      local last_line = vim.api.nvim_buf_get_lines(M.out_buf, line_count - 1, line_count, false)[1]
        or ''

      -- first chunk: add header if needed
      if assistant_content == '' then
        vim.api.nvim_buf_set_lines(M.out_buf, -1, -1, false, { model_name .. ' >' })
        last_line = ''
        line_count = line_count + 1
      end

      -- append chunk
      if data:sub(-1) == '\n' then
        vim.api.nvim_buf_set_lines(
          M.out_buf,
          line_count - 1,
          line_count,
          false,
          { last_line .. data:sub(1, -2) }
        )
        vim.api.nvim_buf_set_lines(M.out_buf, -1, -1, false, { '' })
      else
        vim.api.nvim_buf_set_lines(
          M.out_buf,
          line_count - 1,
          line_count,
          false,
          { last_line .. data }
        )
      end

      -- scroll to bottom
      if M.out_win and vim.api.nvim_win_is_valid(M.out_win) then
        vim.api.nvim_win_set_cursor(M.out_win, { vim.api.nvim_buf_line_count(M.out_buf), 0 })
      end

      assistant_content = assistant_content .. data
    end)
  end)

  stderr:read_start(function(err, data)
    if err then
      print('[stderr error]', err)
    end
    if data then
      print('[stderr]', data)
    end
  end)
end

-- automatically exit insert mode when in out buffer
vim.api.nvim_create_autocmd({ 'BufEnter', 'InsertEnter', 'WinEnter' }, {
  callback = function()
    if vim.api.nvim_get_current_buf() == M.out_buf and vim.fn.mode():match('[iIcR]') then
      vim.cmd('stopinsert')
    end
  end,
})

return M
