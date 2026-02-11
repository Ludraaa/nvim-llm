local M = {}

-- default model
M.current_model = 'mistral'

-- session data
M.current_session = nil
M.current_session_name = nil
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

function M.get_project_root()
  -- try git root first
  local git_root = vim.fn.systemlist('git rev-parse --show-toplevel')[1]
  if git_root and git_root ~= '' then
    return git_root
  end
  -- fallback: current buffer directory
  return vim.fn.expand('%:p:h')
end

function M.resolve_file_path(input_name)
  -- if user already gave a path, respect it
  if input_name:match('/') then
    local abs = vim.fn.fnamemodify(input_name, ':p')
    if vim.fn.filereadable(abs) == 1 then
      return abs, ''
    else
      return nil
    end
  end

  -- otherwise search from project root
  local root = M.get_project_root()
  local matches = vim.fn.globpath(root, '**/' .. input_name, false, true)

  if #matches == 0 then
    return nil, 'ERROR: No matching files found..'
  end

  if #matches > 1 then
    return nil,
      'ERROR: Multiple matches for ['
        .. input_name
        .. ']:\n'
        .. table.concat(matches, '\n')
        .. '\nPlease provide an explicit path.'
  end

  return matches[1]
end

function M.read_file(input_name)
  local resolved, err = M.resolve_file_path(input_name)
  if not resolved then
    return nil, err
  end

  local ok, lines = pcall(vim.fn.readfile, resolved)
  if not ok then
    return nil, '[ERROR: cannot read file ' .. resolved .. ']'
  end

  return table.concat(lines, '\n'), nil
end

-- extract [filename] references from user text
function M.extract_file_refs(text)
  local refs = {}
  for fname in text:gmatch('%[(.-)%]') do
    table.insert(refs, fname)
  end
  return refs
end

-- build prompt from user input including any [filename] references
function M.build_prompt(user_text)
  local file_refs = M.extract_file_refs(user_text)
  if #file_refs == 0 then
    return user_text -- no file refs, just return text
  end

  local prompt_parts = { user_text }
  for _, fname in ipairs(file_refs) do
    local f, err = M.read_file(fname)
    if not f then
      vim.notify(err, vim.log.levels.ERROR, { timeout = 10000 })
      return nil
    end
    table.insert(prompt_parts, string.format('\n---\n[%s]:\n%s', fname, f))
  end
  return table.concat(prompt_parts, '\n')
end

-- unified append to output buffer (handles history dump and streaming)
function M.append_to_out_buf(role, content_lines)
  local lines_to_append = { role .. ' >' }
  for _, line in ipairs(content_lines) do
    table.insert(lines_to_append, '  ' .. line)
  end
  table.insert(lines_to_append, '')
  vim.api.nvim_buf_set_lines(M.out_buf, -1, -1, false, lines_to_append)
  if M.out_win and vim.api.nvim_win_is_valid(M.out_win) then
    vim.api.nvim_win_set_cursor(M.out_win, { vim.api.nvim_buf_line_count(M.out_buf), 0 })
  end
end

function M.set_header()
  vim.api.nvim_buf_set_lines(M.out_buf, 0, -1, false, {
    'LLM Sidebar',
    '==============',
    '',
  })
end

-- gets the current session from the backend
function M.get_session()
  -- load history of active session
  local cmd = {
    'curl',
    '-s',
    '-X',
    'GET',
    '-H',
    'Content-Type: application/json',
    '-d',
    vim.fn.json_encode({ session_id = M.current_session }),
    'http://localhost:8000/chat/session',
  }

  local ok, res = pcall(function()
    local output = vim.fn.system(cmd)
    return vim.fn.json_decode(output)
  end)

  if not ok or type(res) ~= 'table' then
    vim.notify('Failed to fetch history')
    return
  end

  M.history = res['messages']
  M.current_session_name = res['name']

  if res['model'] ~= M.current_model then
    M.current_model = res['model']
    -- guard unassigned model
    if not M.current_model then
      M.current_model = 'mistral'
    end
    vim.notify('Using last used model: ' .. (M.current_model or 'mistral'))
  end
  vim.notify('Loaded Session: ' .. (M.current_session_name or 'New Session'))
end

-- dumps the locally saved history (preferably gotten from M.get_session()) into the out buffer
function M.dump_history()
  M.set_header()
  -- guard
  if not M.history then
    M.history = {}
  end
  -- dump history into out_buf using unified function
  for _, msg in ipairs(M.history) do
    local content_lines = {}
    if type(msg.content) == 'string' then
      content_lines = vim.split(msg.content, '\n', { plain = true })
    elseif type(msg.content) == 'table' then
      content_lines = msg.content
    end
    M.append_to_out_buf(msg.role, content_lines)
  end
end

-- open the main sidebar
function M.open_sidebar()
  -- toggle sidebar
  if M.out_win and vim.api.nvim_win_is_valid(M.out_win) then
    if M.in_win and vim.api.nvim_win_is_valid(M.in_win) then
      if not M.ready then
        vim.notify('Cannot close sidebar while model is responding.')
        return
      end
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
  end

  -- create input buffer
  if not M.in_buf or not vim.api.nvim_buf_is_valid(M.in_buf) then
    M.in_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[M.in_buf].buftype = 'nofile'
    vim.bo[M.in_buf].bufhidden = 'wipe'
    vim.api.nvim_buf_set_lines(M.in_buf, 0, -1, false, { '> ' })

    -- set enter keymap
    vim.keymap.set('i', '<CR>', function()
      require('nvim-llm').send_input()
    end, { buffer = M.in_buf })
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
  end

  M.reset_input()

  -- start default session if not set
  if not M.current_session then
    M.current_session = 'session_' .. os.time() .. '.json'
    M.history = {}
    -- just for header
    M.dump_history()
  else
    --get active session and dump into out_buf
    M.get_session()
    M.dump_history()
  end
end

function M.send_input()
  if not M.ready then
    vim.notify('Model still responding..')
    local row, col = unpack(vim.api.nvim_win_get_cursor(M.in_win))
    vim.api.nvim_win_set_cursor(M.in_win, { row, col + 1 })
    vim.cmd('startinsert')
    return
  end

  local user_lines = vim.api.nvim_buf_get_lines(M.in_buf, 0, -1, false)
  if #user_lines == 0 then
    return
  end
  user_lines[1] = user_lines[1]:gsub('^>%s*', '')
  local user_text = table.concat(user_lines, '\n')
  if user_text:match('^%s*$') then
    return
  end

  -- special commands
  if user_text:match('^!model') or user_text:match('^!m') then
    M.open_model_selector()
    return
  elseif user_text:match('^!session') or user_text:match('^!s') then
    M.open_session_selector()
    return
  elseif user_text:match('^!delete') or user_text:match('^d') then
    M.open_deletion_selector()
    return
  end

  -- assemble prompt using file references
  local prompt = M.build_prompt(user_text)

  -- do not send on error
  if not prompt then
    return
  end

  -- mark model as busy
  M.ready = false

  -- append user input to history
  table.insert(M.history, { role = 'user', content = user_text })
  M.append_to_out_buf('User', user_lines)
  M.reset_input()

  -- stream assistant response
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
      vim.fn.json_encode({
        session_id = M.current_session,
        message = prompt, -- use full prompt with files
        model = M.current_model,
      }),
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
        vim.api.nvim_buf_set_lines(M.out_buf, -1, -1, false, { model_name .. ' >', '' })
        assistant_line_index = vim.api.nvim_buf_line_count(M.out_buf)
        is_first_chunk = false
      end

      local parts = vim.split(data, '\n', { plain = true })
      local current_line = vim.api.nvim_buf_get_lines(
        M.out_buf,
        assistant_line_index - 1,
        assistant_line_index,
        false
      )[1] or ' '
      vim.api.nvim_buf_set_lines(
        M.out_buf,
        assistant_line_index - 1,
        assistant_line_index,
        false,
        { current_line .. parts[1] }
      )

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
  vim.api.nvim_buf_set_lines(M.in_buf, 0, -1, false, { '> ' })
  vim.cmd('startinsert')
  vim.api.nvim_win_set_cursor(M.in_win, { 1, 3 })
  vim.api.nvim_set_current_win(M.in_win)
end

-- model selector popup
function M.open_model_selector()
  local ok, res =
    pcall(vim.fn.json_decode, vim.fn.system('curl -s http://localhost:8000/ollama/list'))
  if not ok or type(res) ~= 'table' then
    return
  end

  local models = {}
  for model_name, _ in pairs(res) do
    table.insert(models, model_name)
  end
  table.sort(models)

  vim.ui.select(models, { prompt = 'Select Model:' }, function(choice)
    if not choice then
      M.ready = true
      M.reset_input()
      return
    end
    M.current_model = choice
    vim.notify('Selected Model: ' .. choice)

    M.reset_input()
    M.ready = true
  end)
end

-- session selector popup
function M.open_session_selector()
  local ok, sessions_data =
    pcall(vim.fn.json_decode, vim.fn.system('curl -s http://localhost:8000/chat/sessions'))
  if not ok or not sessions_data then
    return
  end

  -- map display name -> filename
  local display_to_file = {}
  local display_names = {}

  for _, session in ipairs(sessions_data) do
    local display_name = session['name']
    local filename = session['filename']
    display_to_file[display_name] = filename
    table.insert(display_names, display_name)
  end

  -- options for the user
  local options = { 'New Session' }
  vim.list_extend(options, display_names)

  vim.ui.select(options, { prompt = 'Select Session:' }, function(choice)
    if not choice then
      M.ready = true
      M.reset_input()
      return
    end
    if choice == 'New Session' then
      M.current_session = 'session_' .. os.time() .. '.json'
      M.history = {}
    else
      -- map back to filename
      local filename = display_to_file[choice]
      M.current_session = filename
      M.get_session()
    end

    M.dump_history()
    M.reset_input()
    M.ready = true
  end)
end

-- deletion selector popup
function M.open_deletion_selector()
  local ok, sessions_data =
    pcall(vim.fn.json_decode, vim.fn.system('curl -s http://localhost:8000/chat/sessions'))
  if not ok or not sessions_data then
    vim.notify('Failed to fetch sessions for deletion')
    return
  end

  -- map display name -> filename
  local display_to_file = {}
  local display_names = {}

  for _, session in ipairs(sessions_data) do
    local display_name = session['name']
    local filename = session['filename']
    display_to_file[display_name] = filename
    table.insert(display_names, display_name)
  end

  local function show_popup()
    vim.ui.select(
      display_names,
      { prompt = 'Select sessions to delete (Esc to quit):' },
      -- user pressed escape
      function(choice)
        if not choice then
          M.reset_input()
          M.ready = true
          return
        end

        local filename = display_to_file[choice]
        if not filename then
          vim.notify('Invalid selection')
          return
        end

        -- mark current session if deleted
        if filename == M.current_session then
          M.current_session = nil
        end

        -- call deletion endpoint
        local delete_cmd = string.format(
          [[
curl -s -X DELETE http://localhost:8000/chat/session \
     -H "Content-Type: application/json" \
     -d '{"session_id": "%s"}'
]],
          filename
        )
        local ok, _ = pcall(vim.fn.system, delete_cmd)
        if ok then
          vim.notify('Deleted session: ' .. choice)
          -- remove deleted session from lists
          for i, name in ipairs(display_names) do
            if name == choice then
              table.remove(display_names, i)
              break
            end
          end
          display_to_file[choice] = nil

          -- show popup again or start fresh if none left
          if #display_names > 0 then
            show_popup()
          else
            vim.notify('No more sessions to delete')
            M.current_session = 'session_' .. os.time() .. '.json'
            M.history = {}
            M.dump_history()
            M.reset_input()
            M.ready = true
          end
        else
          vim.notify('Failed to delete session: ' .. choice)
        end
      end
    )
  end

  show_popup()
end

return M
