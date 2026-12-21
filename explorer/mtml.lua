local mod = {}
local array = require "array"

local lex, skip_comment, tokenize_tag, tokenize_tag_attributes, next_attribute_value, tokenize_chunk, skip_whitespace, next_word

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
    return lexer_state.idx <= lexer_state.len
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
        local err = skip_comment(lexer_state)
        if err then return nil, err end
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
  local s, i = lexer_state.mtml, lexer_state.idx
  local suffix = s:sub(i,i+3) == "<!--" and "-->" or ">"
  local _, last = s:find(suffix, i+2, true)
  if not last then return lexer_state.error "Unclosed comment" end
  while lexer_state.idx <= last do
    if lexer_state.current_char() == "\n" then
      lexer_state.line_number = lexer_state.line_number + 1
      lexer_state.previous_newline = lexer_state.idx
    end
    lexer_state.next()
  end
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
    if next(tag.attributes) then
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
    if current_char == "" then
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

    if current_char == "," then
      lexer_state.next()
      skip_whitespace(lexer_state)
      current_char = lexer_state.current_char()
    elseif not current_char:find("%l") then
      return lexer_state.error "Expected another attribute or tag end"
    end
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



-- Convert the compact table body to internal rows/cells. Only bare pipes and
-- newlines at the table's own level are delimiters. Inline tags (including
-- their attribute values) remain intact, so colours and hit targets cannot
-- leak into neighbouring cells.
local function trim_edges(children)
  while type(children[1]) == "string" do
    local text=children[1]:gsub("^%s+","")
    if text~="" then children[1]=text;break end
    table.remove(children,1)
  end
  while type(children[#children]) == "string" do
    local i=#children
    local text=children[i]:gsub("%s+$","")
    if text~="" then children[i]=text;break end
    children[i]=nil
  end
end

local function compact_table(node)
  local rows, row, cell = {}, {}, {}
  local function text(str)
    if str=="" then return end
    if type(cell[#cell])=="string" then cell[#cell]=cell[#cell]..str
    else cell[#cell+1]=str end
  end
  local function end_cell()
    trim_edges(cell)
    row[#row+1]={name="cell",children=cell,attrs={}}
    cell={}
  end
  local function end_row()
    end_cell()
    -- Ignore blank source lines, but preserve explicit empty cells (A||B).
    if #row>1 or #row[1].children>0 then
      rows[#rows+1]={name="row",children=row,attrs={}}
    end
    row={}
  end
  for _, part in ipairs(node.children) do
    if type(part)=="table" then
      cell[#cell+1]=part
    elseif part=="\n" then
      end_row()
    else
      local start,i=1,1
      while i<=#part do
        local c=part:sub(i,i)
        if c=="\\" and part:sub(i+1,i+1)=="|" then
          text(part:sub(start,i-1));text("|")
          i=i+2;start=i
        elseif c=="|" then
          text(part:sub(start,i-1));end_cell()
          i=i+1;start=i
        else
          i=i+1
        end
      end
      text(part:sub(start))
    end
  end
  end_row()
  node.children=rows
end

-- Parse MTML into a tree: paragraph and table are the only block tags.
-- The old explicit tr/td/th syntax is deliberately no longer accepted.
local function parse_tree(tokens)
  local root = {name = "page", children = {}}
  local stack = {root}
  local inline = {color=true, link=true, button=true, textbox=true, nowrap=true}
  local blocks = {p=true, table=true}
  local void = {img=true, hr=true, br=true}
  local function at(token, message)
    return nil, "[" .. token.line .. ":" .. token.column .. "] " .. message
  end
  for _, token in ipairs(tokens) do
    local parent = stack[#stack]
    local value = token == "\n" and "\n" or token.value
    if type(value) ~= "table" then
      parent.children[#parent.children + 1] = value
    elseif value.closing then
      if #stack == 1 or parent.name ~= value.name then return at(token, "Missing opening tag: " .. value.name) end
      if parent.name=="table" then compact_table(parent)
      elseif parent.name=="p" then trim_edges(parent.children) end
      stack[#stack] = nil
    else
      local name = value.name
      if not inline[name] and not blocks[name] and not void[name] then return at(token, "Unknown tag: " .. name) end
      if value.self_closing ~= (void[name] == true) then
        return at(token, void[name] and ("Use <" .. name .. "/>") or ("Tag requires a closing tag: " .. name))
      end
      if name == "table" then
        for _, ancestor in ipairs(stack) do
          if ancestor.name == "table" or ancestor.name == "p" then return at(token, "Tables cannot be nested inside tables or paragraphs") end
        end
      elseif name == "p" then
        for _, ancestor in ipairs(stack) do
          if ancestor.name == "p" then return at(token, "Paragraphs cannot be nested") end
        end
      end
      local node = {name=name, attrs=value.attributes or {}, children={}, line=token.line, column=token.column}
      parent.children[#parent.children + 1] = node
      if not value.self_closing then
        if #stack >= 64 then return at(token, "Tags are nested too deeply") end
        stack[#stack+1] = node
      end
    end
  end
  if #stack > 1 then return at(stack[#stack], "Unclosed tag: " .. stack[#stack].name) end
  return root
end

local function shallow_copy_table(original)
  local copy = {}
  for k, v in pairs(original) do copy[k] = v end
  return copy
end

local DEFAULT_WIDTH, MAX_WIDTH = 79, 512
local DEFAULT_STYLE = {text_color="white", bg_color="black", nowrap=false}
local function natural_number(raw, min, max)
  local n = tonumber(raw)
  if not n or n ~= math.floor(n) or n < min or n > max then return nil end
  return n
end

local function check_attrs(node)
  local a, name = node.attrs or {}, node.name
  local function err(message)
    return "[" .. (node.line or 1) .. ":" .. (node.column or 1) .. "] " .. message
  end
  local function number(key, min, max)
    if a[key] ~= nil and not natural_number(a[key], min, max) then return err(key .. " must be an integer from " .. min .. " to " .. max) end
  end
  if name == "p" or name == "table" then
    local e = number("width", 1, MAX_WIDTH)
    if e then return e end
    if a.align and not ({left=true, center=true, right=true, justify=name~="table"})[a.align] then
      return err("Invalid align value: " .. a.align)
    end
  end
  if name == "p" then
    for key in pairs(a) do
      if key~="width" and key~="align" and key~="indent" then
        return err("Unknown paragraph attribute: "..key)
      end
    end
    local e = number("indent", 0, MAX_WIDTH-1)
    if e then return e end
  elseif name == "table" then
    local e = number("padding", 0, 8)
    if e then return e end
    if a.border and not ({full=true, half=true, inner=true, none=true, ["2"]=true, ["1"]=true, ["0"]=true})[a.border] then
      return err('border must be "full", "half" or "none"')
    end
    if #node.children == 0 then return err("Table has no rows") end
    if a.widths then
      node.column_widths = {}
      for entry in (a.widths .. ","):gmatch("(.-),") do
        entry = entry:match("^%s*(.-)%s*$")
        local size = entry == "auto" and false or natural_number(entry, 1, MAX_WIDTH)
        if entry ~= "auto" and not size then return err('widths must contain integers or "auto"') end
        -- false, unlike nil, keeps the column index.
        node.column_widths[#node.column_widths+1] = size or false
      end
    end
    if a.aligns then
      node.column_aligns={}
      for entry in (a.aligns..","):gmatch("(.-),") do
        entry=entry:match("^%s*(.-)%s*$")
        if not ({left=true,center=true,right=true,justify=true})[entry] then
          return err("aligns must contain left, center, right or justify")
        end
        node.column_aligns[#node.column_aligns+1]=entry
      end
    end
    local columns = math.max(#(node.column_widths or {}),#(node.column_aligns or {}))
    for _, row in ipairs(node.children) do
      columns = math.max(columns, #row.children)
    end
    if columns > 64 then return err("Table has too many columns (maximum 64)") end
    node.columns = columns
    local minimum = 0
    for i=1, columns do
      minimum = minimum + (node.column_widths and node.column_widths[i] or 1)
    end
    local padding = tonumber(a.padding) or 1
    local outer = not a.border or a.border == "full" or a.border == "2"
    if minimum + 2*padding*columns + columns-1 + (outer and 2 or 0) > MAX_WIDTH then
      return err("Table exceeds " .. MAX_WIDTH .. " characters")
    end
  end
  -- Recursively validate only table/paragraph layout attributes; legacy inline
  -- tags keep their original permissive colour/name handling.
  for _, child in ipairs(node.children) do
    if type(child) == "table" then
      local e = check_attrs(child)
      if e then return e end
    end
  end
end

-- Decode once per distinct file per page. Only the first frame and its
-- existing native palette indices are used (no terminal palette changes).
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
      if width == 0 or width > MAX_WIDTH or #row[j] ~= width then return end
      if j > 1 then
        if row[j]:find("[^%x]") then return end
        row[j] = row[j]:lower()
      end
    end
  end
  return {rows=frame, width=width}
end

local function new_row(style)
  return {width=0, bg=style.bg_color or "black"}
end
local function plain_style(style)
  return {text_color=style.text_color, bg_color=style.bg_color}
end
-- Rows store exact text and hit-test spans. Coordinates are always relative
-- to their physical row, including when a row is embedded in a table cell.
local function add_span(row, text, style, x, blit, gap)
  if #text == 0 then return end
  x = x or row.width+1
  row[#row+1] = {x=x, text=text, fg=style.text_color, bg=style.bg_color,
    link=style.link, button=style.button, textbox=style.textbox, blit=blit, gap=gap}
  row.width = math.max(row.width, x+#text-1)
end
local function copy_row(target, source, offset)
  -- Copy spans, not references: the source row is also used to size cells.
  for _, span in ipairs(source) do
    local part = shallow_copy_table(span)
    part.x = part.x+offset
    target[#target+1] = part
  end
  target.width = math.max(target.width, offset+source.width)
end

local function alignment_gap(width, used, align)
  local gap = math.max(0, width-used)
  if align == "center" then return math.floor(gap/2)
  elseif align == "right" then return gap
  else return 0 end
end

local function align_rows(rows, width, align, indent)
  for _, row in ipairs(rows) do
    local shift = indent or 0
    local limit = width
    if align == "justify" and row.wrapped and row.width < limit then
      -- Stretch only inter-word whitespace, never the indentation or trailing
      -- padding. The last line and explicitly broken lines aren't justified.
      local gaps = {}
      for j, part in ipairs(row) do if part.gap then gaps[#gaps+1] = j end end
      if #gaps > 0 then
        local extra = limit-row.width
        local each, rest, offset, which = math.floor(extra/#gaps), extra%#gaps, 0, 1
        for j, part in ipairs(row) do
          part.x = part.x + offset
          if j == gaps[which] then
            local add = each + (which <= rest and 1 or 0)
            part.text = part.text .. string.rep(" ", add)
            offset, which = offset+add, which+1
          end
        end
        row.width = row.width+extra
      end
    end
    shift = shift + alignment_gap(limit, row.width, align)
    for _, part in ipairs(row) do part.x = part.x+shift end
    row.width = row.width+shift
    -- A paragraph's left/right margin is not a clickable span.
  end
  return rows
end

local layout_nodes, layout_table

-- A flow maintains styled words, not just strings. A single word may cross
-- several colour/link tags; its whole length is measured before wrapping.
layout_nodes = function(nodes, width, env, initial, options)
  options = options or {}
  width = math.max(1, width)
  local rows = {new_row(initial)}
  local word, gap, word_len, gap_len = {}, {}, 0, 0
  local after_block = false
  local function current() return rows[#rows] end
  local function limit() return width end
  local function newline(style, wrapped)
    current().wrapped = wrapped or false
    rows[#rows+1] = new_row(style)
    after_block = false
  end
  local function start_inline(style)
    if after_block then newline(style) end
  end
  local function append_piece(text, style, stretch)
    add_span(current(), text, style, nil, nil, stretch)
  end
  local function emit_gap(style, stretching)
    local room = math.max(0, limit()-current().width)
    for _, part in ipairs(gap) do
      local text = part.text:sub(1, room)
      append_piece(text, part.style, stretching)
      room = room-#text
    end
    gap, gap_len = {}, 0
  end
  local function flush_word(style)
    if word_len == 0 then return end
    start_inline(style)
    if current().width > 0 and current().width + gap_len + word_len > limit() then
      newline(word[1].style, true)
      gap, gap_len = {}, 0
    end
    -- Existing leading spaces are kept, but cannot consume the entire line.
    if current().width == 0 and gap_len+word_len > limit() then gap, gap_len = {}, 0 end
    emit_gap(style, current().width > 0)
    for _, part in ipairs(word) do
      local text, pos = part.text, 1
      while pos <= #text do
        local room = limit()-current().width
        if room <= 0 then newline(part.style, true); room = limit() end
        local count = math.min(room, #text-pos+1)
        append_piece(text:sub(pos,pos+count-1), part.style)
        pos = pos+count
      end
    end
    word, word_len = {}, 0
  end
  local function flush(style)
    flush_word(style)
    if gap_len > 0 then start_inline(style); emit_gap(style, false) end
  end
  local function feed(text, style)
    if text == "" then return end
    if text == "\n" then
      if after_block then gap,gap_len={},0 else flush(style) end
      newline(style); return
    end
    if style.nowrap then
      flush(style); start_inline(style)
      local max_width=options.clip and limit() or MAX_WIDTH
      text = text:sub(1,math.max(0,max_width-current().width))
      append_piece(text, style)
      return
    end
    local pos=1
    while pos <= #text do
      local is_space = text:sub(pos,pos):match("%s") ~= nil
      local _, last = text:find(is_space and "^%s+" or "^%S+", pos)
      local chunk = text:sub(pos,last)
      if is_space then
        flush_word(style)
        gap[#gap+1] = {text=chunk, style=style}
        gap_len = gap_len+#chunk
      else
        word[#word+1] = {text=chunk, style=style}
        word_len = word_len+#chunk
      end
      pos=last+1
    end
  end
  local function block(block_rows, style)
    -- Whitespace separating block tags is not a separate rendered line.
    flush_word(style)
    gap, gap_len = {}, 0
    if current().width > 0 or after_block then newline(style) end
    rows[#rows] = block_rows[1]
    for i=2,#block_rows do rows[#rows+1]=block_rows[i] end
    after_block = true
  end
  local function image(node, style)
    local a = node.attrs
    local key = a.src or ""
    if env.cache[key] == nil then env.cache[key]=decode(env.images[key]) or false end
    local img = env.cache[key]
    if not img or env.cells+img.width*#img.rows > 131072 then
      local alt_rows = layout_nodes({a.alt or "[Image unavailable]"}, width, env, style, {clip=options.clip})
      block(align_rows(alt_rows,width,a.align), style)
      return
    end
    env.cells=env.cells+img.width*#img.rows
    local img_width=width
    local result, w = {}, options.clip and math.min(img_width,img.width) or img.width
    for _, triplet in ipairs(img.rows) do
      local row = new_row(style)
      local x = 1+alignment_gap(img_width,w,a.align)
      -- Images are never hit targets, even when surrounded by a link.
      add_span(row,triplet[1]:sub(1,w),plain_style(style),x,{triplet[2]:sub(1,w),triplet[3]:sub(1,w)})
      result[#result+1] = row
    end
    block(result,style)
  end
  local visit
  visit = function(children, style)
    for _, node in ipairs(children) do
      if type(node) == "string" then
        feed(node,style)
      else
        local name,a=node.name,node.attrs
        if name == "img" then
          image(node,style)
        elseif name == "hr" then
          flush(style); start_inline(style)
          local line = a.line and a.line~="" and a.line or "-"
          local room = math.max(0,limit()-current().width)
          append_piece(line:rep(math.ceil(room/#line)):sub(1,room), style)
          after_block=true
        elseif name == "br" then
          feed("\n",style)
        elseif name == "p" then
          local indent = math.min(tonumber(a.indent) or 0,width-1)
          local w = math.min(tonumber(a.width) or (width-indent),width-indent)
          local result=layout_nodes(node.children,w,env,style,{clip=true})
          block(align_rows(result,w,a.align,indent),style)
        elseif name == "table" then
          block(layout_table(node,width,env,style),style)
        else
          local next_style=shallow_copy_table(style)
          if name=="color" then
            next_style.text_color=a.text or style.text_color;next_style.bg_color=a.bg or style.bg_color
          elseif name=="link" then
            next_style.link=a.src;next_style.text_color="blue"
          elseif name=="button" then
            next_style.button=a.id;next_style.text_color="yellow"
          elseif name=="textbox" then
            next_style.textbox=a.id;next_style.text_color="green"
          elseif name=="nowrap" then
            flush(style)
            next_style.nowrap=true
          end
          current().bg=next_style.bg_color
          if name=="link" then feed(string.char(187),next_style)
          elseif name=="button" then feed(string.char(30),next_style)
          elseif name=="textbox" then feed("<[",next_style) end
          visit(node.children,next_style)
          if name=="nowrap" then flush(next_style) end
          -- A colour open across newline fills that row, as in the old renderer.
          current().bg=style.bg_color
        end
      end
    end
  end
  visit(nodes,initial)
  if after_block then gap,gap_len={},0 else flush(initial) end
  -- Avoid invisible trailing lines and keep one row for an empty page/cell.
  while #rows>1 and current().width==0 do table.remove(rows) end
  return rows
end

layout_table = function(node, available, env, style)
  local a,n=node.attrs,node.columns
  local widths, requested={}, node.column_widths or {}
  local border=({["0"]="none",["1"]="half",["2"]="full",inner="half"})[a.border] or a.border or "full"
  local outer = border=="full"
  local padding = tonumber(a.padding) or 1
  local overhead = n-1 + (outer and 2 or 0) + 2*padding*n
  local fixed,auto=0,0
  for i=1,n do
    local w=requested[i] or nil
    widths[i]=w or false
    if w then fixed=fixed+w else auto=auto+1 end
  end
  local room=math.max(auto,math.min(tonumber(a.width) or available,MAX_WIDTH)-overhead-fixed)
  -- Explicit widths are preserved; only unspecified columns share the
  -- remaining space. A wide explicit table can expand the page horizontally.
  local extra=auto>0 and room%auto or 0
  local each=auto>0 and math.floor(room/auto) or 0
  local seen,total=0,overhead
  for i=1,n do
    if not widths[i] then seen=seen+1;widths[i]=each+(seen<=extra and 1 or 0) end
    total=total+widths[i]
  end
  local border_style=plain_style(style)
  border_style.text_color=a.bordercolor or style.text_color
  local spacer=plain_style(style)
  local rows={}
  local function line()
    local row=new_row(style)
    local pieces={}
    if outer then pieces[#pieces+1]="+" end
    for i=1,n do
      pieces[#pieces+1]=string.rep("-",widths[i]+padding*2)
      if i<n or outer then pieces[#pieces+1]="+" end
    end
    add_span(row,table.concat(pieces),border_style)
    rows[#rows+1]=row
  end
  if outer then line() end
  for r,source_row in ipairs(node.children) do
    local cells, height={},1
    for i=1,n do
      local cell=source_row.children[i]
      local cell_style=shallow_copy_table(style)
      local content=layout_nodes(cell and cell.children or {}, widths[i],env,cell_style,{clip=true})
      align_rows(content,widths[i],node.column_aligns and node.column_aligns[i])
      cells[i]={rows=content,style=cell_style}
      height=math.max(height,#content)
    end
    for y=1,height do
      local row=new_row(style)
      if outer then add_span(row,"|",border_style) end
      for i=1,n do
        local cell=cells[i]
        local x=row.width+1
        local src=cell.rows[y]
        local fill=plain_style(cell.style)
        if src then fill.bg_color=src.bg end
        add_span(row,(" "):rep(widths[i]+2*padding),fill)
        if src then copy_row(row,src,x-1+padding) end
        if i<n or outer then add_span(row,border=="none" and " " or "|",border=="none" and spacer or border_style) end
      end
      rows[#rows+1]=row
    end
    if border~="none" and (r<#node.children or outer) then line() end
  end
  local offset=alignment_gap(available,total,a.align)
  for _, row in ipairs(rows) do
    for _, span in ipairs(row) do span.x=span.x+offset end
    row.width=row.width+offset
  end
  return rows
end

local function layout(page, width)
  local rows=layout_nodes(page.content,width,{cache={},images=page.images,cells=0},DEFAULT_STYLE)
  local widest=width
  for _, row in ipairs(rows) do widest=math.max(widest,row.width) end
  page.rows,page.width,page.line_count,page.layout_width=rows,widest,#rows,width
end

---Parse MTML and layout the physical rows at a stable viewport width.
---The optional third parameter is measured in terminal characters.
function mod.page_from_mtml(mtml, images, width)
  if type(mtml) ~= "string" then return nil, "String expected got "..type(mtml).." instead" end
  mtml=mtml:gsub("\r\n","\n"):gsub("\r","\n")
  local tokens,err=lex(mtml)
  if not tokens then return nil,err end
  local tree,parse_error=parse_tree(tokens)
  if not tree then return nil,parse_error end
  local invalid=check_attrs(tree)
  if invalid then return nil,invalid end
  local page={content=tree.children,title="Untitled",images=type(images)=="table" and images or {}}
  layout(page,natural_number(width,1,MAX_WIDTH) or DEFAULT_WIDTH)
  return page
end

function mod.get_page_size(page)
  return page.width,page.line_count
end

-- The render and hit-test paths share the exact same clipped row spans.
function mod.render_page(terminal,page,scroll)
  local width,height=terminal.getSize()
  local buttons=array {}
  local first=math.max(1,math.min(math.floor(scroll or 1),page.line_count))
  terminal.setBackgroundColor(colors.black)
  terminal.setTextColor(colors.white)
  terminal.clear()
  for y=1,math.min(height,page.line_count-first+1) do
    local row=page.rows[first+y-1]
    if row.bg and row.bg~="black" then
      terminal.setBackgroundColor(colors[row.bg] or colors.white)
      terminal.setCursorPos(1,y)
      terminal.clearLine()
    end
    for _,part in ipairs(row) do
      local room=width-part.x+1
      if room>0 then
        local text=part.text:sub(1,room)
        terminal.setCursorPos(part.x,y)
        if part.blit then
          terminal.blit(text,part.blit[1]:sub(1,room),part.blit[2]:sub(1,room))
        else
          terminal.setTextColor(colors[part.fg] or colors.white)
          terminal.setBackgroundColor(colors[part.bg] or colors.black)
          terminal.write(text)
        end
        if #text>0 and (part.button or part.link or part.textbox) then
          buttons:push({y=y,left=part.x,right=part.x+#text-1,
            button=part.button,link=part.link,textbox=part.textbox})
        end
      end
    end
  end
  return buttons
end

function mod.get_button_at(buttons,x,y)
  for _,hit in ipairs(buttons) do
    if hit.y==y and x>=hit.left and x<=hit.right then return hit end
  end
end

return mod
