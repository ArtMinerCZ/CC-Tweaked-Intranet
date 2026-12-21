-- Native MTML terminal inside Basalt's Program. All navigation state belongs
-- here, so one Rednet worker handles requests for every tab.
local mtml = require("mtml")
local view = term.current()
peripheral.find("modem", rednet.open)
local P = "intranet"
local tabs, active, jobs, serial = {}, 1, {}, 0
local prefs = {home="start", searchEngine="goggles.com", newTabHome=false, theme="ocean"}
local favorites, history = {}, {}
local accents = {ocean=colors.lightBlue, classic=colors.lightGray, forest=colors.lime, amber=colors.yellow, amethyst=colors.pink}
local buttons, localHits, input, notice = {}, {}, nil, ""
local maxY, maxX, width, height = 0, 0, view.getSize()
local unpack = table.unpack or unpack
local function clamp(n,a,b) return math.max(a,math.min(b,n)) end
local function trim(s) return tostring(s or ""):match("^%s*(.-)%s*$") end
local function current() return tabs[active] and tabs[active].entries[tabs[active].index] end
local function entry(address)
    serial=serial+1
    return {uid=serial,address=address,y=0,x=0}
end
local function newTabLocal(address)
    local e=entry(address)
    tabs[#tabs+1]={entries={e},index=1}; active=#tabs
    return e
end
newTabLocal("start")
local function title(a)
    if a=="start" then return "New tab" end
    local site, page=a:match("^([^/]+)/(.+)$")
    if page and page~="home" then return page end
    return site or a
end
local function remember(a)
    if a=="start" then return end
    for i=#history,1,-1 do if history[i]==a then table.remove(history,i) end end
    table.insert(history,1,a)
    while #history>50 do table.remove(history) end
    os.queueEvent("ie_history", history)
end
local function status()
    local t,e=tabs[active],current()
    local list={}
    for i,tab in ipairs(tabs) do
        local v=tab.entries[tab.index]
        list[i]={address=v.address,title=title(v.address),loading=v.loading==true}
    end
    os.queueEvent("ie_state",{
        tabs=list,active=active,address=e.address,back=t.index>1,forward=t.index<#t.entries,
        scroll=e.y,maxScroll=maxY,hScroll=e.x,maxHScroll=maxX,pageHeight=height,
        loading=e.loading==true,connected=e.id~=nil and not e.error,notice=notice~="" and notice or e.error,
    })
end
local function enqueue(e,kind,value,search)
    e.loading=true;e.error=nil;notice=""
    jobs[#jobs+1]={e=e,kind=kind,value=value,search=search}
    os.queueEvent("ie_work")
end
local function request(id,kind,value,timeout)
    if not id then return nil,"Site not found" end
    local ok,sent=pcall(rednet.send,id,{kind,value},P)
    if not ok or sent==false then return nil,"Unable to send request" end
    local deadline=os.clock()+timeout
    repeat
        local remaining=deadline-os.clock()
        if remaining<=0 then break end
        local sender,payload=rednet.receive(P,remaining)
        if not sender then break end
        -- Ignore indexer broadcasts, replies from other servers and the
        -- extra empty colour-table packet emitted by older servers.
        if sender==id and type(payload)=="table" then
            if payload[1]=="page" and type(payload[2])=="string" then return payload end
            if type(payload[1])=="string" and payload[1]:find("404",1,true) then return nil,"Page not found" end
        end
    until false
    return nil,"Request timed out"
end
local function split(address)
    local site,path=address:match("^([^/]+)/?(.*)$")
    return site,path~="" and path or "home"
end
local function lookup(site)
    if not site or site=="" then return nil end
    local ok,id=pcall(rednet.lookup,P,site)
    return ok and id or nil
end
local function applyPayload(e,payload)
    e.source=payload[2];e.images=payload[4]
    e.parsed=nil;e.layoutWidth=nil;e.y=0;e.x=0;e.error=nil
end
local function work(job)
    local e=job.e
    if job.kind=="page" then
        local site,path=split(e.address)
        local id=not (job.search and e.address:find("%s")) and lookup(site) or nil
        local query
        if not id and job.search and not e.address:find("[/.]") then
            query=e.address;e.address=prefs.searchEngine
            site,path=split(e.address);id=lookup(site)
        end
        e.id=id
        if not id then e.error="Site not found";return end
        local payload,err
        -- Goggles' existing addon accepts the exact textbox ID "querry".
        -- Custom engines are opened as pages; no assumed query API.
        if query and site=="goggles.com" then
            payload,err=request(id,"textbox_input",{"querry",query},15)
        else
            payload,err=request(id,"page_request",path,5)
        end
        if payload then applyPayload(e,payload) else e.error=err end
    else
        local payload,err=request(e.id,job.kind,job.value,15)
        if payload then applyPayload(e,payload) else e.actionError=err end
    end
end
local function worker()
    while true do
        while #jobs==0 do os.pullEvent("ie_work") end
        local job=table.remove(jobs,1)
        local ok,err=pcall(work,job)
        if not ok then
            if job.kind=="page" then job.e.error=tostring(err) else job.e.actionError=tostring(err) end
        end
        job.e.loading=false
        os.queueEvent("ie_result",job.e.uid,job.kind)
    end
end
local function startRows(e)
    local rows={}
    local accent=accents[prefs.theme] or colors.lightBlue
    local function row(text,fg,bg,x,action)
        text=tostring(text or "")
        rows[#rows+1]={text=text,fg=fg or colors.white,bg=bg or colors.black,x=x or 3,action=action}
    end
    local function center(text,fg,bg,action)
        row(text,fg,bg,math.max(1,math.floor((width-#text)/2)+1),action)
    end
    local function section(label) row(label,accent);row(("-"):rep(math.max(1,width-4)),colors.gray) end
    row("");row("")
    if e.error then
        center("Unable to load page",colors.red)
        center(e.error,colors.lightGray);center(e.address,colors.lightGray);row("")
        center(" Retry ",colors.black,accent,{"reload"})
        center(" Home ",colors.black,accent,{"navigate",prefs.home})
        return rows
    end
    center(" Intranet Explorer ",colors.black,accent);center("New tab",colors.lightGray);row("")
    center(" Search intranet ",colors.black,accent,{"navigate",prefs.searchEngine})
    center("via "..prefs.searchEngine,colors.lightGray);row("");row("")
    section("Bookmarks")
    if #favorites==0 then row("No bookmarks yet",colors.lightGray) end
    for _,a in ipairs(favorites) do row(title(a).."  -  "..a,accent,nil,nil,{"navigate",a}) end
    row("");section("Recently visited")
    if #history==0 then row("No recent pages",colors.lightGray) end
    for i=1,math.min(10,#history) do local a=history[i];row(a,accent,nil,nil,{"navigate",a}) end
    return rows
end
-- Horizontal cropping adapter keeps MTML's hit coordinates in document
-- space. No new parser API or changes to BIMG decoding are required.
local function croppedTerminal(docWidth,offset)
    if offset==0 and docWidth<=width then return view end
    local x,y=1,1
    local t={}
    function t.getSize() return docWidth,height end
    function t.setCursorPos(a,b) x,y=a,b end
    t.setBackgroundColor=view.setBackgroundColor;t.setTextColor=view.setTextColor
    t.clear=view.clear
    function t.clearLine() view.setCursorPos(1,y);view.clearLine() end
    local function output(s,fg,bg)
        local left=math.max(1,offset+2-x)
        local right=math.min(#s,offset+width+1-x)
        if right>=left then
            view.setCursorPos(x+left-1-offset,y)
            if fg then view.blit(s:sub(left,right),fg:sub(left,right),bg:sub(left,right))
            else view.write(s:sub(left,right)) end
        end
        x=x+#s
    end
    t.write=function(s) output(s) end;t.blit=output
    return t
end
local function drawEditor()
    if not input then view.setCursorBlink(false);return end
    local f=input
    if f.row<1 or f.row>height or f.x<1 or f.x>width then input=nil;view.setCursorBlink(false);return end
    local w=math.max(1,math.min(f.width,width-f.x+1))
    local first=math.max(1,f.cursor-w+1)
    local text=f.text:sub(first,first+w-1)
    view.setTextColor(colors.white);view.setBackgroundColor(colors.gray)
    view.setCursorPos(f.x,f.row);view.write(text..(" "):rep(w-#text))
    view.setCursorPos(clamp(f.x+f.cursor-first,f.x,f.x+w-1),f.row)
    view.setCursorBlink(true)
end
local function draw()
    width,height=view.getSize()
    local e=current()
    localHits={};buttons={};maxX=0;maxY=0
    view.setCursorBlink(false);view.setBackgroundColor(colors.black);view.setTextColor(colors.white);view.clear()
    if e.source and not e.error then
        if e.layoutWidth~=width then
            local ok,p,err=pcall(mtml.page_from_mtml,e.source,e.images,width)
            e.parsed=ok and p or nil;e.layoutWidth=width
            if not e.parsed then e.error=tostring(ok and err or p) end
            if e.parsed then local w,h=mtml.get_page_size(e.parsed);os.queueEvent("page_resize",w,h) end
        end
        if e.parsed and not e.error then
            local w,h=mtml.get_page_size(e.parsed)
            maxY=math.max(0,h-height);maxX=math.max(0,w-width)
            e.y=clamp(e.y,0,maxY);e.x=clamp(e.x,0,maxX)
            buttons=mtml.render_page(croppedTerminal(w,e.x),e.parsed,e.y+1)
        end
    end
    if e.error or (not e.source and not e.loading) or e.address=="start" then
        local rows=startRows(e);maxY=math.max(0,#rows-height);e.y=clamp(e.y,0,maxY);e.x=0
        for y=1,height do
            local r=rows[y+e.y]
            if r and r.x<=width then
                local text=r.text:sub(1,width-r.x+1)
                view.setCursorPos(r.x,y);view.setBackgroundColor(r.bg);view.setTextColor(r.fg);view.write(text)
                if r.action then localHits[#localHits+1]={x=r.x,y=y,w=#text,action=r.action} end
            end
        end
    elseif not e.source and e.loading then
        local text="Loading "..e.address
        view.setCursorPos(1,2<=height and 2 or 1);view.setTextColor(colors.lightGray);view.write(text:sub(1,width))
    end
    drawEditor();status()
end
local function navigate(address,search)
    address=trim(address);if address=="" then return end
    input=nil;notice=""
    local t=tabs[active];local e=entry(address)
    while #t.entries>t.index do table.remove(t.entries) end
    t.entries[#t.entries+1]=e;t.index=#t.entries
    if #t.entries>50 then table.remove(t.entries,1);t.index=t.index-1 end
    if address~="start" then enqueue(e,"page",nil,search) end
    os.queueEvent("addressChange",address)
end
local function reload()
    local e=current();input=nil;notice=""
    if e.address~="start" and not e.loading then e.source=nil;e.parsed=nil;e.layoutWidth=nil;e.y=0;e.x=0;enqueue(e,"page") end
end
local function command(action,a,b)
    local e=current();local t=tabs[active]
    if action=="navigate" then navigate(a,b)
    elseif action=="back" or action=="forward" then
        input=nil;notice="";t.index=clamp(t.index+(action=="back" and -1 or 1),1,#t.entries)
        os.queueEvent("addressChange",current().address)
    elseif action=="reload" then reload()
    elseif action=="new" then
        if #tabs<4 then
            input=nil;notice="";local n=newTabLocal(prefs.newTabHome and prefs.home or "start")
            if n.address~="start" then enqueue(n,"page") end
        else notice="Maximum 4 tabs" end
    elseif action=="tab" and tabs[a] then active=a;input=nil;notice=""
    elseif action=="close" and tabs[a] then
        input=nil;notice=""
        if #tabs==1 then tabs={};local n=newTabLocal(prefs.newTabHome and prefs.home or "start");if n.address~="start" then enqueue(n,"page") end
        else table.remove(tabs,a);if active>a then active=active-1 elseif active==a then active=math.min(active,#tabs) end end
    elseif action=="scroll" then input=nil;e.y=clamp(e.y+(a or 0),0,maxY)
    elseif action=="scrollTo" then input=nil;e.y=clamp(math.floor(a or 0),0,maxY)
    elseif action=="horizontal" then input=nil;e.x=clamp(e.x+(a or 0),0,maxX)
    elseif action=="init" or action=="preferences" then
        prefs=a or prefs;favorites=b or favorites
        if action=="init" and prefs.home~="start" then
            e.address=prefs.home;enqueue(e,"page")
        end
    elseif action=="history" then history=a or {}
    elseif action=="cancelInput" then input=nil
    end
    draw()
end
local function onClick(x,y)
    input=nil
    for _,h in ipairs(localHits) do
        if y==h.y and x>=h.x and x<h.x+h.w then command(unpack(h.action));return end
    end
    local e=current()
    if e.loading then draw();return end
    local hit=mtml.get_button_at(buttons,x+e.x,y)
    if hit then
        if hit.button then enqueue(e,"button_press",hit.button)
        elseif hit.link then navigate(hit.link,false)
        elseif hit.textbox then
            local left=math.max(1,hit.left-e.x)
            input={key=hit.textbox,text="",cursor=1,row=y,x=left,width=math.max(1,math.min(width,hit.right-e.x)-left+1)}
        end
    end
    draw()
end
local function onKey(k)
    local e=current()
    if input then
        local f=input
        if k==keys.enter then input=nil;enqueue(e,"textbox_input",{f.key,f.text})
        elseif k==keys.backspace and f.cursor>1 then f.text=f.text:sub(1,f.cursor-2)..f.text:sub(f.cursor);f.cursor=f.cursor-1
        elseif k==keys.delete then f.text=f.text:sub(1,f.cursor-1)..f.text:sub(f.cursor+1)
        elseif k==keys.left then f.cursor=math.max(1,f.cursor-1)
        elseif k==keys.right then f.cursor=math.min(#f.text+1,f.cursor+1)
        elseif k==keys.home then f.cursor=1
        elseif k==keys["end"] then f.cursor=#f.text+1
        elseif k==keys.escape then input=nil end
    else
        if k==keys.up then e.y=e.y-1
        elseif k==keys.down then e.y=e.y+1
        elseif k==keys.pageUp then e.y=e.y-height
        elseif k==keys.pageDown then e.y=e.y+height
        elseif k==keys.left then e.x=e.x-4
        elseif k==keys.right then e.x=e.x+4
        elseif k==keys.home then e.y=0
        elseif k==keys["end"] then e.y=maxY end
    end
    draw()
end
local function loop()
    draw()
    while true do
        local ev,a,b,c=os.pullEvent()
        if ev=="ie_command" then command(a,b,c)
        elseif ev=="term_resize" then input=nil;draw()
        elseif ev=="mouse_click" and a==1 then onClick(b,c)
        elseif ev=="mouse_scroll" then command("scroll",a)
        elseif ev=="key" then onKey(a)
        elseif (ev=="char" or ev=="paste") and input then
            local f=input;local s=tostring(a):gsub("[\r\n]"," ")
            if #f.text+#s<=4096 then f.text=f.text:sub(1,f.cursor-1)..s..f.text:sub(f.cursor);f.cursor=f.cursor+#s end
            draw()
        elseif ev=="ie_result" then
            for _,tab in ipairs(tabs) do for _,e in ipairs(tab.entries) do
                if e.uid==a then
                    if b=="page" and not e.error then remember(e.address) end
                    if current()==e then notice=e.actionError or "";e.actionError=nil;os.queueEvent("addressChange",e.address) end
                end
            end end
            draw()
        end
    end
end
parallel.waitForAny(loop,worker)
