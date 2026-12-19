local mod = {}

-- local pprint = require "pprint"
local array  = require "array"

---Parses the given html into a table that can be rendered using `render_page`
---@param mtml string
---@return table? page, string? error
local layout
function mod.page_from_mtml(mtml, images)
  if type(mtml) ~= "string" then return nil, "String expected got " .. type(mtml) .. " instead" end
  local tokens, err = lex(mtml)
  if err then return nil, err end
  local page, parse_error = parse(tokens)
  if not page then return nil, parse_error end
  layout(page, type(images) == "table" and images or {})
  return page
end



function lex(mtml)
  local lexer_state = {
    mtml = mtml,
    idx = 1,
    len = #mtml,
    tokens = {},
    line_number = 1,
    previous_newline = 1,
  }

  function lexer_state.next()
    lexer_state.idx = lexer_state.idx + 1
    return lexer_state.idx < lexer_state.len
  end

  function lexer_state.current_char()
    return lexer_state.mtml:sub(lexer_state.idx, lexer_state.idx)
  end

  function lexer_state.error(msg)
    local column = lexer_state.idx - lexer_state.previous_newline
    return "[" .. lexer_state.line_number .. ":" .. column .. "] " .. msg
  end

  while lexer_state.idx <= lexer_state.len do
    if lexer_state.current_char() == "<" then
      if lexer_state.mtml:sub(lexer_state.idx + 1, lexer_state.idx + 1) == "!" then
        skip_comment(lexer_state)
        goto continue
      end

      local err = tokenize_tag(lexer_state)
      if err then return nil, err end

      goto continue
    end

    if lexer_state.current_char() == "\n" then
      lexer_state.line_number = lexer_state.line_number + 1
      lexer_state.previous_newline = lexer_state.idx
      table.insert(lexer_state.tokens, "\n")
      lexer_state.next()
      goto continue
    end

    local err = tokenize_chunk(lexer_state)
    if err then return nil, err end

    ::continue::
  end

  return lexer_state.tokens
end

function skip_comment(lexer_state)
  while lexer_state.current_char() ~= ">" do
    lexer_state.next()
  end
  lexer_state.next()
end

function tokenize_tag(lexer_state)
  local tag = {
    closing = false,
    self_closing = false,
    name = "",
    attributes = {},
  }

  if not lexer_state.next() then return lexer_state.error "Unclosed tag" end
  skip_whitespace(lexer_state)

  if lexer_state.current_char() == "/" then
    tag.closing = true
    if not lexer_state.next() then return lexer_state.error "Unclosed tag" end
  end

  skip_whitespace(lexer_state)

  local tag_name = next_word(lexer_state)
  if not tag_name then
    return lexer_state.error "Expected tag name"
  end

  tag.name = tag_name

  skip_whitespace(lexer_state)

  local err = tokenize_tag_attributes(lexer_state, tag)
  if err then return err end

  if tag.closing then
    if #tag.attributes > 0 then
      return lexer_state.error "Closing tags cannot have attributes"
    end
    tag.attributes = nil
  end

  skip_whitespace(lexer_state)

  if lexer_state.current_char() ~= ">" then
    return lexer_state.error "Invalid tag end"
  end

  lexer_state.next()

  if tag.closing and tag.self_closing then
    return lexer_state.error "Invalid self-closing tag"
  end

  table.insert(lexer_state.tokens, {
    line = lexer_state.line_number,
    column = lexer_state.idx - lexer_state.previous_newline,
    value = tag
  })
end

function tokenize_tag_attributes(lexer_state, tag)
  local current_char = lexer_state.current_char()
  if current_char == ">" then return end

  if current_char == "/" then
    tag.self_closing = true
    lexer_state.next()
    return
  end

  while true do
    if not current_char then
      return lexer_state.error "Unclosed tag"
    end

    local attribute_name = next_word(lexer_state)
    if not attribute_name then
      return lexer_state.error "Expected attribute"
    end

    skip_whitespace(lexer_state)

    if lexer_state.current_char() ~= "=" then
      return lexer_state.error "Expected '='"
    end

    if not lexer_state.next() then
      return lexer_state.error "Expected attribute value"
    end

    skip_whitespace(lexer_state)

    local attribute_value, err = next_attribute_value(lexer_state)
    if err then return err end

    tag.attributes[attribute_name] = attribute_value

    skip_whitespace(lexer_state)

    current_char = lexer_state.current_char()

    if current_char == ">" then return end

    if current_char == "/" then
      tag.self_closing = true
      lexer_state.next()
      return
    end

    if current_char ~= "," then
      return lexer_state.error "Expected comma between attributes"
    end

    lexer_state.next()

    skip_whitespace(lexer_state)

    current_char = lexer_state.current_char()
  end
end

function next_attribute_value(lexer_state)
  local start = lexer_state.idx
  local current_char = lexer_state.current_char()

  if current_char:find("%d") then
    while lexer_state.current_char():find("%d") do
      lexer_state.next()
    end

    return lexer_state.mtml:sub(start, lexer_state.idx - 1)

  elseif current_char == "\"" then
    lexer_state.next()

    while lexer_state.current_char() ~= "\"" do
      if not lexer_state.next() then
        return nil, lexer_state.error "Expected string literal end"
      end
    end

    lexer_state.next()

    return lexer_state.mtml:sub(start + 1, lexer_state.idx - 2)
  end

  return nil, lexer_state.error "Expected attribute value"
end

function tokenize_chunk(lexer_state)
  local start = lexer_state.idx

  while lexer_state.idx <= lexer_state.len do
    if not lexer_state.current_char() then break end
    if lexer_state.current_char() == "<" then break end
    if lexer_state.current_char() == "\n" then break end

    lexer_state.next()
  end

  table.insert(lexer_state.tokens, {
    line = lexer_state.line_number,
    column = lexer_state.idx - lexer_state.previous_newline,
    value = lexer_state.mtml:sub(start, lexer_state.idx - 1)
  })
end

function skip_whitespace(lexer_state)
  while lexer_state.current_char():find("%s") do
    if lexer_state.current_char() == "\n" then
      lexer_state.line_number = lexer_state.line_number + 1
      lexer_state.previous_newline = lexer_state.idx
    end

    lexer_state.next()
  end
end

function next_word(lexer_state)
  local start = lexer_state.idx

  while true do
    if not lexer_state.current_char() then break end
    if not lexer_state.current_char():find("%l") then break end

    lexer_state.next()
  end

  if start == lexer_state.idx then return nil end

  return lexer_state.mtml:sub(start, lexer_state.idx - 1)
end



function parse(tokens)
  local page = {
    content = array {},
    title = "Untitled",
    newlines = { 1 },
  }

  local tag_name_stack = {}

  local tag_stacks = {
    text_color = array { "white" },
    bg_color   = array { "black" },
    link       = array {},
    button     = array {},
    textbox    = array {},
    nowrap     = 0,
  }

  local previous_command = {
    text_color = "white",
    bg_color = "black",
    link = false,
    button = false,
    textbox = false,
    nowrap = false,
  }

  page.content:push(shallow_copy_table(previous_command))

  for _, token in ipairs(tokens) do
    -- Add newline
    if token == "\n" then
      page.content:push("\n")
      table.insert(page.newlines, page.content.len + 1)
      goto continue
    end

    local token_value = token.value

    -- Add text block
    if type(token_value) ~= "table" then
      append_string(page.content, token_value)
      goto continue
    end

    local tag = token_value
    local command
    local prefix_text = ""

    -- Parse tag
    if tag.self_closing then
      local command, err = command_from_self_closing_tag(tag, page)
      if err then return nil, err end

      page.content:push(command)

      goto continue

    elseif tag.closing then
      local opened_tag = table.remove(tag_name_stack)

      if not opened_tag then
        return nil, parser_error(token, "Missing opening tag")
      end

      if opened_tag.name ~= tag.name then
        return nil, parser_error(token, "Missing opening tag")
      end

      local err = close_tag(tag_stacks, tag)
      if err then return nil, err end

      command = generate_command(tag_stacks)

    else
      table.insert(tag_name_stack, {
        name = tag.name,
        line = token.line,
        column = token.column,
      })

      local err
      prefix_text, err = open_tag(tag_stacks, tag, page.content)
      if err then return nil, err end

      command = generate_command(tag_stacks)
    end

    append_command(page.content, command, previous_command)
    append_string(page.content, prefix_text)

    ::continue::
  end

  -- Check for unclosed tag
  local leftover_tag = table.remove(tag_name_stack)

  if leftover_tag then
    local err_msg = "[" .. leftover_tag.line .. ":" .. leftover_tag.column .. "] Unclosed tag"
    return nil, err_msg
  end

  -- Remove trailing newlines
  while page.content:last() == "\n" do
    page.content:pop()
    table.remove(page.newlines)
  end

  -- Remove trailing commands
  local last_element = page.content:last()

  if type(last_element) == "table" then
    if not last_element.hr and not last_element.image then
      page.content:pop()
    end
  end

  page.line_count = #page.newlines

  return page
end

function command_from_self_closing_tag(tag, page)
  local name = tag.name
  local command = {}

  if name == "img" then
    command.image = tag.attributes
  elseif name == "hr" then
    command.hr = tag.attributes.line or "-"

  else
    return nil, "Unknown self-closing tag: " .. name
  end

  return command, nil
end

function open_tag(tag_stacks, token_value, page_content)
  local name = token_value.name

  if name == "color" then
    local text_color = tag_stacks.text_color:last()
    local bg_color = tag_stacks.bg_color:last()

    if token_value.attributes.text then
      text_color = token_value.attributes.text
    end

    if token_value.attributes.bg then
      bg_color = token_value.attributes.bg
    end

    tag_stacks.text_color:push(text_color)
    tag_stacks.bg_color:push(bg_color)

    return ""

  elseif name == "link" then
    tag_stacks.link:push(token_value.attributes.src)
    tag_stacks.text_color:push("blue")

    return string.char(187)

  elseif name == "button" then
    tag_stacks.button:push(token_value.attributes.id)
    tag_stacks.text_color:push("yellow")

    return string.char(30)

  elseif name == "textbox" then
    tag_stacks.textbox:push(token_value.attributes.id)
    tag_stacks.text_color:push("green")

    return "<["

  elseif name == "nowrap" then
    tag_stacks.nowrap = tag_stacks.nowrap + 1

    return ""

  else
    return nil, "Unknown tag: " .. name
  end
end

function close_tag(tag_stacks, token_value)
  local name = token_value.name

  if name == "color" then
    tag_stacks.text_color:pop()
    tag_stacks.bg_color:pop()

  elseif name == "link" then
    tag_stacks.link:pop()
    tag_stacks.text_color:pop()

  elseif name == "button" then
    tag_stacks.button:pop()
    tag_stacks.text_color:pop()

  elseif name == "textbox" then
    tag_stacks.textbox:pop()
    tag_stacks.text_color:pop()

  elseif name == "nowrap" then
    tag_stacks.nowrap = tag_stacks.nowrap - 1

  else
    return "Unknown closing tag: " .. name
  end
end

function append_string(page_content, string)
  if string == "" then return end

  if
    type(page_content:last()) == "string" and
    page_content:last() ~= "\n"
  then
    page_content[page_content.len] = page_content:last() .. string
    return
  end

  page_content:push(string)
end

function append_command(page_content, command, previous_command)
  local trimmed_command = {}
  local command_is_empty = true
  local last_element = page_content:last()

  for k, v in pairs(command) do
    if previous_command[k] == v then
      goto continue
    end

    command_is_empty = false
    trimmed_command[k] = v
    previous_command[k] = v

    ::continue::
  end

  if command_is_empty then return end

  if type(last_element) == "table" and not last_element.image and not last_element.hr then
    for k, v in pairs(trimmed_command) do
      last_element[k] = v
    end

    return
  end

  page_content:push(trimmed_command)
end

function generate_command(tag_stacks)
  local command = {}

  command.nowrap = tag_stacks.nowrap > 0
  command.link = tag_stacks.link:last() or false
  command.button = tag_stacks.button:last() or false
  command.textbox = tag_stacks.textbox:last() or false
  command.text_color = tag_stacks.text_color:last()
  command.bg_color = tag_stacks.bg_color:last()

  return command
end

function parser_error(token, msg)
  return "[" .. token.line .. ":" .. token.column .. "] " .. msg
end

function shallow_copy_table(original)
  local copy = {}

  for k, v in pairs(original) do
    copy[k] = v
  end

  return copy
end



-- Decode once per distinct file per page. The terminal palette belongs to
-- the whole browser, so only use the first frame's existing colour indices.
local function decode(raw)
  if type(raw) ~= "string" or #raw > 65536 then return end
  local ok, data = pcall(textutils.unserialize, raw)
  if not ok or type(data) ~= "table" then return end
  local frame = data[1]
  if type(frame) ~= "table" or #frame == 0 or #frame > 1024 then return end
  local width
  for i = 1, #frame do
    local row = frame[i]
    if type(row) ~= "table" then return end
    for j = 1, 3 do
      if type(row[j]) ~= "string" then return end
      width = width or #row[j]
      if width == 0 or width > 512 or #row[j] ~= width then return end
      if j > 1 then
        if row[j]:find("[^%x]") then return end
        row[j] = row[j]:lower()
      end
    end
  end
  return { rows = frame, width = width }
end

-- Record physical rows once. Both the terminal and hit testing use these spans.
layout = function(page, images)
  local rows, cache, style = {{}}, {}, {}
  local used, widest, afterImage, cells = 0, 1, false, 0
  local function newline()
    rows[#rows + 1] = {}
    used, afterImage = 0, false
  end
  local function span(text, line)
    if afterImage then newline() end
    local row = rows[#rows]
    row[#row + 1] = {
      x = used + 1, text = text, line = line,
      fg = style.text_color, bg = style.bg_color,
      button = style.button, link = style.link, textbox = style.textbox,
    }
    used = used + #text
    widest = math.max(widest, used)
  end
  for _, item in ipairs(page.content) do
    if item == "\n" then
      newline()
    elseif type(item) == "string" then
      span(item)
    elseif item.image then
      if used > 0 then newline() end
      local attr = item.image
      local key = attr.src or ""
      if cache[key] == nil then cache[key] = decode(images[key]) or false end
      local img = cache[key]
      if img and cells + img.width * #img.rows <= 131072 then
        cells = cells + img.width * #img.rows
        for i, triplet in ipairs(img.rows) do
          if i > 1 then newline() end
          rows[#rows].image, rows[#rows].align = triplet, attr.align
        end
        used = img.width
        widest = math.max(widest, used)
      else
        span(attr.alt or "[Image unavailable]")
      end
      afterImage = true
    elseif item.hr then
      span("", item.hr ~= "" and item.hr or "-")
    else
      for k, v in pairs(item) do style[k] = v end
    end
    local row = rows[#rows]
    row.bg = style.bg_color
  end
  page.rows, page.width, page.line_count = rows, widest, #rows
end

function mod.get_page_size(page)
  return page.width, page.line_count
end

function mod.render_page(terminal, page, scroll)
  local width, height = terminal.getSize()
  local buttons = array {}
  local first = math.max(1, math.min(scroll or 1, page.line_count))
  terminal.setBackgroundColor(colors.black)
  terminal.setTextColor(colors.white)
  terminal.clear()
  for y = 1, math.min(height, page.line_count - first + 1) do
    local row = page.rows[first + y - 1]
    if row.bg and row.bg ~= "black" then
      terminal.setBackgroundColor(colors[row.bg] or colors.white)
      terminal.setCursorPos(1, y)
      terminal.clearLine()
    end
    if row.image then
      local r = row.image
      local gap = math.max(0, width - #r[1])
      local x = row.align == "center" and math.floor(gap / 2)
          or row.align == "right" and gap or 0
      terminal.setCursorPos(x + 1, y)
      terminal.blit(r[1]:sub(1,width), r[2]:sub(1,width), r[3]:sub(1,width))
    else
      for _, part in ipairs(row) do
        local room = width - part.x + 1
        if room > 0 then
          local text = part.line and part.line:rep(math.ceil(room / #part.line)) or part.text
          text = text:sub(1, room)
          terminal.setTextColor(colors[part.fg] or colors.white)
          terminal.setBackgroundColor(colors[part.bg] or colors.black)
          terminal.setCursorPos(part.x, y)
          terminal.write(text)
          if part.button or part.link or part.textbox then
            buttons:push({y = y, left = part.x, right = part.x + #text - 1,
              button = part.button or nil, link = part.link or nil, textbox = part.textbox or nil})
          end
        end
      end
    end
  end
  return buttons
end

function mod.get_button_at(buttons, x, y)
  for _, hit in ipairs(buttons) do
    if hit.y == y and x >= hit.left and x <= hit.right then return hit end
  end
end

return mod
