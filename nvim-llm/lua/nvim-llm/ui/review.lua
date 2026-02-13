local Review = {}
local files = require('nvim-llm.core.files')

-- opens dynamic popup to approve LLM suggested edits to file
function Review.review_code_edits(edits)
  if not edits or #edits == 0 then
    vim.notify('No edits to review', vim.log.levels.WARN)
    return
  end

  local current_edit_index = 1
  local buf = vim.api.nvim_create_buf(false, true)

  local width = math.floor(vim.o.columns * 0.6)
  local height = math.floor(vim.o.lines * 0.7)
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    row = row,
    col = col,
    style = 'minimal',
    border = 'rounded',
  })

  vim.api.nvim_win_set_option(win, 'number', true)
  vim.api.nvim_win_set_option(win, 'relativenumber', false)
  vim.api.nvim_win_set_option(win, 'wrap', true)
  vim.api.nvim_win_set_option(win, 'linebreak', true)
  vim.api.nvim_win_set_option(win, 'cursorline', true)
  vim.cmd('stopinsert')

  vim.api.nvim_buf_set_keymap(buf, 'n', 'i', '<Nop>', { noremap = true, silent = true })
  vim.api.nvim_buf_set_keymap(buf, 'n', 'I', '<Nop>', { noremap = true, silent = true })

  local ns = vim.api.nvim_create_namespace('llm_review')
  local file_contents = {}
  local edit_positions = {}

  local function load_file_content(file_ref)
    if file_contents[file_ref] then
      return file_contents[file_ref]
    end
    local path = files.resolve_file_path(file_ref)
    local content = files.read_file(path) or ''
    file_contents[file_ref] = content
    return content
  end

  local function precompute_edit_positions()
    for idx, e in ipairs(edits) do
      local content = load_file_content(e.file_name)
      local s, _ = content:find(e.to_replace, 1, true)
      if s then
        local before = content:sub(1, s - 1)
        local line = select(2, before:gsub('\n', '\n')) + 1
        local col = #before:match('[^\n]*$')
        edit_positions[idx] = { line = line, col = col }
      else
        edit_positions[idx] = { line = 1, col = 0 }
      end
    end
  end

  precompute_edit_positions()

  local function apply_replace_markers(content, edit)
    local s, epos = content:find(edit.to_replace, 1, true)
    local separator = '  '
    if s then
      return content:sub(1, s - 1)
        .. '<d>'
        .. content:sub(s, epos)
        .. '</d>'
        .. separator
        .. '<i>'
        .. edit.content
        .. '</i>'
        .. content:sub(epos + 1)
    else
      return content .. '<i>' .. edit.content .. '</i>'
    end
  end

  local function process_markers(content)
    local lines = {}
    local highlight_ranges = {}
    local line_buf = ''
    local current_hl = nil
    local col_offset = 0
    local i = 1

    while i <= #content do
      local substr2 = content:sub(i, i + 2)
      local substr3 = content:sub(i, i + 3)
      if substr2 == '<i>' then
        current_hl = 'DiffAdd'
        col_offset = #line_buf
        i = i + 3
      elseif substr3 == '</i>' then
        if current_hl == 'DiffAdd' then
          local block_lines = vim.split(line_buf, '\n', { plain = true })
          local start_line = #lines
          for j, l in ipairs(block_lines) do
            local start_col = (j == 1) and col_offset or 0
            highlight_ranges[#highlight_ranges + 1] = { start_line + j, start_col, #l, current_hl }
          end
          current_hl = nil
        end
        i = i + 4
      elseif substr2 == '<d>' then
        current_hl = 'DiffDelete'
        col_offset = #line_buf
        i = i + 3
      elseif substr3 == '</d>' then
        if current_hl == 'DiffDelete' then
          local block_lines = vim.split(line_buf, '\n', { plain = true })
          local start_line = #lines
          for j, l in ipairs(block_lines) do
            local start_col = (j == 1) and col_offset or 0
            highlight_ranges[#highlight_ranges + 1] = { start_line + j, start_col, #l, current_hl }
          end
          current_hl = nil
        end
        i = i + 4
      elseif content:sub(i, i) == '\n' then
        table.insert(lines, line_buf)
        line_buf = ''
        i = i + 1
      else
        line_buf = line_buf .. content:sub(i, i)
        i = i + 1
      end
    end
    if line_buf ~= '' then
      table.insert(lines, line_buf)
    end

    return lines, highlight_ranges
  end

  local function render_current_file()
    local current = edits[current_edit_index]
    if not current then
      return
    end

    local content = load_file_content(current.file_name)
    for _, e in ipairs(edits) do
      if e.file_name == current.file_name then
        content = apply_replace_markers(content, e)
      end
    end

    local visible_lines, highlight_ranges = process_markers(content)

    local raw_file_name = current.file_name:match('%[(.-)%]') or current.file_name
    local ext = raw_file_name:match('%.([^.]+)$')
    if ext then
      local ft_map = {
        md = 'markdown',
        lua = 'lua',
        py = 'python',
        js = 'javascript',
        ts = 'typescript',
        html = 'html',
        css = 'css',
        json = 'json',
      }
      vim.bo[buf].filetype = ft_map[ext] or ext
    end

    local header = string.format(
      'File: %s  (Edit %d/%d, j/k: navigate, a: apply, q: quit)',
      current.file_name,
      current_edit_index,
      #edits
    )

    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { header, '' })
    vim.api.nvim_buf_set_lines(buf, 2, -1, false, visible_lines)
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)

    for _, hl in ipairs(highlight_ranges) do
      local line, start_col, end_col, hl_group = unpack(hl)
      vim.api.nvim_buf_add_highlight(buf, ns, hl_group, line + 1, start_col, end_col)
    end

    local pos = edit_positions[current_edit_index]
    if pos then
      local target_line = math.min(pos.line + 2, #visible_lines)
      local target_col = math.min(pos.col, #visible_lines[target_line] or 0)
      vim.api.nvim_win_set_cursor(win, { target_line, target_col })
    end
  end

  local function close_popup()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end

    for fname, content in pairs(file_contents) do
      local path = files.resolve_file_path(fname)
      local ok, err = pcall(function()
        local f = io.open(path, 'w')
        f:write(content)
        f:close()
      end)
      if not ok then
        vim.notify('Failed to write file: ' .. err, vim.log.levels.ERROR)
      end
    end
  end

  local function next_edit()
    if current_edit_index < #edits then
      current_edit_index = current_edit_index + 1
      render_current_file()
    end
  end

  local function prev_edit()
    if current_edit_index > 1 then
      current_edit_index = current_edit_index - 1
      render_current_file()
    end
  end

  local function apply_current_edit()
    local current = edits[current_edit_index]
    if not current then
      return
    end

    local content = file_contents[current.file_name] or load_file_content(current.file_name)
    local s, e = content:find(current.to_replace, 1, true)
    if s then
      content = content:sub(1, s - 1) .. current.content .. content:sub(e + 1)
    else
      content = content .. '\n' .. current.content
    end

    file_contents[current.file_name] = content
    vim.notify('Applied edit to ' .. current.file_name)

    -- remove this edit and its position
    table.remove(edits, current_edit_index)
    table.remove(edit_positions, current_edit_index)

    -- recompute positions for remaining edits
    for idx, e in ipairs(edits) do
      local file_content = file_contents[e.file_name] or load_file_content(e.file_name)
      local s, _ = file_content:find(e.to_replace, 1, true)
      if s then
        local before = file_content:sub(1, s - 1)
        local line = select(2, before:gsub('\n', '\n')) + 1
        local col = #before:match('[^\n]*$')
        edit_positions[idx] = { line = line, col = col }
      else
        edit_positions[idx] = { line = 1, col = 0 }
      end
    end

    -- move to next edit automatically
    if current_edit_index > #edits then
      current_edit_index = #edits
    end

    if #edits == 0 then
      vim.notify('All edits applied')
      close_popup()
    else
      render_current_file()
    end
  end

  vim.keymap.set('n', 'j', next_edit, { buffer = buf })
  vim.keymap.set('n', 'k', prev_edit, { buffer = buf })
  vim.keymap.set('n', 'q', close_popup, { buffer = buf })
  vim.keymap.set('n', 'a', apply_current_edit, { buffer = buf })

  render_current_file()
end

return Review
