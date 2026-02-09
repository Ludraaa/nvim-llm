local M = {}

-- default model
M.current_model = 'mistral'
M.current_session = nil
M.history = {}

-- whether the model is currently responding
M.ready = true

function M.setup(opts)
  M.out_buf, M.out_win = nil, nil
  M.in_buf, M.in_win = nil, nil

  local keymap = opts.keymap or '<leader>lm'
  vim.keymap.set('n', keymap, function()
    M.open_sidebar()
  end, { desc = 'Open LLM Sidebar' })
end

-- open the main sidebar
function M.open_sidebar()
  -- toggle sidebar
  if M.out_win and vim.api.nvim_win_is_valid(M.out_win) then
    if M.in_win and vim.api.nvim_win_is_valid(M.in_win) then
      vim.api.nvim_win_close(M.in_win, true)
      M.in_win = nil
    end
    vim.api.nvim_win_close(M.out_win, true)
    M.out_win = nil
    return
  end

  -- create output buffer
  if not M.out_buf or not vim.api.nvim_buf_is_valid(M.out_buf) then
    M.out_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[M.out_buf].filetype = 'markdown'
    vim.bo[M.out_buf].buftype = 'nofile'
    vim.bo[M.out_buf].bufhidden = 'wipe'
    vim.api.nvim_buf_set_lines(M.out_buf, 0, -1, false, {
      'LLM Sidebar',
      '==============',
      '',
    })
  end

  -- create input buffer
  if not M.in_buf or not vim.api.nvim_buf_is_valid(M.in_buf) then
    M.in_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[M.in_buf].buftype = 'nofile'
    vim.bo[M.in_buf].bufhidden = 'wipe'
    vim.api.nvim_buf_set_lines(M.in_buf, 0, -1, false, { '> ' })
  end

  -- open output window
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

  -- open input window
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

    vim.api.nvim_set_current_win(M.in_win)
    vim.api.nvim_win_set_cursor(M.in_win, { 1, 2 })
    vim.cmd('startinsert')

    -- callbacks:
    -- disable insert mode in out_buf
    vim.api.nvim_create_autocmd({ 'BufEnter', 'WinEnter', 'InsertEnter' }, {
      buffer = M.out_buf,
      callback = function()
        vim.schedule(function()
          vim.cmd('stopinsert') -- force normal mode
          if M.out_win then
            -- move cursor to the right by one
            local row, col = unpack(vim.api.nvim_win_get_cursor(M.out_win))
            vim.api.nvim_win_set_cursor(M.out_win, { row, col + 1 })
          end
        end)
      end,
    })
    -- enforce cursor and reset input in insert mode only
    for _, event in ipairs({ 'InsertCharPre', 'CursorMovedI', 'TextChangedI' }) do
      vim.api.nvim_create_autocmd(event, {
        buffer = M.in_buf,
        callback = function()
          vim.schedule(function()
            -- only act if in insert mode
            if not vim.fn.mode():match('[iIcR]') then
              return
            end

            local row, col = unpack(vim.api.nvim_win_get_cursor(M.in_win))
            local line = vim.api.nvim_buf_get_lines(M.in_buf, 0, 1, false)[1] or ''

            -- if first line too short, reset
            if #line < 3 then
              M.reset_input()
              return
            end

            -- prevent cursor from going left of '> '
            if row == 1 and col < 3 then
              vim.api.nvim_win_set_cursor(M.in_win, { 1, 3 })
            end
          end)
        end,
      })
    end
    -- go to the right of '> ' when entering insert mode with no prompt typed yet
    vim.api.nvim_create_autocmd('InsertEnter', {
      buffer = M.in_buf,
      callback = function()
        vim.schedule(function()
          -- get the first line of input buffer
          local line = vim.api.nvim_buf_get_lines(M.in_buf, 0, 1, false)[1] or ''
          if #line < 3 then
            M.reset_input()
          end
        end)
      end,
    })

    vim.api.nvim_buf_set_keymap(
      M.in_buf,
      'i',
      '<CR>',
      [[<C-\><C-N>:lua require'nvim-llm'.send_input()<CR>]],
      { noremap = true, silent = true }
    )
  end

  M.reset_input()

  -- start default session if not set
  if not M.current_session then
    M.current_session = 'session_' .. os.time()
    M.history = {}
  end
end

-- send input from prompt
function M.send_input()
  -- return if the model is still responding
  if not M.ready then
    local row, col = unpack(vim.api.nvim_win_get_cursor(M.in_win))
    -- move cursor to the right by one
    vim.api.nvim_win_set_cursor(M.in_win, { row, col + 1 })
    -- because this goes to the left by one
    vim.cmd('startinsert')
    return
  end

  M.ready = false

  local user_lines = vim.api.nvim_buf_get_lines(M.in_buf, 0, -1, false)
  if #user_lines == 0 then
    return
  end

  user_lines[1] = user_lines[1]:gsub('^>%s*', '')
  local user_text = table.concat(user_lines, '\n')
  if user_text:match('^%s*$') then
    return
  end

  -- handle slash commands
  if user_text:match('^/model') then
    M.open_model_selector()
    vim.api.nvim_buf_set_lines(M.in_buf, 0, -1, false, { '> ' })
    return
  elseif user_text:match('^/session') then
    M.open_session_selector()
    vim.api.nvim_buf_set_lines(M.in_buf, 0, -1, false, { '> ' })
    return
  end

  -- normal message
  table.insert(M.history, { role = 'user', content = user_text })

  -- append to output buffer
  local to_append = { 'User >' }
  for _, line in ipairs(user_lines) do
    table.insert(to_append, '  ' .. line)
  end
  table.insert(to_append, '')
  vim.api.nvim_buf_set_lines(M.out_buf, -1, -1, false, to_append)

  M.reset_input()

  -- streaming assistant
  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)
  local assistant_content = ''
  local assistant_line_index = nil
  local model_name = M.current_model
  local is_first_chunk = true

  local handle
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
      vim.fn.json_encode({ messages = M.history, model = M.current_model }),
    },
    stdio = { nil, stdout, stderr },
  }, function()
    stdout:close()
    stderr:close()
    handle:close()
    if assistant_content ~= '' then
      table.insert(M.history, { role = 'assistant', content = assistant_content })
    end
    vim.schedule(function()
      if M.out_win and vim.api.nvim_win_is_valid(M.out_win) then
        vim.api.nvim_win_set_cursor(M.out_win, { vim.api.nvim_buf_line_count(M.out_buf), 0 })
      end

      --set model to ready
      M.ready = true
    end)
  end)

  stdout:read_start(function(err, data)
    assert(not err, err)
    if not data then
      return
    end

    vim.schedule(function()
      if is_first_chunk then
        vim.api.nvim_buf_set_lines(M.out_buf, -1, -1, false, {
          model_name .. ' >',
          '',
        })
        assistant_line_index = vim.api.nvim_buf_line_count(M.out_buf)
        is_first_chunk = false
      end

      -- split chunk into lines
      local parts = vim.split(data, '\n', { plain = true })
      local current_line = vim.api.nvim_buf_get_lines(
        M.out_buf,
        assistant_line_index - 1,
        assistant_line_index,
        false
      )[1] or ' '

      -- append first line
      vim.api.nvim_buf_set_lines(
        M.out_buf,
        assistant_line_index - 1,
        assistant_line_index,
        false,
        { current_line .. parts[1] }
      )

      -- append remaining lines
      if #parts > 1 then
        local new_lines = {}
        for i = 2, #parts do
          table.insert(new_lines, ' ' .. parts[i])
        end
        vim.api.nvim_buf_set_lines(
          M.out_buf,
          assistant_line_index,
          assistant_line_index,
          false,
          new_lines
        )
        assistant_line_index = assistant_line_index + #new_lines
      end

      assistant_content = assistant_content .. data

      if M.out_win and vim.api.nvim_win_is_valid(M.out_win) then
        vim.api.nvim_win_set_cursor(M.out_win, { vim.api.nvim_buf_line_count(M.out_buf), 0 })
      end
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

function M.reset_input()
  -- reset input
  vim.api.nvim_buf_set_lines(M.in_buf, 0, -1, false, { '> ' })
  vim.cmd('startinsert')
  vim.api.nvim_win_set_cursor(M.in_win, { 1, 3 })
  vim.api.nvim_set_current_win(M.in_win)
end

-- model selector popup
function M.open_model_selector()
  -- fetch JSON from backend
  local ok, res =
    pcall(vim.fn.json_decode, vim.fn.system('curl -s http://localhost:8000/ollama/list'))
  if not ok or type(res) ~= 'table' then
    print('Failed to fetch models')
    return
  end

  -- extract keys (model names)
  local models = {}
  for model_name, _ in pairs(res) do
    table.insert(models, model_name)
  end

  -- optional: sort alphabetically
  table.sort(models)

  -- show in a popup
  vim.ui.select(models, { prompt = 'Select Model:' }, function(choice)
    if choice then
      M.current_model = choice
      vim.api.nvim_buf_set_lines(M.out_buf, -1, -1, false, { 'Selected Model: ' .. choice, '' })
    end
  end)
end

-- session selector popup
function M.open_session_selector()
  local ok, sessions =
    pcall(vim.fn.json_decode, vim.fn.system('curl -s http://localhost:8000/chat/sessions'))
  if not ok or not sessions then
    return
  end

  local options = { '<new>' }
  vim.list_extend(options, sessions)

  vim.ui.select(options, { prompt = 'Select Session:', kind = 'session' }, function(choice)
    if choice then
      if choice == '<new>' then
        M.current_session = 'session_' .. os.time()
        M.history = {}
      else
        M.current_session = choice
        local hist = vim.fn.json_decode(
          vim.fn.system("curl -s 'http://localhost:8000/chat/load?path=" .. choice .. "'")
        )
        if hist then
          M.history = hist
        end
      end
      vim.api.nvim_buf_set_lines(
        M.out_buf,
        -1,
        -1,
        false,
        { 'Loaded Session: ' .. M.current_session, '' }
      )
    end
  end)
end

return M
