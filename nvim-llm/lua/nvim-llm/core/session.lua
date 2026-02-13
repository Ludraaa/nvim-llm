local Session = {}

-- default model to use
Session.current_model = 'mistral:instruct'

-- session information
Session.current_session = nil
Session.current_session_name = nil

-- stores the conversation history
-- might not be needed now
Session.history = {}

-- whether the model is ready to receive a new request
Session.ready = true

-- gets the current session from the backend
function Session.get_session()
  -- load session state
  local cmd = {
    'curl',
    '-s',
    '-X',
    'GET',
    '-H',
    'Content-Type: application/json',
    '-d',
    vim.fn.json_encode({ session_id = Session.current_session }),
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

  -- get history and name
  Session.history = res['messages']
  Session.current_session_name = res['name']

  -- switch model if loaded sessions last used model differs from currently selected model
  if res['model'] ~= Session.current_model then
    Session.current_model = res['model']
    -- guard unassigned model
    if not Session.current_model then
      Session.current_model = 'mistral:instruct'
    end
    vim.notify('Using last used model: ' .. (Session.current_model or 'mistral:instruct'))
  end
  vim.notify('Loaded Session: ' .. (Session.current_session_name or 'New Session'))
end

return Session
