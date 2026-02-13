local Files = {}

-- gets the project root by searching for a git root
function Files.get_project_root()
  -- try git root first
  local git_root = vim.fn.systemlist('git rev-parse --show-toplevel')[1]
  if git_root and git_root ~= '' then
    return git_root
  end
  -- fallback: current buffer directory
  return vim.fn.expand('%:p:h')
end

-- resolves the absolute file path for a simple file name
function Files.resolve_file_path(input_name)
  -- strip [ ] if present
  input_name = input_name:gsub('^%[', ''):gsub('%]$', '')

  -- if user already gave an absolute path, respect it
  if input_name:match('/') then
    local abs = vim.fn.fnamemodify(input_name, ':p')
    if vim.fn.filereadable(abs) == 1 then
      return abs, ''
    else
      return nil
    end
  end

  -- otherwise search from project root
  local root = Files.get_project_root()
  local matches = vim.fn.globpath(root, '**/' .. input_name, false, true)

  -- no matching files
  if #matches == 0 then
    return nil, 'ERROR: No matching files found..'
  end

  -- more than one matching file
  if #matches > 1 then
    return nil,
      'ERROR: Multiple matches for ['
        .. input_name
        .. ']:\n'
        .. table.concat(matches, '\n')
        .. '\nPlease provide an explicit path.'
  end

  -- exactly one match
  return matches[1]
end

-- returns the content of a file given by filename
function Files.read_file(input_name)
  --resolve file path
  local resolved, err = Files.resolve_file_path(input_name)
  if not resolved then
    return nil, err
  end

  -- try to read
  local ok, lines = pcall(vim.fn.readfile, resolved)
  if not ok then
    return nil, '[ERROR: cannot read file ' .. resolved .. ']'
  end

  return table.concat(lines, '\n'), nil
end

-- extract [filename] references from text
function Files.extract_file_refs(text)
  local refs = {}
  for fname in text:gmatch('%[(.-)%]') do
    table.insert(refs, fname)
  end
  return refs
end

-- build file_data from user input including any [filename] references
function Files.build_prompt(user_text)
  local file_refs = Files.extract_file_refs(user_text)
  if #file_refs == 0 then
    return nil -- no file refs, return nil
  end

  local file_data = {}
  for _, fname in ipairs(file_refs) do
    local content, err = Files.read_file(fname)
    if not content then
      vim.notify(err, vim.log.levels.ERROR, { timeout = 8000 })
      return 1
    end
    file_data[fname] = content
  end

  return file_data
end

return Files
