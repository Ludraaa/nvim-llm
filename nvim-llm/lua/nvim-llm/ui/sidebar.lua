local Sidebar = {}

local session = require('nvim-llm.core.session')
local files = require('nvim-llm.core.files')
local review = require('nvim-llm.ui.review')

-- buffers
Sidebar.out_buf = nil
Sidebar.in_buf = nil

-- windows
Sidebar.out_win = nil
Sidebar.in_win = nil

-- appends model output (or history) to output buffer
function Sidebar.append_to_out_buf(role, content_lines)
  --accumulate content
  local lines_to_append = { role .. ' >' }
  for _, line in ipairs(content_lines) do
    table.insert(lines_to_append, '  ' .. line)
  end
  table.insert(lines_to_append, '')

  -- write to buffer
  vim.api.nvim_buf_set_lines(Sidebar.out_buf, -1, -1, false, lines_to_append)

  -- move cursor
  if Sidebar.out_win and vim.api.nvim_win_is_valid(Sidebar.out_win) then
    vim.api.nvim_win_set_cursor(
      Sidebar.out_win,
      { vim.api.nvim_buf_line_count(Sidebar.out_buf), 0 }
    )
  end
end

-- prints the default header to the output buffer
function Sidebar.set_header()
  vim.api.nvim_buf_set_lines(Sidebar.out_buf, 0, -1, false, {
    'LLM Sidebar',
    '==============',
    '',
  })
end

-- dumps the session history into the output buffer
function Sidebar.dump_history()
  -- first, set default header at the top
  Sidebar.set_header()
  -- guard
  if not session.history then
    session.history = {}
  end

  -- accumulate history content
  for _, msg in ipairs(session.history) do
    local content_lines = {}
    if type(msg.content) == 'string' then
      content_lines = vim.split(msg.content, '\n', { plain = true })
    elseif type(msg.content) == 'table' then
      content_lines = msg.content
    end

    -- write to buffer
    Sidebar.append_to_out_buf(msg.role, content_lines)
  end
end

-- open the main sidebar
function Sidebar.open_sidebar()
  -- already open -> close
  if Sidebar.out_win and vim.api.nvim_win_is_valid(Sidebar.out_win) then
    if Sidebar.in_win and vim.api.nvim_win_is_valid(Sidebar.in_win) then
      -- forbid closing if model is currently outputting
      if not session.ready then
        vim.notify('Cannot close sidebar while model is responding.')
        return
      end
      vim.api.nvim_win_close(Sidebar.in_win, true)
      Sidebar.in_win = nil
    end
    vim.api.nvim_win_close(Sidebar.out_win, true)
    Sidebar.out_win = nil
    return
  end

  -- create output buffer
  if not Sidebar.out_buf or not vim.api.nvim_buf_is_valid(Sidebar.out_buf) then
    Sidebar.out_buf = vim.api.nvim_create_buf(false, true)
    -- properties
    vim.bo[Sidebar.out_buf].filetype = 'markdown'
    vim.bo[Sidebar.out_buf].buftype = 'nofile'
    vim.bo[Sidebar.out_buf].bufhidden = 'wipe'
  end

  -- create input buffer
  if not Sidebar.in_buf or not vim.api.nvim_buf_is_valid(Sidebar.in_buf) then
    Sidebar.in_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[Sidebar.in_buf].buftype = 'nofile'
    vim.bo[Sidebar.in_buf].bufhidden = 'wipe'
    vim.api.nvim_buf_set_lines(Sidebar.in_buf, 0, -1, false, { '> ' })

    -- set enter keymap to send input
    vim.keymap.set('i', '<CR>', function()
      Sidebar.send_input()
    end, { buffer = Sidebar.in_buf }) -- only valid in input buffer
  end

  -- open output window
  if not Sidebar.out_win or not vim.api.nvim_win_is_valid(Sidebar.out_win) then
    vim.cmd('vsplit')
    Sidebar.out_win = vim.api.nvim_get_current_win()
    -- properties
    vim.api.nvim_win_set_buf(Sidebar.out_win, Sidebar.out_buf)
    vim.api.nvim_win_set_width(Sidebar.out_win, math.floor(vim.o.columns * 0.3))
    vim.api.nvim_win_set_option(Sidebar.out_win, 'wrap', true)
    vim.api.nvim_win_set_option(Sidebar.out_win, 'linebreak', true)
    vim.api.nvim_win_set_option(Sidebar.out_win, 'breakindent', true)
    vim.api.nvim_win_set_option(Sidebar.out_win, 'number', false)
    vim.api.nvim_win_set_option(Sidebar.out_win, 'relativenumber', false)
    vim.api.nvim_win_set_option(Sidebar.out_win, 'signcolumn', 'no')
  end

  -- open input window
  if not Sidebar.in_win or not vim.api.nvim_win_is_valid(Sidebar.in_win) then
    vim.cmd('split')
    Sidebar.in_win = vim.api.nvim_get_current_win()
    -- properties
    vim.api.nvim_win_set_buf(Sidebar.in_win, Sidebar.in_buf)
    vim.api.nvim_win_set_height(Sidebar.in_win, 5)
    vim.api.nvim_win_set_option(Sidebar.in_win, 'wrap', true)
    vim.api.nvim_win_set_option(Sidebar.in_win, 'linebreak', true)
    vim.api.nvim_win_set_option(Sidebar.in_win, 'breakindent', true)
    vim.api.nvim_win_set_option(Sidebar.in_win, 'number', false)
    vim.api.nvim_win_set_option(Sidebar.in_win, 'relativenumber', false)
    vim.api.nvim_win_set_option(Sidebar.in_win, 'signcolumn', 'no')

    -- default to input mode
    vim.api.nvim_set_current_win(Sidebar.in_win)
    vim.api.nvim_win_set_cursor(Sidebar.in_win, { 1, 2 })
    vim.cmd('startinsert')

    -- callbacks:
    -- disable entering insert mode in out_buf
    vim.api.nvim_create_autocmd({ 'BufEnter', 'WinEnter', 'InsertEnter' }, {
      buffer = Sidebar.out_buf,
      callback = function()
        vim.schedule(function()
          vim.cmd('stopinsert') -- force normal mode
          if Sidebar.out_win then
            -- move cursor to the right by one, as pressing input mode moves it to the left by one
            local row, col = unpack(vim.api.nvim_win_get_cursor(Sidebar.out_win))
            vim.api.nvim_win_set_cursor(Sidebar.out_win, { row, col + 1 })
          end
        end)
      end,
    })
    -- enforce cursor and reset input in insert mode only
    for _, event in ipairs({ 'InsertCharPre', 'CursorMovedI', 'TextChangedI' }) do
      vim.api.nvim_create_autocmd(event, {
        buffer = Sidebar.in_buf,
        callback = function()
          vim.schedule(function()
            -- only act if in insert mode
            if not vim.fn.mode():match('[iIcR]') then
              return
            end

            local row, col = unpack(vim.api.nvim_win_get_cursor(Sidebar.in_win))
            local line = vim.api.nvim_buf_get_lines(Sidebar.in_buf, 0, 1, false)[1] or ''

            -- if first line too short, reset
            if #line < 3 then
              Sidebar.reset_input()
              return
            end

            -- prevent cursor from going left of '> '
            if row == 1 and col < 3 then
              vim.api.nvim_win_set_cursor(Sidebar.in_win, { 1, 3 })
            end
          end)
        end,
      })
    end
    -- go to the right of '> ' when entering insert mode with no prompt typed yet
    vim.api.nvim_create_autocmd('InsertEnter', {
      buffer = Sidebar.in_buf,
      callback = function()
        vim.schedule(function()
          -- get the first line of input buffer
          local line = vim.api.nvim_buf_get_lines(Sidebar.in_buf, 0, 1, false)[1] or ''
          -- cursor is inside of '> ', -> reset
          if #line < 3 then
            Sidebar.reset_input()
          end
        end)
      end,
    })
  end

  Sidebar.reset_input()

  -- start default session if not set
  if not session.current_session then
    session.current_session = 'session_' .. os.time() .. '.json'
    session.history = {}
    -- this only prints the header as our history is empty
    Sidebar.dump_history()
  else
    --get active session and dump into out_buf
    session.get_session()
    Sidebar.dump_history()
  end
end

-- function to check backend health / status
function Sidebar.check_health()
  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)

  local output = ''
  local handle

  handle = vim.loop.spawn('curl', {
    args = {
      '-s',
      '-X',
      'GET',
      'http://localhost:8000/health',
    },
    stdio = { nil, stdout, stderr },
  }, function()
    stdout:close()
    stderr:close()
    handle:close()

    vim.schedule(function()
      local backend_msg = 'Backend: unreachable'
      if output ~= '' then
        local ok, resp = pcall(vim.fn.json_decode, output)
        if ok and resp then
          backend_msg = 'Backend: ' .. vim.inspect(resp)
        end
      end

      -- now check ollama
      Sidebar._check_ollama_health(backend_msg)
    end)
  end)

  stdout:read_start(function(err, data)
    if not err and data then
      output = output .. data
    end
  end)
end

function Sidebar._check_ollama_health(backend_msg)
  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)

  local output = ''
  local handle

  handle = vim.loop.spawn('curl', {
    args = {
      '-s',
      '-X',
      'GET',
      'http://localhost:8000/ollama/health',
    },
    stdio = { nil, stdout, stderr },
  }, function()
    stdout:close()
    stderr:close()
    handle:close()

    vim.schedule(function()
      local ollama_msg = 'Ollama: unreachable'
      if output ~= '' then
        local ok, resp = pcall(vim.fn.json_decode, output)
        if ok and resp then
          ollama_msg = 'Ollama: ' .. vim.inspect(resp)
        end
      end

      vim.notify(backend_msg, vim.log.levels.INFO)
      vim.notify(ollama_msg, vim.log.levels.INFO)
      Sidebar.reset_input()
    end)
  end)

  stdout:read_start(function(err, data)
    if not err and data then
      output = output .. data
    end
  end)
end

function Sidebar.append_message_progress(msg)
  -- strip ANSI codes first
  local clean_msg = msg:gsub('\27%[[0-9;]*[mKHF]', '')

  -- split into lines
  local lines = vim.split(clean_msg, '\n', { plain = true })

  -- remove previous progress lines
  local buf_line_count = vim.api.nvim_buf_line_count(Sidebar.out_buf)
  if buf_line_count > 2 then
    vim.api.nvim_buf_set_lines(Sidebar.out_buf, buf_line_count - #lines, buf_line_count, false, {})
  end

  -- append the new lines
  Sidebar.append_to_out_buf('System', lines)
end

-- function to pull an ollama model
function Sidebar.pull(model)
  vim.notify('Pulling model: ' .. model, vim.log.levels.INFO)

  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)

  local handle

  handle = vim.loop.spawn('curl', {
    args = {
      '-N', -- no buffering
      '-X',
      'GET',
      'http://localhost:8000/ollama/pull/' .. model,
    },
    stdio = { nil, stdout, stderr },
  }, function(code)
    stdout:close()
    stderr:close()
    handle:close()

    vim.schedule(function()
      if code == 0 then
        Sidebar.append_message_progress('✔ Pull finished: ' .. model)
      else
        Sidebar.append_message_progress('✖ Pull failed')
        Sidebar.reset_input()
      end

      session.ready = true
    end)
  end)

  -- stream stdout
  stdout:read_start(function(err, data)
    if err then
      return
    end
    if data then
      vim.schedule(function()
        for line in data:gmatch('[^\r\n]+') do
          Sidebar.append_message_progress(line)
        end
      end)
    end
  end)

  -- stream stderr (optional)
  stderr:read_start(function(err, data)
    if err then
      return
    end
    if data then
      vim.schedule(function()
        Sidebar.append_message_progress('ERR: ' .. data)
      end)
    end
  end)
end

-- function to handle deleting an ollama model
function Sidebar.deleteModel(model)
  if not model or model == '' then
    vim.notify('No model specified for deletion', vim.log.levels.WARN)
    return
  end

  vim.notify('Deleting model: ' .. model, vim.log.levels.INFO)

  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)

  local output = ''
  local handle

  handle = vim.loop.spawn('curl', {
    args = {
      '-s',
      '-X',
      'DELETE',
      'http://localhost:8000/ollama/delete/' .. model,
    },
    stdio = { nil, stdout, stderr },
  }, function(code)
    stdout:close()
    stderr:close()
    handle:close()

    vim.schedule(function()
      if code == 0 then
        vim.notify('✔ Model deleted: ' .. model, vim.log.levels.INFO)
      else
        vim.notify('✖ Failed to delete model: ' .. model, vim.log.levels.ERROR)
      end
    end)
  end)

  stdout:read_start(function(err, data)
    if not err and data then
      output = output .. data
    end
  end)

  stderr:read_start(function(err, data)
    if not err and data then
      output = output .. data
    end
  end)
end

-- handles sending the input buffer contents to the backend
function Sidebar.send_input()
  -- model/session not ready yet
  if not session.ready then
    vim.notify('Model still responding..')
    local row, col = unpack(vim.api.nvim_win_get_cursor(Sidebar.in_win))
    vim.api.nvim_win_set_cursor(Sidebar.in_win, { row, col + 1 })
    vim.cmd('startinsert')
    return
  end

  -- do not send if input is empty
  local user_lines = vim.api.nvim_buf_get_lines(Sidebar.in_buf, 0, -1, false)
  if #user_lines == 0 then
    return
  end

  -- accumulate input
  user_lines[1] = user_lines[1]:gsub('^>%s*', '')
  local user_text = table.concat(user_lines, '\n')
  if user_text:match('^%s*$') then
    return
  end

  -- handle special commands
  if user_text:match('^/model') then
    Sidebar.open_model_selector()
    return
  elseif user_text:match('^/session') then
    Sidebar.open_session_selector()
    return
  elseif user_text:match('^/delete') then
    Sidebar.open_deletion_selector()
    return
  elseif user_text:match('^/health') then
    Sidebar.check_health()
    return
  elseif user_text:match('^/pull') then
    -- extract model name after "/pull"
    local model = user_text:match('^/pull%s+(.+)$')

    if not model or model == '' then
      vim.notify('Usage: /pull <model-name>', vim.log.levels.WARN)
      return
    end
    session.ready = false
    Sidebar.reset_input()
    Sidebar.pull(vim.trim(model))
    return
  elseif user_text:match('^/removeModel') then
    Sidebar.remove_model_selector()
    return
  elseif user_text:match('^/') and not user_text:match('/code') then
    vim.notify('Unknown command..', vim.log.levels.WARN)
    return
  end

  -- assemble prompt using file references
  local file_data = files.build_prompt(user_text)
  if file_data == 1 then
    return
  end

  local mode = 'chat'

  -- detect /code command
  if user_text:match('^/code') then
    mode = 'code'
    local file_refs = files.extract_file_refs(user_text)
    -- assert at least one file reference
    if #file_refs == 0 then
      vim.notify('ERROR: /code requires at least one [filename] reference', vim.log.levels.ERROR)
      return
    end
  end

  -- mark model as busy
  session.ready = false

  -- append user input to history and sidebar
  table.insert(session.history, { role = 'user', content = user_text }) --possibly useless now

  Sidebar.append_to_out_buf('User', user_lines)
  Sidebar.reset_input()

  if mode == 'code' then
    Sidebar.llm_code(user_text, file_data)
  else
    Sidebar.llm_chat(user_text, file_data)
  end
end

-- resets the input buffer to the desired '> '
function Sidebar.reset_input()
  vim.api.nvim_buf_set_lines(Sidebar.in_buf, 0, -1, false, { '> ' })
  vim.cmd('startinsert')
  vim.api.nvim_win_set_cursor(Sidebar.in_win, { 1, 3 })
  vim.api.nvim_set_current_win(Sidebar.in_win)
end

-- streaming chat request to backend's /chat/chat endpoint
function Sidebar.llm_chat(prompt, file_data)
  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)
  local assistant_content = ''
  local assistant_line_index = nil
  local model_name = session.current_model
  local is_first_chunk = true

  -- for async streaming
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
        session_id = session.current_session,
        message = prompt,
        files = file_data,
        model = session.current_model,
      }),
    },
    stdio = { nil, stdout, stderr },
  }, function()
    stdout:close()
    stderr:close()
    handle:close()

    -- append to history (maybe not needed)
    if assistant_content ~= '' then
      table.insert(session.history, { role = 'assistant', content = assistant_content })
    end

    -- mark model as ready
    vim.schedule(function()
      session.ready = true
    end)
  end)

  -- stdout of the async backend request
  stdout:read_start(function(err, data)
    assert(not err, err)
    if not data then
      return
    end

    vim.schedule(function()
      -- append role header on first chunk
      if is_first_chunk then
        vim.api.nvim_buf_set_lines(Sidebar.out_buf, -1, -1, false, { model_name .. ' >', '' })
        assistant_line_index = vim.api.nvim_buf_line_count(Sidebar.out_buf)
        is_first_chunk = false
      end

      -- split incoming data on \n
      local parts = vim.split(data, '\n', { plain = true })

      -- get current line in progress or start a new one
      local current_line = vim.api.nvim_buf_get_lines(
        Sidebar.out_buf,
        assistant_line_index - 1,
        assistant_line_index,
        false
      )[1] or ' '

      -- append newest received part to the end
      vim.api.nvim_buf_set_lines(
        Sidebar.out_buf,
        assistant_line_index - 1,
        assistant_line_index,
        false,
        { current_line .. parts[1] }
      )

      -- actually paste to output buffer
      if #parts > 1 then
        local new_lines = {}
        for i = 2, #parts do
          table.insert(new_lines, ' ' .. parts[i])
        end
        vim.api.nvim_buf_set_lines(
          Sidebar.out_buf,
          assistant_line_index,
          assistant_line_index,
          false,
          new_lines
        )
        assistant_line_index = assistant_line_index + #new_lines
      end

      assistant_content = assistant_content .. data

      -- force cursor to follow (probably soften this later to allow scrolling and only force follow if not scrolling)
      if Sidebar.out_win and vim.api.nvim_win_is_valid(Sidebar.out_win) then
        vim.api.nvim_win_set_cursor(
          Sidebar.out_win,
          { vim.api.nvim_buf_line_count(Sidebar.out_buf), 0 }
        )
      end
    end)
  end)

  -- stderr of the asnc backend request
  stderr:read_start(function(err, data)
    if err then
      print('[stderr error]', err)
    end
    if data then
      print('[stderr]', data)
    end
  end)
end

-- function to handle code requests to the backend
function Sidebar.llm_code(prompt, file_data)
  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)

  local output = ''
  local handle

  -- async backend request
  handle = vim.loop.spawn('curl', {
    args = {
      '-s',
      '-X',
      'POST',
      'http://localhost:8000/chat/code',
      '-H',
      'Content-Type: application/json',
      '-d',
      vim.fn.json_encode({
        session_id = session.current_session,
        message = prompt,
        files = file_data,
        model = session.current_model,
      }),
    },
    stdio = { nil, stdout, stderr },
  }, function()
    stdout:close()
    stderr:close()
    handle:close()

    vim.schedule(function()
      if output ~= '' then
        local ok, resp = pcall(vim.fn.json_decode, output)
        if not ok or type(resp) ~= 'table' then
          vim.notify('Invalid JSON from /code response', vim.log.levels.ERROR)
          session.ready = true
          return
        end

        -- append assistant message
        if resp.message and resp.message ~= '' then
          Sidebar.append_to_out_buf(
            session.current_model,
            vim.split(resp.message, '\n', { plain = true })
          )
        end

        -- check edits
        if resp.edits and #resp.edits > 0 then
          for _, edit in ipairs(resp.edits) do
            -- sanity check: required fields
            if not edit.file_name or not edit.to_replace or edit.content == nil then
              vim.notify(
                'Edit missing required fields: ' .. vim.inspect(edit),
                vim.log.levels.ERROR
              )
            end
          end

          -- Start review popup
          review.review_code_edits(resp.edits)
        else
          vim.notify('No file edits in /code response')
        end
      else
        vim.notify('No response from /chat/code', vim.log.levels.WARN)
      end

      session.ready = true
    end)
  end)

  stdout:read_start(function(err, data)
    assert(not err, err)
    if data then
      output = output .. data
    end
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

-- popups ------------------------------------------------------------------------------

-- model selector popup
function Sidebar.open_model_selector()
  -- get list from backend
  local ok, res =
    pcall(vim.fn.json_decode, vim.fn.system('curl -s http://localhost:8000/ollama/list'))
  if not ok or type(res) ~= 'table' then
    return
  end

  -- collect models
  local models = {}
  for model_name, _ in pairs(res) do
    table.insert(models, model_name)
  end
  table.sort(models)

  -- open selection popup
  vim.ui.select(models, { prompt = 'Select Model:' }, function(choice)
    if not choice then
      session.ready = true
      sidebar.reset_input()
      return
    end
    session.current_model = choice
    vim.notify('Selected Model: ' .. choice)

    Sidebar.reset_input()
    session.ready = true
  end)
end

-- session selector popup
function Sidebar.open_session_selector()
  -- query backend for sessions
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

  -- selection popup
  vim.ui.select(options, { prompt = 'Select Session:' }, function(choice)
    if not choice then
      session.ready = true
      sidebar.reset_input()
      return
    end
    if choice == 'New Session' then
      session.current_session = 'session_' .. os.time() .. '.json'
      session.history = {}
    else
      -- map back to filename
      local filename = display_to_file[choice]
      session.current_session = filename
      session.get_session()
    end

    Sidebar.dump_history()
    Sidebar.reset_input()
    session.ready = true
  end)
end

-- deletion selector popup
function Sidebar.open_deletion_selector()
  -- call backend for available sessions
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

  -- show selection popup
  local function show_popup()
    vim.ui.select(
      display_names,
      { prompt = 'Select sessions to delete (Esc to quit):' },
      -- user pressed escape
      function(choice)
        if not choice then
          Sidebar.reset_input()
          session.ready = true
          return
        end

        local filename = display_to_file[choice]
        if not filename then
          vim.notify('Invalid selection')
          return
        end

        -- mark current session if deleted
        if filename == session.current_session then
          session.current_session = nil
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

          -- show popup again or start fresh session if none left to delete
          if #display_names > 0 then
            show_popup()
          else
            vim.notify('No more sessions to delete')
            session.current_session = 'session_' .. os.time() .. '.json'
            session.history = {}
            Sidebar.dump_history()
            Sidebar.reset_input()
            session.ready = true
          end
        else
          vim.notify('Failed to delete session: ' .. choice)
        end
      end
    )
  end

  show_popup()
end

-- single model deletion popup
function Sidebar.remove_model_selector()
  -- get list of models from backend
  local ok, res =
    pcall(vim.fn.json_decode, vim.fn.system('curl -s http://localhost:8000/ollama/list'))
  if not ok or type(res) ~= 'table' then
    vim.notify('Failed to fetch model list', vim.log.levels.ERROR)
    return
  end

  -- collect model names
  local models = {}
  for model_name, _ in pairs(res) do
    table.insert(models, model_name)
  end
  table.sort(models)

  -- open selection popup
  vim.ui.select(models, { prompt = 'Select model to delete:' }, function(choice)
    if not choice then
      Sidebar.reset_input()
      return
    end

    vim.notify('Deleting model: ' .. choice, vim.log.levels.INFO)

    -- reset to base model if current model was deleted
    if session.current_model == choice then
      session.current_model = 'mistral:instruct'
    end
    -- call deletion endpoint
    local delete_cmd = string.format(
      [[
curl -s -X DELETE http://localhost:8000/ollama/delete/%s
]],
      vim.fn.shellescape(choice)
    )

    local ok, _ = pcall(vim.fn.system, delete_cmd)
    if ok then
      vim.notify('✔ Deleted model: ' .. choice, vim.log.levels.INFO)
    else
      vim.notify('✖ Failed to delete model: ' .. choice, vim.log.levels.ERROR)
    end

    Sidebar.reset_input()
  end)
end

return Sidebar
