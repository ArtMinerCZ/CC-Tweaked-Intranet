local SERVER_DATA_FILE = "server.dat"
term.redirect(term.native())
local server_data = {}
--[[ contains:
address = 
{
user
pass
display name = ... ,
keywords = ... ,
description = ... (stored separately)
}
]]
--------------------------------------------------
if os.getComputerLabel() == nil then
	print("Please enter hostname:")
	local hostname = read()
	os.setComputerLabel(hostname)
end



hostname = os.getComputerLabel()

-- Intranet Server / Basalt 2.5 management UI. Install as startup.lua.
-- The Rednet payloads, handlers and existing page/addon loaders are unchanged.
local native = term.native()
local C = colours or _G.colors
local haveBasalt, basalt = pcall(require, "basalt")
if not haveBasalt or type(basalt.createFrame) ~= "function" then
    error("Basalt 2.5 required: wget run https://basalt.madefor.cc/2.5/install.lua",0)
end
local history, logPending = {}, false
local function log(level,...)
    local parts={}
    for i=1,select("#",...) do parts[i]=tostring(select(i,...)) end
    local time= textutils.formatTime and textutils.formatTime(os.time(),true) or "--:--"
    for line in (table.concat(parts," ").."\n"):gmatch("(.-)\n") do
        history[#history+1]={level=level,time=time,text=line}
        if #history>300 then table.remove(history,1) end
    end
    if not logPending then logPending=true;os.queueEvent("intranet_server_log") end
end
local function print(...) log("INFO",...) end
local function printError(...) log("ERR",...) end
peripheral.find("modem", rednet.open)
rednet.host("intranet", hostname)
rednet.host("intranet_admin", hostname)
local PAGE_DIR = "pages"
local ADDON_DIR = "addons"
if not fs.exists("images") then fs.makeDir("images") end

local addons = {}
local addon_inputs = {}

local pages = {}
local colors = {}
local index = {}

local function read_server_data()
    
    local hostname = os.getComputerLabel()
    
    if not fs.exists(SERVER_DATA_FILE) then
        local file = fs.open(SERVER_DATA_FILE, "w")
        file.write([[
user=admin
pass=admin
display_name=Display name
keywords=keyword1,keyword2
description:
Your server description here.
It can have multiple lines.
]])
        file.close()
    end
    
    local file = fs.open(SERVER_DATA_FILE, "r")
    local content = file.readAll()
    file.close()
    
    local data = 
    {
    address = hostname,
    user = "",
    pass = "",
    display_name = "",
    keywords = {},
    description = ""}
    
    local in_description = false
    local desc_lines = {}
    
    for line in content:gmatch("[^\r\n]+") do
        if in_description then
            table.insert(desc_lines, line)
            
        elseif line:sub(1, 13) == "display_name=" then
            data.display_name = line:sub(14)

    	elseif line:sub(1, 5) == "user=" then
        	data.user = line:sub(6)

    	elseif line:sub(1, 5) == "pass=" then
        	data.pass = line:sub(6)
        
        elseif line:sub(1, 9) == "keywords=" then
            local keyword_string = line:sub(10)
            for keyword in keyword_string:gmatch("[^,]+") do
                keyword = keyword:match("^%s*(.-)%s*$")
                if keyword ~= "" then
                    table.insert(data.keywords, keyword)
                end
            end
        
        elseif line == "description:" then
            in_description = true
        end
   end
   
   data.description = table.concat(desc_lines, "\n")
   
   return data
     
end


-- Load pages and color tables
local function loadPages()
    if not fs.exists(PAGE_DIR) then
        fs.makeDir(PAGE_DIR)
    end

    local files = fs.list(PAGE_DIR)
    
    for _, file in ipairs(files) do
        local name = file:gsub("%.%w+$", "")
        local path = fs.combine(PAGE_DIR, file)
        
           local handle = fs.open(path, "r")
           local content = handle.readAll()
           handle.close()
           
           pages[name] = content
           table.insert(index, name)
           
           print("Loaded page:", name)
           
           ::continue::
       end
   
           
end
local function loadAddons()
    
    
    addons = {}
    addon_inputs = {}

    if not fs.exists(ADDON_DIR) then
        fs.makeDir(ADDON_DIR)
    end

    for _, file in ipairs(fs.list(ADDON_DIR)) do
        if file:sub(-4) == ".lua" then
            local addon_name = file:sub(1, -5)
            local require_path = ADDON_DIR .. "." .. addon_name

            package.loaded[require_path] = nil

            local ok, addon = pcall(require, require_path)

            if ok and type(addon) == "table" then
                addons[addon_name] = addon
                print("Loaded addon:", addon_name)

                if type(addon.input) == "function" then
                    local input_ok, inputs = pcall(addon.input)

                    if input_ok and type(inputs) == "table" then
                        for input_id, _ in pairs(inputs) do
                            addon_inputs[input_id] = addon
                        end

                        print("Loaded inputs for addon:", addon_name)
                    else
                        printError("Addon input() failed: " .. addon_name)
                        if not input_ok then
                            printError(inputs)
                        end
                    end
                end
            else
                printError("Failed to load addon: " .. addon_name)
                printError(addon)
            end
        end
    end
end

loadPages()
loadAddons()
read_server_data()

local function reload()
    log("INFO","Reloading server content")
    pages = {}
    addons = {}
    addon_inputs = {}
    index = {}
    
    read_server_data()
    
    loadPages()
    loadAddons()
    os.queueEvent("intranet_server_refresh")
end

local function update_sw()
    fs.delete("startup.lua")
    shell.run("wget https://raw.githubusercontent.com/ArtMinerCZ/CC-Tweaked-Intranet/refs/heads/main/server.lua startup.lua")
    shell.run("startup.lua")
end

print("Intranet server active. Pages loaded:", #index)
print(hostname)


-- Optional fourth payload field. Only publish simple filenames in images/.
local function page_payload(source, page_colors)
    local assets, seen, remaining = {}, {}, 65536
    for attrs in source:gmatch("<%s*img%s+([^>]-)/%s*>") do
        local name = attrs:match('%f[%a]src%s*=%s*"([^"]+)"')
        if name and name:match("^[%w_%-][%w_.%-]*%.bimg$") and not seen[name] then
            seen[name] = true
            local path = fs.combine("images", name)
            if fs.exists(path) and not fs.isDir(path) and fs.getSize(path) <= remaining then
                local file = fs.open(path, "rb")
                if file then
                    local data = file.readAll() or ""
                    file.close()
                    assets[name] = data
                    remaining = remaining - #data
                end
            end
        end
    end
    if next(assets) then return {"page", source, page_colors or {}, assets} end
    return {"page", source, page_colors}
end

-- processes page requests and send payloads
local function page_request(id ,request)

    --type of request
    if request == "index" then
        --assembles index payload
        local payload_type = "index"
        local payload = {
        payload_type,
        index}
        
        --sends index payload, logs it
        os.sleep(0.5)
        rednet.send(id, payload, "intranet")
        print(("Sent index to %d"):format(id))

    elseif pages[request] then
        local payload = page_payload(pages[request], colors[request])
        -- send payload, page + colors, logs it
        rednet.send(id, payload, "intranet")
        print(("Sent page '%s' text to %d"):format(request, id))

    else
        rednet.send(id, {"404 - Page not found"}, "intranet")
        rednet.send(id, {}, "intranet") -- empty color table
        print(("Unknown page request '%s' from %d"):format(tostring(request), id))
    end
end

local function shutdown()
    error(0)
end




local function process_admin(id, message)

    if message[1] == "fetch_file" then
        --requires file's path, eg pages/home.lua
        local file_path = message[2]
        
        
        ok, file_read = pcall(fs.open, file_path, "r")
        if fs.exists(file_path) then
            local file = file_read.readAll()
            file_read.close()
            
            rednet.send(id, {"fetch_file", file}, "intranet_admin")
        end    

    elseif message[1] == "upload_file" then
        
        local upload_file = message[2]
        local path = upload_file[1]
        local file = upload_file[2]
        
        if path and file then
            file_write = fs.open(path, "w")
            
            file_write.write(file)
            file_write.close()
            reload()
        end
    
    elseif message[1] == "update_sw" then
        update_sw()
    
    elseif message[1] == "reload" then
        reload()
        
	elseif message[1] == "reboot" then
		os.reboot()
	
	
	elseif message[1] == "data_request" then
        print("Sending server data")
        rednet.send(id, read_server_data(), "intranet_admin")
    
    elseif message[1] == "list_files" then
        local path = message[2] or "rom"
        
        local list = fs.list(path)
        
        rednet.send(id, {"list_files", list}, "intranet_admin")
    
    end
 
end

local function process_message(id, message)

    --receives message over intranet protocol
    -- message format:
    -- {message type, content}
    
    -- message types: page_request, click
    
    
    -- sort messages by type
    if message[1] == "page_request" then
        local request = message[2]
        -- starts function page_request with pars
        page_request(id, request)
    elseif message[1] == "indexer" then
    
        local info = read_server_data()
        
        local page_index = {
            info.address,
            info.keywords,
            info.display_name,
            info.description
            }
    
        
        
        rednet.send(id, page_index, "intranet")
                
    elseif message[1] == "button_press" then
        print(id, message[2])
	local button_input = message[2]
	local input_id = button_input
	local input_value = true
			
	print(id, button_input, "pressed")

	local addon = addon_inputs[input_id]

	if addon and addon.receive_input then
	    addon_output = addon.receive_input(id, input_id, input_value)
	    if type(addon_output) == "string" then
		rednet.send(id, page_payload(addon_output), "intranet")
	    end

		
	end



    elseif message[1] == "textbox_input" then
	local textbox_input = message[2]
	local input_id = textbox_input[1]
	local input_value = textbox_input[2]
			
	print(id, textbox_input[1], textbox_input[2])

	local addon = addon_inputs[input_id]

	if addon and addon.receive_input then
	    addon_output = addon.receive_input(id, input_id, input_value)
	    if type(addon_output) == "string" then
		rednet.send(id, page_payload(addon_output), "intranet")
	    end

		
	end
    
end
end

local function receive_message()
    while true do
    local id, message, protocol = rednet.receive()
    
    if protocol == "intranet" then
        process_message(id, message)
    elseif protocol == "intranet_admin" then
        print("Received admin message")
        
        local logins = message[2]
        
        local sec_user = read_server_data().user
        local sec_pass = read_server_data().pass
        
        
            process_admin(id, message)
            
        
   
    
    end
    end
end



-- Local management UI. No new Rednet messages are introduced.
local function runUI()
    local main=basalt.createFrame(native)
    assert(type(main.addTextBox)=="function" and type(main.addCanvas)=="function", "Basalt 2.5 TextBox and Canvas required")
    main.background=C.black
    local W,H=native.getSize()
    local view="files"
    local selected, expanded="",{[""]=true,pages=true,images=true,addons=true}
    local filesScroll, logScroll, imageX, imageY=0,0,0,0
    local paused, pauseHistory=false,nil
    local mounts, driveNames={},{}
    local diskEpoch={}
    local clipboard, doc, box, imageMode
    local screen, modal, menu, logCanvas, statusLabel, countLabel, dirtyLabel, numberCanvas, cursorLabel
    local notice="Server is running."
    local exiting, wantedUpdate, consoleCommand=false,false,nil
    local held={}
    local rebuild, switch, showDialog, openSelected, save, openTag, drawStatus
    local function clamp(n,a,b)return math.max(a,math.min(b,n))end
    local function clip(s,w)
        s=tostring(s or ""):gsub("[\r\n]"," ")
        if #s<=w then return s end
        if w<4 then return s:sub(1,w) end
        return s:sub(1,w-3).."..."
    end
    local function label(p,x,y,w,s,fg,bg)
        return p:addLabel{x=x,y=y,width=math.max(1,w),height=1,text=clip(s,w),foreground=fg or C.white,background=bg or false}
    end
    local function button(p,x,y,w,s,fn,bg,fg)
        local b=p:addButton{x=x,y=y,width=w,height=1,text=clip(s,w),background=bg or C.gray,foreground=fg or C.white,z=2}
        b:setStateStyle("hover",{background=bg or C.gray,foreground=fg or C.white})
        b:onClick(function(_,mouse)if mouse==1 or mouse==nil then fn()end end)
        return b
    end
    local function canvas(p,x,y,w,h,fn)
        return p:addCanvas{x=x,y=y,width=math.max(1,w),height=math.max(1,h),background=C.black,draw=fn}
    end
    -- One-pixel-block rules from CC's native semigraphics charset.
    -- A horizontal stripe uses the two middle blocks of a 2x3 cell;
    -- the vertical stripe uses the three left blocks.
    local function rule(p,x,y,w,h,vertical,major)
        local glyph=string.char(vertical and 149 or 140)
        local c=canvas(p,x,y,w,h,function(_,buf)
            buf:fill(1,1,w,h,glyph,major and C.lightGray or C.gray,C.black)
        end)
        c.disabled=true
        return c
    end
    local function status(s)
        notice=s
        if drawStatus then drawStatus() end
    end
    local function safe(fn)
        local ok,err=pcall(fn)
        if not ok then log("ERR",err);status("Error: "..tostring(err));return false end
        return true
    end
    local function name(p)return p=="" and "Server (HDD)" or fs.getName(p)end
    local function pathText(p)return "/"..p end
    local function within(p,root)return p==root or p:sub(1,#root+1)==root.."/"end
    local function mountFor(p)
        for path,info in pairs(mounts)do if within(p,path) then return info end end
    end
    local function diskToken(p)
        local m=mountFor(p);return m and (m.side..":"..tostring(m.id)..":"..tostring(diskEpoch[m.side]or 0)) or nil
    end
    local function refreshDrives()
        mounts,driveNames={},{}
        for _,side in ipairs(peripheral.getNames())do
            local isDrive=peripheral.getType(side)=="drive" or (peripheral.hasType and peripheral.hasType(side,"drive"))
            if isDrive then
                driveNames[#driveNames+1]=side
                local ok,path=pcall(peripheral.call,side,"getMountPath")
                if ok and type(path)=="string" and fs.exists(path) then
                    path=fs.combine("",path)
                    local _,id=pcall(peripheral.call,side,"getDiskID")
                    local _,title=pcall(peripheral.call,side,"getDiskLabel")
                    mounts[path]={side=side,path=path,id=id,label=type(title)=="string" and title or nil}
                end
            end
        end
        table.sort(driveNames)
        if not fs.exists(selected) then selected="" end
    end
    local function childPaths(p)
        if not fs.exists(p) or not fs.isDir(p) then return {} end
        local out={}
        for _,n in ipairs(fs.list(p))do
            local path=fs.combine(p,n)
            if not (p=="" and mounts[path]) then out[#out+1]=path end
        end
        table.sort(out,function(a,b)
            local ad,bd=fs.isDir(a),fs.isDir(b)
            if ad~=bd then return ad end
            return a:lower()<b:lower()
        end)
        return out
    end
    local function destination()return fs.exists(selected) and fs.isDir(selected) and selected or fs.getDir(selected)end
    local function protected(p)return p=="" or mounts[p]~=nil end
    local function validName(n)return n~="" and n~="." and n~=".." and not n:find("[/\\%c]")end
    local function assertWritable(p)assert(not fs.isReadOnly(p),"Read-only path: "..p)end
    local function fileData(p,limit)
        assert(fs.exists(p) and not fs.isDir(p),"File no longer exists")
        assert(fs.getSize(p)<=(limit or 262144),"File too large for editor (256 KiB limit)")
        local f,err=fs.open(p,"rb");assert(f,err or "Cannot open file")
        local ok,s=pcall(f.readAll);f.close();assert(ok,s);return s or ""
    end
    -- Preserve the original file if a write fails (e.g. a full floppy).
    local function writeFile(p,data)
        assertWritable(p);assertWritable(fs.getDir(p))
        local base=p..".intranet-tmp";local tmp=base;local i=0
        while fs.exists(tmp) or fs.exists(tmp..".bak")do i=i+1;tmp=base..i end
        local backup=tmp..".bak"
        local f,err=fs.open(tmp,"wb");assert(f,err or "Cannot create temporary file")
        local ok,why=pcall(function()f.write(data);f.close()end)
        if not ok then pcall(f.close);pcall(fs.delete,tmp);error(why,0)end
        local moved=false
        ok,why=pcall(function()
            if fs.exists(p)then fs.move(p,backup);moved=true end
            fs.move(tmp,p)
        end)
        if not ok then
            if moved and not fs.exists(p)then pcall(fs.move,backup,p)end
            if fs.exists(tmp)then pcall(fs.delete,tmp)end
            error(why,0)
        end
        if moved then fs.delete(backup)end
    end
    local function refreshContent()
        local ok,err=pcall(reload)
        if ok then log("OK",#index.." pages loaded; images available on request");status("Server reloaded.")
        else log("ERR","Reload failed:",err);status("Reload failed: "..tostring(err))end
        return ok
    end
    local function changed(s)
        if doc then doc.text=s end
        if dirtyLabel and doc then dirtyLabel.text=doc.text~=doc.original and "Modified" or "Saved";dirtyLabel.foreground=doc.text~=doc.original and C.yellow or C.lightGray end
        if numberCanvas then numberCanvas:markDirty()end
    end
    local function split(s)local t={}for l in (s.."\n"):gmatch("(.-)\n")do t[#t+1]=l end;return t end
    local function offset(s,line,col)
        local ls=split(s);line=clamp(line or 1,1,#ls);local n=0
        for i=1,line-1 do n=n+#ls[i]+1 end
        return n+clamp(col or 1,1,#ls[line]+1)-1
    end
    local function locate(s,n)
        local ls=split(s);n=clamp(n,0,#s)
        for i,l in ipairs(ls)do if n<=#l then return i,n+1 end;n=n-#l-1 end
        return #ls,#ls[#ls]+1
    end
    -- Basalt 2.5 exposes selection text but not a cursor setter. Keep the
    -- pinned TextBox cursor/selection fields when switching views or inserting tags.
    local function capture()
        if not box or not doc then return end
        doc.text=box.text
        doc.cursor=offset(doc.text,rawget(box,"_curLine"),rawget(box,"_curCol"))
        local sl,sc=rawget(box,"_selLine"),rawget(box,"_selCol")
        doc.anchor=sl and offset(doc.text,sl,sc) or nil
        doc.viewY=rawget(box,"_viewY") or 0;doc.viewX=rawget(box,"_viewX") or 0
    end
    local function positionBox()
        if not box or not doc then return end
        local l,c=locate(doc.text,doc.cursor or 0)
        rawset(box,"_curLine",l);rawset(box,"_curCol",c)
        if doc.anchor then local a,b=locate(doc.text,doc.anchor);rawset(box,"_selLine",a);rawset(box,"_selCol",b)else rawset(box,"_selLine",nil);rawset(box,"_selCol",nil)end
        rawset(box,"_viewY",clamp(doc.viewY or 0,math.max(0,l-box.height),l-1))
        rawset(box,"_viewX",clamp(doc.viewX or 0,math.max(0,c-box.width+1),c-1));box:markDirty()
    end
    local function replaceSelection(text,lo,hi)
        capture();if not doc then return end
        local a,b=doc.cursor or 0,doc.anchor or doc.cursor or 0
        if a>b then a,b=b,a end
        doc.text=doc.text:sub(1,a)..text..doc.text:sub(b+1)
        doc.anchor=lo and a+lo or nil;doc.cursor=hi and a+hi or a+#text
        if box then box.text=doc.text;positionBox();box:focus()end
        changed(doc.text)
    end
    local function closeModal()if modal then modal:destroy();modal=nil end end
    local function closeMenu()if menu then menu:destroy();menu=nil end end
    local function cleanDialog()closeModal();closeMenu()end
    local function f(key,title,value,options)return{key=key,title=title,value=tostring(value or ""),options=options}end
    showDialog=function(title,message,fields,done,confirm)
        capture();cleanDialog()
        local w=math.min(W-2,58);local h=math.min(H-2,5+#fields)
        modal=main:addFrame{x=math.floor((W-w)/2)+1,y=math.floor((H-h)/2)+1,width=w,height=h,background=C.gray,z=50}
        label(modal,1,1,w," "..title,C.white,C.blue)
        label(modal,2,2,w-2,message or "",C.white)
        local inputs,inputControls={},{}
        local function submit()
            local v={};for k,read in pairs(inputs)do v[k]=read()end
            closeModal();done(v)
        end
        for i,field in ipairs(fields)do
            local y=i+2;local x=math.min(17,math.floor(w/3)+1)
            label(modal,2,y,x-2,field.title,C.lightGray)
            if field.options and #field.options>0 then
                local at=1;for k,v in ipairs(field.options)do if v==field.value then at=k end end
                local b;b=button(modal,x,y,w-x,field.options[at]~="" and field.options[at] or "(default)",function()
                    at=at%#field.options+1;b.text=field.options[at]~="" and field.options[at] or "(default)"
                end,C.black,C.lightBlue)
                inputs[field.key]=function()return field.options[at]end
            else
                local input=modal:addInput{x=x,y=y,width=w-x,height=1,text=field.value,background=C.black,foreground=C.white,z=2}
                inputs[field.key]=function()return input.text end
                inputControls[#inputControls+1]=input
                if i==1 then input:focus()end
            end
        end
        for i,input in ipairs(inputControls)do
            local nextInput=inputControls[i+1]
            input:onEnter(function()if nextInput then nextInput:focus()else submit()end end)
        end
        button(modal,2,h-1,9,"Cancel",function()closeModal();if box then box:focus()end end,C.black)
        button(modal,w-13,h-1,12,confirm or "OK",submit,C.blue)
    end
    local function chooseFile(p,showImage)
        local function doOpen()
            safe(function()
                local s=fileData(p);assert(not s:find("\0",1,true),"Binary file; use Copy instead")
                doc={path=p,text=s,original=s,cursor=0,viewY=0,viewX=0,disk=diskToken(p)}
                box=nil;imageMode=showImage and p:lower():match("%.bimg$")~=nil;imageX,imageY=0,0
                selected=p;switch("editor");status("Opened "..pathText(p))
            end)
        end
        capture()
        if doc and doc.path==p and doc.disk==diskToken(p) then imageMode=showImage and p:lower():match("%.bimg$")~=nil;switch("editor");return end
        if doc and doc.text~=doc.original then showDialog("Unsaved changes","Discard changes to "..name(doc.path).."?",{},doOpen,"Discard")else doOpen()end
    end
    openSelected=function()
        if fs.exists(selected) and fs.isDir(selected)then expanded[selected]=true;rebuild()
        elseif fs.exists(selected)then chooseFile(selected,selected:lower():match("%.bimg$")~=nil)end
    end
    save=function()
        capture();if not doc then return end
        local function commit()
            safe(function()
                assert(doc.disk==diskToken(doc.path),"Disk changed; reopen the file before saving")
                assert(fs.exists(doc.path),"File removed; changes kept in editor")
                writeFile(doc.path,doc.text);doc.original=doc.text;changed(doc.text)
                log("OK","Saved",doc.path);local ok=refreshContent()
                if ok then status("Saved + reloaded: "..name(doc.path))end
                if imageMode then rebuild()elseif box then box:focus()end
            end)
        end
        safe(function()
            assert(doc.disk==diskToken(doc.path),"Disk changed; reopen the file before saving")
            local old=fileData(doc.path)
            if old~=doc.original then showDialog("File changed","Overwrite external changes?",{},commit,"Overwrite")else commit()end
        end)
    end
    local function revert()
        if not doc then return end;capture()
        showDialog("Revert","Discard edits and read the file again?",{},function()
            safe(function()doc.text=fileData(doc.path);doc.original=doc.text;doc.cursor=0;doc.anchor=nil;doc.viewX=0;doc.viewY=0;doc.disk=diskToken(doc.path);box=nil;rebuild();status("Reverted.")end)
        end,"Revert")
    end
    local function make(isDir)
        local base=destination()
        showDialog(isDir and "New folder" or "New file","Create in "..pathText(base),{f("name","Name",isDir and "folder" or "new.mtml")},function(v)
            safe(function()
                assert(validName(v.name),"Invalid file name");local p=fs.combine(base,v.name)
                assert(not fs.exists(p),"Already exists");assertWritable(base)
                assert(not (isDir and (base==PAGE_DIR or base==ADDON_DIR or base=="images")),"Content folders must remain flat")
                if isDir then fs.makeDir(p)else writeFile(p,"")end
                selected=p;expanded[base]=true;log("OK","Created",p);refreshContent();rebuild()
                if not isDir then chooseFile(p,false)end
            end)
        end,"Create")
    end
    local function copy()
        if protected(selected)then status("Select a file or folder first.");return end
        clipboard={path=selected,disk=diskToken(selected)};status("Copied "..name(selected)..". Select destination and Paste.");rebuild()
    end
    local function paste()
        safe(function()
            assert(clipboard,"Clipboard empty")
            local src=clipboard.path;assert(fs.exists(src) and clipboard.disk==diskToken(src),"Source no longer available")
            local base=destination();local p=fs.combine(base,name(src));assertWritable(base)
            assert(not fs.exists(p),"Destination already exists")
            assert(not within(base,src),"Cannot copy a folder into itself")
            assert(not (fs.isDir(src) and (base==PAGE_DIR or base==ADDON_DIR or base=="images")),"Content folders must remain flat")
            local ok,why=pcall(fs.copy,src,p)
            if not ok then if fs.exists(p)then pcall(fs.delete,p)end;error(why,0)end
            selected=p;expanded[base]=true;log("OK","Copied to",p);refreshContent();rebuild();status("Copied "..pathText(p))
        end)
    end
    local function rename()
        local p=selected;if protected(p)then return end
        showDialog("Rename",pathText(p),{f("name","Name",name(p))},function(v)
            safe(function()
                assert(validName(v.name),"Invalid name");local n=fs.combine(fs.getDir(p),v.name)
                if n==p then return end
                assert(not fs.exists(n),"Already exists");assertWritable(p);assertWritable(fs.getDir(p));fs.move(p,n)
                if doc and within(doc.path,p)then doc.path=n..doc.path:sub(#p+1);doc.disk=diskToken(doc.path)end
                if expanded[p]then expanded[n]=true;expanded[p]=nil end
                selected=n;log("OK","Renamed",p,"to",n);refreshContent();rebuild()
            end)
        end,"Rename")
    end
    local function delete()
        local p=selected;if protected(p)then return end
        showDialog("Delete","Permanently remove "..pathText(p).."?",{},function()
            safe(function()
                assertWritable(p);assertWritable(fs.getDir(p));fs.delete(p)
                if doc and within(doc.path,p)then doc=nil;box=nil;imageMode=false end
                selected=fs.getDir(p);log("WARN","Deleted",p);refreshContent();rebuild()
            end)
        end,"Delete")
    end
    local function eject()
        local m=mountFor(selected)
        if not m then status("Select a mounted floppy first.");return end
        capture();if doc and within(doc.path,m.path)and doc.text~=doc.original then status("Save or revert the floppy file first.");return end
        safe(function()peripheral.call(m.side,"ejectDisk");diskEpoch[m.side]=(diskEpoch[m.side]or 0)+1;refreshDrives();rebuild();log("INFO","Ejected",m.path);status("Floppy ejected")end)
    end
    local function decode(raw)
        if type(raw)~="string" or #raw>65536 then return nil,"BIMG exceeds server size limit"end
        local ok,data=pcall(textutils.unserialize,raw)
        local frame=ok and type(data)=="table" and data[1]
        if type(frame)~="table"or #frame==0 or #frame>1024 then return nil,"Invalid BIMG frame"end
        local w,rows=nil,{}
        for _,r in ipairs(frame)do
            if type(r)~="table"or type(r[1])~="string"or type(r[2])~="string"or type(r[3])~="string"then return nil,"Invalid BIMG row"end
            w=w or #r[1]
            if w<1 or w>512 or #r[1]~=w or #r[2]~=w or #r[3]~=w or r[2]:find("[^%x]")or r[3]:find("[^%x]")then return nil,"Invalid BIMG row size or palette"end
            rows[#rows+1]={r[1],r[2]:lower(),r[3]:lower()}
        end
        return {width=w,height=#rows,rows=rows}
    end
    local function imagePanel(p,x,y,w,h,raw,full)
        local img,err=decode(raw)
        if not img then label(p,x,y,w,err,C.yellow);return end
        local ch=math.max(1,h-2)
        label(p,x,y,w,("%d x %d characters | BIMG"):format(img.width,img.height),C.lightGray)
        local iw=math.min(w,img.width)
        imageX=clamp(imageX,0,math.max(0,img.width-w));imageY=clamp(imageY,0,math.max(0,img.height-ch))
        local cv=canvas(p,x,y+1,w,ch,function(_,buf)
            local left=math.max(1,math.floor((w-iw)/2)+1)
            for i=1,math.min(ch,img.height-imageY)do
                local r=img.rows[imageY+i];local a,b=imageX+1,imageX+iw
                buf:drawBlit(left,i,r[1]:sub(a,b),r[2]:sub(a,b),r[3]:sub(a,b))
            end
        end)
        local function pan(dx,dy)
            imageX=clamp(imageX+dx,0,math.max(0,img.width-w));imageY=clamp(imageY+dy,0,math.max(0,img.height-ch));cv:markDirty()
        end
        cv:onScroll(function(_,direction)pan(0,direction*3)end)
        if full then
            button(p,x,y+h-1,3,"<",function()pan(-4,0)end);button(p,x+3,y+h-1,3,">",function()pan(4,0)end)
            button(p,x+6,y+h-1,3,"^",function()pan(0,-3)end);button(p,x+9,y+h-1,3,"v",function()pan(0,3)end)
            button(p,x+13,y+h-1,12,"View source",function()imageMode=false;rebuild()end,C.blue)
        else
            button(p,x,y+h-1,3,"<",function()pan(-4,0)end);button(p,x+3,y+h-1,3,">",function()pan(4,0)end)
            button(p,x+6,y+h-1,3,"^",function()pan(0,-3)end);button(p,x+9,y+h-1,3,"v",function()pan(0,3)end)
            button(p,x+13,y+h-1,math.min(16,w-13),"Open preview >",function()chooseFile(selected,true)end,C.blue)
        end
    end
    local colorNames={"","white","orange","magenta","lightBlue","yellow","lime","pink","gray","lightGray","cyan","purple","blue","brown","green","red","black"}
    local alignment={"left","center","right","justify"}
    local function attr(k,v)
        v=tostring(v or "");assert(not v:find('["\r\n]'),"Invalid attribute value")
        return v~="" and k..'="'..v..'"' or nil
    end
    local function attrs(...)
        local a={}for i=1,select("#",...)do local v=select(i,...);if v then a[#a+1]=v end end
        return table.concat(a,", ")
    end
    local function wrap(tag,a,s)
        local pre="<"..tag..(a~=""and " "..a or "")..">"
        return pre..s.."</"..tag..">",#pre,#pre+#s
    end
    local function int(s,min,max)
        local n=tonumber(s);assert(n and n==math.floor(n) and n>=min and n<=max,"Enter integer "..min.."-"..max);return tostring(n)
    end
    local tags={
        {id="color",group="Text",label="Color",key="c",fields=function()return {f("text","Text color","cyan",colorNames),f("bg","Background","",colorNames)}end,make=function(v,s)return wrap("color",attrs(attr("text",v.text),attr("bg",v.bg)),s~=""and s or "Text")end},
        {id="nowrap",group="Text",label="No wrap",key="n",make=function(v,s)return wrap("nowrap","",s~=""and s or "Preformatted text")end},
        {id="comment",group="Text",label="Comment",key="m",make=function(v,s)s=s~=""and s or "Comment";return "<!"..s..">",2,2+#s end},
        {id="p",group="Layout",label="Paragraph",key="p",fields=function()return {f("width","Width",40),f("indent","Indent",0),f("align","Align","left",alignment)}end,make=function(v,s)return wrap("p",attrs("width="..int(v.width,1,512),"indent="..int(v.indent,0,511),attr("align",v.align)),s~=""and s or "Paragraph text")end},
        {id="table",group="Layout",label="Table",key="t",fields=function()return {f("widths","Widths","16,12,16"),f("border","Border","full",{"full","half","none"}),f("align","Align","left",{"left","center","right"}),f("padding","Padding",1,{"0","1","2","3"})}end,make=function(v,s)
            local widths={};for part in (v.widths..","):gmatch("(.-),")do part=part:match("^%s*(.-)%s*$");widths[#widths+1]=part=="auto"and part or int(part,1,512)end
            local body=s;if body==""then local a,b={},{};for i=1,#widths do a[i]="Column "..i;b[i]="Text"end;body="\n"..table.concat(a," | ").."\n"..table.concat(b," | ").."\n"end
            return wrap("table",attrs(attr("widths",table.concat(widths,",")),attr("border",v.border),attr("align",v.align),"padding="..v.padding),body)
        end},
        {id="hr",group="Layout",label="Horizontal rule",key="h",fields=function()return {f("line","Character","-")}end,make=function(v)return v.line=="-"and "<hr/>"or "<hr "..attr("line",v.line~=""and v.line or "-").."/>"end},
        {id="br",group="Layout",label="Line break",key="r",make=function()return "<br/>"end},
        {id="link",group="Inputs",label="Link",key="l",fields=function(s)
            return {f("src","Address",hostname.."/home"),f("text","Link text",s:find("[\r\n]") and "" or s)}
        end,make=function(v,s)return wrap("link",assert(attr("src",v.src),"Address required"),v.text~="" and v.text or s~=""and s or "Link text")end},
        {id="button",group="Inputs",label="Button",key="b",fields=function(s)
            return {f("id","Button ID","details"),f("text","Button text",s:find("[\r\n]") and "" or s)}
        end,make=function(v,s)return wrap("button",assert(attr("id",v.id),"ID required"),v.text~="" and v.text or s~=""and s or "Button")end},
        {id="textbox",group="Inputs",label="Textbox",key="x",fields=function()return {f("id","Input ID","query")}end,make=function(v,s)return wrap("textbox",assert(attr("id",v.id),"ID required"),s~=""and s or "Enter text")end},
        {id="img",group="Media",label="BIMG image",key="i",fields=function()
            local imgs={};for _,p in ipairs(childPaths("images"))do if p:match("%.bimg$") and not fs.isDir(p)then imgs[#imgs+1]=name(p)end end
            return {f("src","Image",imgs[1]or "image.bimg",#imgs>0 and imgs or nil),f("align","Align","center",{"left","center","right"}),f("alt","Alt text","Image unavailable")}
        end,make=function(v)return "<img "..attrs(assert(attr("src",v.src),"Image required"),attr("align",v.align),attr("alt",v.alt)).."/>"end},
    }
    local function isMTML()return doc and (doc.path:lower():match("%.mtml$") or within(doc.path,PAGE_DIR))end
    local function insertTag(tag)
        if not box or not isMTML() then return end
        capture();closeMenu()
        local a,b=doc.cursor or 0,doc.anchor or doc.cursor or 0
        if a>b then a,b=b,a end
        local text=doc.text:sub(a+1,b)
        local function apply(v)
            safe(function()
                local inserted,lo,hi=tag.make(v,text)
                -- On dialog close the TextBox cursor and selection still belong to the same draft.
                replaceSelection(inserted,lo,hi);status("Inserted <"..tag.id.."> | LAlt+"..tag.key:upper())
            end)
        end
        local fields=tag.fields and tag.fields(text)or {}
        if #fields>0 then showDialog("Insert <"..tag.id..">","Set attributes (click options to cycle)",fields,apply,"Insert")else apply({})end
    end
    openTag=function(group,x,y)
        capture();closeMenu();closeModal()
        local choices={};for _,tag in ipairs(tags)do if group=="All"or tag.group==group then choices[#choices+1]=tag end end
        local w=math.min(29,W);local h=#choices+1
        menu=main:addFrame{x=clamp(x,1,W-w+1),y=clamp(y,1,H-h+1),width=w,height=h,background=C.gray,z=40}
        label(menu,1,1,w," Insert MTML tag",C.white,C.blue)
        for i,tag in ipairs(choices)do
            local t=tag;button(menu,1,i+1,w,string.format("%-18s LAlt+%s",t.label,t.key:upper()),function()insertTag(t)end,C.gray)
        end
    end
    local function makeTree(p,x,y,w,h)
        local rows={}
        local function add(path,depth)
            local dir=fs.isDir(path);rows[#rows+1]={path=path,depth=depth,dir=dir}
            if dir and expanded[path] then for _,child in ipairs(childPaths(path))do add(child,depth+1)end end
        end
        add("",0)
        local paths={};for path in pairs(mounts)do paths[#paths+1]=path end;table.sort(paths)
        for _,path in ipairs(paths)do add(path,0)end
        for _,side in ipairs(driveNames)do
            local found=false;for _,m in pairs(mounts)do if m.side==side then found=true end end
            if not found then rows[#rows+1]={empty=true,side=side,depth=0}end
        end
        filesScroll=clamp(filesScroll,0,math.max(0,#rows-h))
        local function draw(_,buf)
            for i=1,h do
                local r=rows[i+filesScroll];if not r then break end
                local bg=r.path==selected and C.blue or C.black
                buf:fill(1,i,w,1," ",C.white,bg)
                if r.empty then buf:blit(1,i,clip("  [FD] "..r.side.." (empty)",w-1),C.lightGray,bg)
                else
                    local m=mounts[r.path];local n=m and ("Floppy: "..(m.label or m.path))or name(r.path)
                    local prefix=string.rep(" ",r.depth*2)..(r.dir and (expanded[r.path] and "v "or "> ")or (r.path:lower():match("%.bimg$")and "# "or "- "))
                    local fg=m and C.cyan or r.path==""and C.lightBlue or r.dir and C.yellow or C.white
                    buf:blit(1,i,clip(prefix..n..(r.dir and r.path~=""and not m and "/"or ""),w-1),fg,bg)
                end
            end
            if #rows>h then
                local thumb=math.max(1,math.floor(h*h/#rows));local top=1+math.floor((h-thumb)*filesScroll/(#rows-h))
                buf:fill(w,1,1,h," ",C.white,C.gray);buf:fill(w,top,1,thumb," ",C.white,C.cyan)
            end
        end
        local cv=canvas(p,x,y,w,h,draw)
        cv:onScroll(function(_,direction)filesScroll=clamp(filesScroll+direction*3,0,math.max(0,#rows-h));cv:markDirty()end)
        cv:onClick(function(_,mouse,cx,cy)
            if mouse~=1 then return end
            if cx==w and #rows>h then filesScroll=math.floor((cy-1)/math.max(1,h-1)*(#rows-h));cv:markDirty();return end
            local r=rows[cy+filesScroll];if not r or r.empty then return end
            if r.path==selected then
                if r.dir then expanded[r.path]=not expanded[r.path]else openSelected();return end
            elseif r.dir then expanded[r.path]=true end
            selected=r.path;imageX,imageY=0,0;rebuild();status("Selected "..pathText(selected))
        end)
    end
    local function detail(p,x,y,w,h)
        local dir=fs.isDir(selected)
        label(p,x,y,w,selected:lower():match("%.bimg$")and not dir and " Image preview"or " Selected item",C.white,C.gray)
        label(p,x,y+1,w,pathText(selected),C.lightBlue)
        if dir then
            local list=childPaths(selected)
            label(p,x+1,y+2,w-1,#list.." items",C.lightGray)
            local rw=w-2
            local function fileRow(n,size)
                local a=clip(n,math.max(1,rw-#size-2));return a..string.rep(" ",math.max(1,rw-#a-#size))..size
            end
            label(p,x+1,y+3,rw,fileRow("Name","Size"),C.lightGray,C.gray)
            for i=1,math.min(#list,h-4)do
                local path=list[i];local dir=fs.isDir(path)
                local t=(dir and "[DIR] "or "      ")..name(path)
                local size=dir and "Folder"or tostring(fs.getSize(path)).." B"
                button(p,x+1,y+3+i,rw,fileRow(t,size),function()selected=path;if fs.isDir(path)then expanded[path]=true end;imageX,imageY=0,0;rebuild()end,C.black)
            end
        elseif selected:lower():match("%.bimg$")then
            local ok,raw=pcall(fileData,selected,65536)
            if ok then imagePanel(p,x+1,y+2,w-2,h-2,raw,false)else label(p,x+1,y+2,w-2,tostring(raw),C.yellow)end
        else
            label(p,x+1,y+2,w-2,tostring(fs.getSize(selected)).." bytes",C.lightGray)
            button(p,x+1,y+3,math.min(19,w-2),"Open in editor >",openSelected,C.green,C.black)
            local ok,s=pcall(fileData,selected)
            if ok and not s:find("\0",1,true)then local ls=split(s);for i=1,math.min(#ls,h-5)do label(p,x+1,y+4+i,w-2,ls[i],C.lightGray)end end
        end
    end
    local function logPanel(p,y,h)
        label(p,1,y,W," Server log",C.white,C.gray)
        button(p,W-14,y,8,paused and "Resume"or "Pause",function()
            paused=not paused;logScroll=0
            if paused then pauseHistory={};for i,v in ipairs(history)do pauseHistory[i]=v end else pauseHistory=nil end
            rebuild()
        end)
        button(p,W-6,y,7,"Clear",function()history={};pauseHistory={};logScroll=0;logCanvas:markDirty()end)
        local lines=h-1
        logCanvas=canvas(p,1,y+1,W,lines,function(_,buf)
            local data=paused and pauseHistory or history
            logScroll=clamp(logScroll,0,math.max(0,#data-lines))
            local start=math.max(1,#data-logScroll-lines+1)
            for row=1,lines do
                local l=data[start+row-1];if not l then break end
                local lv=string.format("[%-4s]",l.level)
                local fg=l.level=="ERR"and C.red or l.level=="WARN"and C.yellow or l.level=="OK"and C.lime or C.cyan
                buf:blit(1,row,l.time.." ",C.lightGray,C.black);
                buf:blit(#l.time+2,row,lv,fg,C.black);buf:blit(#l.time+9,row,clip(l.text,W-#l.time-8),C.white,C.black)
            end
        end)
        logCanvas:onScroll(function(_,dir)local data=paused and pauseHistory or history;logScroll=clamp(logScroll-dir*3,0,math.max(0,#data-lines));logCanvas:markDirty()end)
    end
    local function updateCursor()
        if box and cursorLabel then
            cursorLabel.text=("Ln %d, Col %d"):format(rawget(box,"_curLine")or 1,rawget(box,"_curCol")or 1)
            if numberCanvas then numberCanvas:markDirty()end
        end
    end
    drawStatus=function()
        local n=0;for _ in pairs(addons)do n=n+1 end
        local right=("%d page%s | %d addon%s"):format(#index,#index==1 and ""or "s",n,n==1 and ""or "s")
        if countLabel then countLabel.text=right;countLabel.x=W-#right+1;countLabel.width=#right end
        if statusLabel then statusLabel.width=math.max(1,W-#right-1);statusLabel.text=clip(notice,statusLabel.width)end
    end
    local function stop()
        capture();showDialog("Stop server",doc and doc.text~=doc.original and "Unsaved changes will be lost. Stop?"or "Stop the server and return to shell?",{},function()exiting=true end,"Stop")
    end
    local function updateServer()
        capture();showDialog("Update server",doc and doc.text~=doc.original and "Unsaved changes lost. GitHub may replace this UI."or "Download GitHub version? May replace this UI.",{},function()wantedUpdate=true;exiting=true end,"Update")
    end
    local function console()
        showDialog("Console","Run a ComputerCraft shell command",{f("cmd","Command","")},function(v)if v.cmd~=""then consoleCommand=v.cmd end end,"Run")
    end
    rebuild=function()
        capture();cleanDialog()
        if screen then screen:destroy()end
        box,numberCanvas,cursorLabel,dirtyLabel,logCanvas=nil,nil,nil,nil,nil
        screen=main:addFrame{x=1,y=1,width=W,height=H,background=C.black}
        -- Native palette gradient: a dithered transition, not custom RGB.
        local grad=canvas(screen,1,1,W,1,function(_,buf)
            for x=1,W do
                local k=clamp((x-W*.38)/(W*.45),0,1)
                if k==0 or k==1 then buf:blit(x,1," ",C.white,k==0 and C.blue or C.cyan)
                else buf:blit(x,1,string.char(127),k>.5 and C.blue or C.cyan,k>.5 and C.cyan or C.blue)end
            end
        end);grad.disabled=true
        label(screen,2,1,W-12,"INTRANET SERVER / "..hostname,C.white)
        label(screen,W-8,1,9," ONLINE ",C.black,C.green)
        label(screen,1,2,W,"",C.white,C.gray)
        local x=1;for _,v in ipairs({{"files","Files",7},{"editor","Editor",8},{"logs","Log",5}})do
            local tab=v[1];button(screen,x,2,v[3],v[2],function()switch(tab)end,view==tab and C.lightBlue or C.gray,view==tab and C.black or C.white);x=x+v[3]
        end
        local bx=W-30;button(screen,bx,2,8,"Reload",function()refreshContent()end);button(screen,bx+8,2,9,"Console",console);button(screen,bx+17,2,6,"Stop",stop);button(screen,bx+23,2,8,"Update",updateServer)
        rule(screen,1,3,W,1,false,true)
        local bodyTop=4
        local logH=view=="logs"and H-4 or H>=28 and 9 or 0
        local bodyH=H-4-logH
        if view=="files"then
            local body=screen:addFrame{x=1,y=bodyTop,width=W,height=bodyH,background=C.black}
            label(body,1,1,W,"",C.white,C.gray)
            local tx=1
            for _,a in ipairs({{"+ File",7,function()make(false)end},{"+ Dir",6,function()make(true)end},{"Copy",6,copy},{"Paste",7,paste},{"Ren",5,rename},{"Del",5,delete}})do
                button(body,tx,1,a[2],a[1],a[3]);tx=tx+a[2]
            end
            button(body,W-14,1,7,"Eject",eject);button(body,W-7,1,8,"Open >",openSelected,C.blue)
            local tw=W>=65 and math.floor(W*.31)or W
            rule(body,1,2,W,1,false,false)
            label(body,1,3,tw," Locations",C.white,C.gray)
            makeTree(body,1,4,tw,bodyH-4)
            if tw<W then
                rule(body,tw+1,3,1,bodyH-3,true,false)
                safe(function()detail(body,tw+2,3,W-tw-1,bodyH-3)end)
            end
            label(body,1,bodyH,W," Selected: "..pathText(selected)..(clipboard and " | Copied: "..name(clipboard.path)or ""),C.lightGray,C.gray)
        elseif view=="editor"then
            local body=screen:addFrame{x=1,y=bodyTop,width=W,height=bodyH,background=C.black}
            label(body,1,1,W," "..(doc and pathText(doc.path)or "No file open"),C.white,C.gray)
            if doc then
                dirtyLabel=label(body,W-10,1,11,doc.text~=doc.original and "Modified"or "Saved",doc.text~=doc.original and C.yellow or C.lightGray,C.gray)
                label(body,1,2,W,"",C.white,C.gray)
                button(body,1,2,9,"Source",function()imageMode=false;rebuild()end,not imageMode and C.lightBlue or C.gray,not imageMode and C.black or C.white)
                if doc.path:lower():match("%.bimg$")then button(body,10,2,10,"Preview",function()imageMode=true;imageX,imageY=0,0;rebuild()end,imageMode and C.lightBlue or C.gray,imageMode and C.black or C.white)end
                button(body,W-21,2,8,"Revert",revert);button(body,W-13,2,14,"Save + Reload",save,C.green,C.black)
                local top=3
                if isMTML()and not imageMode then
                    label(body,1,3,W,"",C.white,C.gray);local xx=1
                    for _,g in ipairs({"Text","Layout","Inputs","Media","All"})do
                        local group=g;local at=xx;local bw=#g+4
                        button(body,xx,3,bw,g.." v",function()openTag(group,at,bodyTop+3)end,C.black,C.lightBlue);xx=xx+bw
                    end
                    if W>=70 then label(body,xx,3,W-xx+1," LAlt+key | Ctrl+S",C.lightGray,C.gray)end
                    top=4
                end
                rule(body,1,top,W,1,false,false)
                top=top+1
                if imageMode then imagePanel(body,1,top,W,bodyH-top,doc.text,true)
                else
                    local bh=bodyH-top
                    box=body:addTextBox{x=5,y=top,width=W-4,height=bh,text=doc.text,background=C.black,foreground=C.white,scrollbar="auto",scrollbarColor=C.gray,scrollbarThumbColor=C.cyan}
                    box:onChange(function(_,s)changed(s)end)
                    positionBox();box:focus()
                    numberCanvas=canvas(body,1,top,4,bh,function(_,buf)
                        local lines=rawget(box,"_lines")or split(box.text);local off=rawget(box,"_viewY")or 0
                        for r=1,math.min(bh,#lines-off)do buf:blit(1,r,string.format("%3d ",r+off):sub(-4),C.lightGray,C.black)end
                    end);numberCanvas.disabled=true
                    -- Keep the line numbers and text visually separate without widening the gutter.
                    rule(body,4,top,1,bh,true,false)
                end
                label(body,1,bodyH,W," "..(isMTML()and "MTML"or doc.path:lower():match("%.bimg$")and "BIMG"or "Text").." | Ctrl+S save",C.lightGray,C.gray)
                cursorLabel=label(body,W-19,bodyH,20,"",C.lightGray,C.gray);updateCursor()
            else label(body,2,3,W-2,"Select a file in Files and choose Open.",C.lightGray)end
        end
        if view=="logs"then logPanel(screen,bodyTop,logH)
        elseif logH>0 then
            rule(screen,1,H-logH,W,1,false,true)
            logPanel(screen,H-logH+1,logH-1)
        end
        label(screen,1,H,W,"",C.white,C.blue);statusLabel=label(screen,1,H,W,"",C.white,C.blue);countLabel=label(screen,W-18,H,19,"",C.white,C.blue);drawStatus()
    end
    switch=function(v)capture();view=v;logScroll=0;rebuild()end
    refreshDrives();rebuild();native.setCursorBlink(false)
    -- Use the native terminal explicitly for Basalt. Any text printed by an
    -- addon goes into a hidden terminal and the log instead of overwriting UI.
    local sink=window.create(native,1,1,W,H,false)
    local originalWrite,originalBlit=sink.write,sink.blit
    sink.write=function(s)originalWrite(s);if tostring(s):find("%S")then log("ADDN",s)end end
    sink.blit=function(s,fg,bg)originalBlit(s,fg,bg);if tostring(s):find("%S")then log("ADDN",s)end end
    term.redirect(sink)
    basalt.update()
    while not exiting do
        local event={os.pullEventRaw()};local ev,k=event[1],event[2]
        local skip=false
        if ev=="terminate"then exiting=true;skip=true
        elseif ev=="disk"or ev=="disk_eject"or ev=="peripheral"or ev=="peripheral_detach"then
            diskEpoch[k]=(diskEpoch[k]or 0)+1;refreshDrives();rebuild();log("INFO","Storage devices changed");skip=true
        elseif ev=="intranet_server_log"then
            logPending=false;if logCanvas and not paused then logCanvas:markDirty()end;drawStatus();skip=true
        elseif ev=="intranet_server_refresh"then
            refreshDrives();if view=="files"then rebuild()else drawStatus()end;skip=true
        elseif ev=="term_resize"then
            W,H=native.getSize();basalt.update(table.unpack(event));rebuild();skip=true
        elseif ev=="key"then
            held[k]=true
            local ctrl=held[keys.leftCtrl]or held[keys.rightCtrl]
            local altGr=held[keys.rightAlt]
            local alt=held[keys.leftAlt] and not altGr
            if k==keys.escape and (modal or menu)then cleanDialog();if box then box:focus()end;skip=true
            -- Right Alt is AltGr on international keyboards. Windows can also
            -- report a synthetic left Ctrl while it is held. Do not execute
            -- shortcut keys or let Basalt interpret them as Ctrl+A/C/X/V.
            -- The subsequent printable char event must reach the focused input.
            elseif altGr then skip=true
            elseif not modal and k==keys.f5 then refreshContent();skip=true
            elseif not modal and ctrl and k==keys.s and view=="editor"then save();skip=true
            elseif not modal and alt and view=="editor"and box and isMTML()then
                for _,tag in ipairs(tags)do if k==keys[tag.key]then insertTag(tag);skip=true;break end end
            elseif not modal and not menu and box and main:getFocused()==box and k==keys.tab then replaceSelection("  ");skip=true
            elseif not modal and not menu and box and main:getFocused()==box and ctrl and (held[keys.leftShift]or held[keys.rightShift])and k==keys.v then
                replaceSelection(box:getClipboard()or "");skip=true
            end
        elseif ev=="key_up"then held[k]=nil
        elseif ev=="char"and not held[keys.rightAlt] and (held[keys.leftAlt]or held[keys.leftCtrl]or held[keys.rightCtrl])then skip=true
        elseif ev=="paste"and box and not modal and not menu and main:getFocused()==box then
            replaceSelection((tostring(k):gsub("\r\n","\n"):gsub("\r","\n")));skip=true
        elseif ev=="mouse_click"and (modal or menu)then
            local m=modal or menu;local x,y=event[3],event[4]
            if x<m.x or y<m.y or x>=m.x+m.width or y>=m.y+m.height then if menu then closeMenu()end;skip=true end
        end
        if not skip then basalt.update(table.unpack(event))end
        if box then updateCursor()end
        if consoleCommand then
            local cmd=consoleCommand;consoleCommand=nil;log("INFO","Console:",cmd)
            term.redirect(native);native.setBackgroundColor(C.black);native.setTextColor(C.white);native.clear();native.setCursorPos(1,1)
            local ok,err=pcall(shell.run,cmd);if not ok then _G.printError(err)end
            _G.print("Press Enter to return to server UI.");read();term.redirect(sink);rebuild()
        end
        if not exiting then basalt.update()end
    end
    return wantedUpdate
end

-- The server continues to handle Rednet requests while Basalt is editing.
-- On UI exit, the original backend is stopped, as with its old Terminate UI.
local updateAfterExit=false
local ok,why=pcall(function()
    parallel.waitForAny(receive_message,function()updateAfterExit=runUI()end)
end)
term.redirect(native)
native.setCursorBlink(false)
native.setBackgroundColor(C.black);native.setTextColor(C.white);native.clear();native.setCursorPos(1,1)
if rednet.unhost then pcall(rednet.unhost,"intranet",hostname);pcall(rednet.unhost,"intranet_admin",hostname)end
if not ok then error(why,0)end
if updateAfterExit then update_sw()else _G.print("Intranet server stopped.")end
