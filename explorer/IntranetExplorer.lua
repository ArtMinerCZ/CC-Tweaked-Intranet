-- Intranet Explorer: Basalt 2.5 chrome, with one native MTML Program.
local basalt = require("basalt")
assert(type(basalt.createFrame)=="function" and type(basalt.schedule)=="function", "Intranet Explorer requires Basalt 2.5")
local C = colors
local themes = {
    ocean={name="Ocean",first=C.blue,last=C.cyan,accent=C.lightBlue,ink=C.white,lastInk=C.black,thumb=C.cyan},
    classic={name="Classic",first=C.gray,last=C.gray,accent=C.lightGray,ink=C.white,lastInk=C.white,thumb=C.lightGray},
    forest={name="Forest",first=C.green,last=C.lime,accent=C.lime,ink=C.black,lastInk=C.black,thumb=C.green},
    amber={name="Amber",first=C.brown,last=C.orange,accent=C.yellow,ink=C.white,lastInk=C.black,thumb=C.orange},
    amethyst={name="Amethyst",first=C.purple,last=C.magenta,accent=C.pink,ink=C.black,lastInk=C.black,thumb=C.magenta},
}
local themeOrder={"ocean","classic","forest","amber","amethyst"}
local defaults={home="start",searchEngine="goggles.com",newTabHome=false,bookmarksBar=true,statusBar=true,theme="ocean"}
local function trim(s) return tostring(s or ""):match("^%s*(.-)%s*$") end
local function readData(path)
    local f=fs.open(path,"r")
    if not f then return {} end
    local ok,value=pcall(textutils.unserialize,f.readAll());f.close()
    return ok and type(value)=="table" and value or {}
end
local function writeData(path,value)
    local f=fs.open(path,"w")
    if f then f.write(textutils.serialize(value));f.close();return true end
    return false
end
local function addresses(value)
    local out={}
    for _,a in ipairs(value) do if type(a)=="string" and a~="" then out[#out+1]=a end end
    return out
end
local prefs={}
local function applyDefaults(saved)
    for k,v in pairs(defaults) do
        prefs[k]=type(saved[k])==type(v) and saved[k] or v
        if type(v)=="string" and prefs[k]=="" then prefs[k]=v end
    end
    if not themes[prefs.theme] then prefs.theme="ocean" end
end
if not fs.exists("explorer") then fs.makeDir("explorer") end
applyDefaults(readData("explorer/settings.lua"))
local favorites=addresses(readData("explorer/favorites.lua"))
local history=addresses(readData("explorer/history.lua"))
local function theme() return themes[prefs.theme] end
local function cmd(...) os.queueEvent("ie_command",...) end
local function savePrefs()
    writeData("explorer/settings.lua",prefs);cmd("preferences",prefs,favorites)
end
local function clamp(n,a,b) return math.max(a,math.min(b,n)) end
local function clip(s,w)
    s=tostring(s or "");if #s<=w then return s end
    if w<4 then return s:sub(1,w) end
    return s:sub(1,w-3).."..."
end
local function favoriteIndex(a)
    for i,v in ipairs(favorites) do if v==a then return i end end
end
local main=basalt.createFrame()
assert(type(main.addCanvas)=="function" and type(main.addProgram)=="function", "Install Basalt 2.5 with Canvas and Program support")
main.background=C.black
local W,H=term.getSize()
local state={tabs={{address="start",title="New tab"}},active=1,address="start",maxScroll=0,scroll=0,maxHScroll=0}
local chrome, input, statusFrame, statusDot, statusText, statusPercent, scrollBar, modal
local menuName,menuOffset,settingsInputs
local signature
local pageTop=4
local scrollFrame=main:addFrame({x=1,y=4,width=W,height=math.max(1,H-4),background=C.black,scrollable=false})
local program=scrollFrame:addProgram({x=1,y=1,width=math.max(1,W-1),height=math.max(1,H-4),background=C.black})
local rebuild,openMenu,openSettings,updateStatus
local function label(parent,x,y,w,text,fg,bg)
    return parent:addLabel({x=x,y=y,width=math.max(1,w),height=1,text=clip(text,w),foreground=fg or C.white,background=bg or false})
end
local function button(parent,x,y,w,text,fn,fg,bg,disabled)
    w=math.max(1,w)
    local b=parent:addButton({x=x,y=y,width=w,height=1,text=clip(text,w),foreground=fg or C.white,background=bg or C.gray,disabled=disabled==true,z=2})
    if not disabled then
        -- Vanilla CC terminals have no reliable mouse_move/mouseLeave event.
        -- Keep the normal colors on hover; Basalt's native pressed state
        -- still provides feedback until mouse_up.
        if b.setStateStyle then
            b:setStateStyle("hover",{background=bg or C.gray,foreground=fg or C.white})
        end
        b:onClick(function(_,mouse) if mouse==1 or mouse==nil then fn() end end)
    end
    return b
end
local function closeModal()
    if modal then modal:destroy();modal=nil end
    settingsInputs=nil;menuName=nil;menuOffset=0
end
local function navigate(a,search)
    a=trim(a);if a=="" then return end
    closeModal();cmd("navigate",a,search==true)
end
local function submitAddress()
    if input and trim(input.text)~="" then navigate(input.text,true);input.text="" end
end
local function toggleFavorite()
    local a=state.address
    if a=="start" or not a then return end
    local i=favoriteIndex(a)
    if i then table.remove(favorites,i) else favorites[#favorites+1]=a end
    writeData("explorer/favorites.lua",favorites)
    cmd("preferences",prefs,favorites);signature=nil;rebuild()
end
local function viewport()
    pageTop=prefs.bookmarksBar and 4 or 3
    local ph=math.max(1,H-pageTop+1-(prefs.statusBar and 1 or 0))
    scrollFrame.x=1;scrollFrame.y=pageTop;scrollFrame.width=W;scrollFrame.height=ph
    program.width=math.max(1,W-1);program.height=ph
end
local function drawGradient(_,buf)
    local t=theme()
    local thresholds={.0625,.5625,.1875,.6875,.3125,.8125,.4375,.9375}
    for x=1,W do
        local f=clamp((x-W*.35)/(W*.54),0,1)
        local k=thresholds[(x-1)%8+1]
        local shade=f<.5 and f*2>k or f>=.5 and (f-.5)*2<=k
        local ch=shade and string.char(127) or " "
        local bg=shade and t.first or (f<.5 and t.first or t.last)
        buf:blit(x,1,ch,t.last,bg)
    end
end
local function statusLine()
    if not statusText then return end
    local prefix=state.loading and "Loading" or state.connected and "Connected" or state.address=="start" and "Ready" or "Offline"
        local pct=state.maxScroll>0 and math.floor(100*state.scroll/state.maxScroll+.5) or 100
    local right=tostring(pct).."%"
    local info=state.notice or (state.loading and "Loading "..state.address or state.maxHScroll>0 and "Left/right: horizontal scroll" or "Page loaded")
    statusDot.foreground=state.loading and C.yellow or state.connected and C.lime or C.lightGray
    statusText.text=clip(prefix..(" "):rep(math.max(1,12-#prefix))..info,math.max(1,W-#right-3))
    statusPercent.text=right
    statusPercent.x=W-#right+1
    statusPercent.width=#right
end
local function drawScrollbar(_,buf)
    local h=scrollFrame.height;local t=theme()
    buf:fill(1,1,1,h," ",C.white,C.gray)
    buf:blit(1,1,string.char(30),C.lightGray,C.gray)
    if h>1 then buf:blit(1,h,string.char(31),C.lightGray,C.gray) end
    local track=h-2
    if track>0 and state.maxScroll>0 then
        local thumb=clamp(math.floor(track*h/(h+state.maxScroll)+.5),1,track)
        local top=2+math.floor((track-thumb)*state.scroll/state.maxScroll+.5)
        buf:fill(1,top,1,thumb," ",C.white,t.thumb)
    end
end
local function scrollAt(y)
    local h=scrollFrame.height
    if y<=1 then cmd("scroll",-1)
    elseif y>=h then cmd("scroll",1)
    else cmd("scrollTo",math.floor(clamp((y-2)/math.max(1,h-3),0,1)*state.maxScroll+.5)) end
end
updateStatus=function()
    statusLine()
    if scrollBar then scrollBar.visible=state.maxScroll>0;scrollBar:markDirty() end
end
local function key(s,k)
    if k==keys.escape then closeModal();return end
    local ctrl=main:isKeyDown(keys.leftCtrl) or main:isKeyDown(keys.rightCtrl)
    if ctrl and k==keys.l then if input then input:focus();input.text="" end
    elseif ctrl and k==keys.t then closeModal();cmd("new")
    elseif ctrl and k==keys.w then closeModal();cmd("close",state.active)
    elseif k==keys.f5 then closeModal();cmd("reload") end
end
rebuild=function()
    local oldText=input and input.text or ""
    local wasFocused=input and main:getFocused()==input
    local lastAddress=input and input.placeholder
    if chrome then chrome:destroy() end
    if statusFrame then statusFrame:destroy();statusFrame=nil;statusDot=nil;statusText=nil;statusPercent=nil end
    if scrollBar then scrollBar:destroy();scrollBar=nil end
    viewport()
    local t=theme()
    chrome=main:addFrame({x=1,y=1,width=W,height=pageTop-1,background=C.gray,z=10})
    chrome:addCanvas({x=1,y=1,width=W,height=1,draw=drawGradient,background=t.first,disabled=true})
    label(chrome,2,1,3,">IE",t.ink,t.first).z=1
    local x=7
    local tabWidth=math.max(4,math.min(18,math.floor((W-17-#state.tabs)/math.max(1,#state.tabs))))
    for i,tab in ipairs(state.tabs) do
        local index=i
        local selected=i==state.active
        local bw=math.min(tabWidth,math.max(4,W-x-10))
        local fg,bg=selected and C.black or C.white,selected and t.accent or C.gray
        button(chrome,x,1,bw-2,tab.loading and "*" ..tab.title or tab.title,function() closeModal();cmd("tab",index) end,fg,bg)
        button(chrome,x+bw-2,1,2,"x",function() closeModal();cmd("close",index) end,fg,bg)
        x=x+bw+1
    end
    button(chrome,math.min(x,W-9),1,3,"+",function() closeModal();cmd("new") end,t.ink,t.first)
    button(chrome,W-6,1,7,"Menu "..string.char(31),function() openMenu("main") end,t.lastInk,t.last)
    button(chrome,2,2,3,"<",function() cmd("back") end,state.back and C.white or C.lightGray,state.back and C.black or C.gray,not state.back)
    button(chrome,5,2,3,">",function() cmd("forward") end,state.forward and C.white or C.lightGray,state.forward and C.black or C.gray,not state.forward)
    button(chrome,9,2,7,"Reload",function() cmd("reload") end)
    button(chrome,17,2,6,"Home",function() navigate(prefs.home,false) end)
    local address=state.address=="start" and "Enter an address or search" or state.address
    input=chrome:addInput({x=24,y=2,width=math.max(1,W-33),height=1,background=C.black,foreground=C.white,placeholder=address,placeholderColor=t.accent,z=2})
    input:onEnter(submitAddress);input:onKey(key)
    input:onFocus(function(s) if s.text=="" and state.address~="start" then s.text=state.address end end)
    if wasFocused and lastAddress==address then input:focus();input.text=oldText end
    button(chrome,W-8,2,4,"Go",submitAddress,C.black,t.accent)
    button(chrome,W-3,2,3,"*",toggleFavorite,favoriteIndex(state.address) and C.yellow or C.white,C.black)
    if prefs.bookmarksBar then
        button(chrome,1,3,13,"Bookmarks "..string.char(31),function() openMenu("bookmarks") end,t.accent)
        label(chrome,14,3,1,"|",C.lightGray)
        local bx=16
        for _,address in ipairs(favorites) do
            local a=address
            local name=a:match("^([^/]+)") or a
            local text=string.char(7).." "..clip(name,13);local bw=#text+2
            if bx+bw>W then break end
            local selected=state.address==a
            button(chrome,bx,3,bw,text,function() navigate(a,false) end,selected and C.black or C.white,selected and t.accent or C.gray)
            bx=bx+bw+1
        end
    end
    if prefs.statusBar then
        statusFrame=main:addFrame({x=1,y=H,width=W,height=1,background=C.gray,z=10})
        statusDot=label(statusFrame,2,1,1,string.char(7),C.lightGray,C.gray)
        statusText=label(statusFrame,4,1,math.max(1,W-7),"",C.white,C.gray)
        statusPercent=label(statusFrame,W-3,1,4,"100%",t.accent,C.gray)
    end
    scrollBar=main:addCanvas({x=W,y=pageTop,width=1,height=scrollFrame.height,background=C.gray,draw=drawScrollbar,z=12,visible=state.maxScroll>0})
    scrollBar:onClick(function(_,_,_,y) scrollAt(y) end)
    scrollBar:onDrag(function(_,_,_,y) scrollAt(y) end)
    scrollBar:onScroll(function(_,direction) cmd("scroll",direction) end)
    updateStatus()
end
local function overlay()
    if modal then modal:destroy() end
    -- A transparent Basalt overlay consumes clicks outside the popup.
    modal=main:addFrame({x=1,y=1,width=W,height=H,background=false,z=100})
    modal:onClick(function() closeModal() end)
    return modal
end
openMenu=function(name,offset)
    if menuName==name and offset==nil then closeModal();return end
    menuName=name;menuOffset=offset or 0;settingsInputs=nil
    local parent=overlay();local t=theme()
    local items={}
    if name=="main" then items={
        {"New tab",function()closeModal();cmd("new")end},
        {"History",function()openMenu("history",0)end},
        {"Bookmarks",function()openMenu("bookmarks",0)end},
        {"Settings",function()openSettings()end},
        {"Reload page",function()closeModal();cmd("reload")end},
        {"Close tab",function()closeModal();cmd("close",state.active)end},
        {"Exit",function()basalt.stop()end},
    } else
        local list=name=="history" and history or favorites
        for _,a in ipairs(list) do local address=a;items[#items+1]={a,function()navigate(address,false)end} end
    end
    local mw=math.min(W,name=="main" and 24 or 46)
    local my=name=="main" and 2 or pageTop
    local visible=math.max(1,math.min(#items,H-my-2))
    local offsetMax=math.max(0,#items-visible)
    menuOffset=clamp(menuOffset,0,offsetMax)
    local frame=parent:addFrame({x=name=="main" and W-mw+1 or 1,y=my,width=mw,height=visible+2,background=C.gray,z=1})
    label(frame,1,1,mw,name=="main" and " Browser menu" or name=="history" and " Browsing history" or " Bookmarks",C.black,t.accent)
    button(frame,mw-1,1,2,"x",closeModal,C.black,t.accent)
    if #items==0 then label(frame,2,2,mw-2,"No entries",C.lightGray) end
    for j=1,visible do
        local item=items[menuOffset+j]
        if item then button(frame,1,j+1,mw,item[1],item[2]) end
    end
    if offsetMax>0 then
        button(frame,1,visible+2,4,"<",function()openMenu(name,menuOffset-1)end)
        label(frame,6,visible+2,mw-11,(menuOffset+1).."-"..math.min(#items,menuOffset+visible).."/"..#items,C.lightGray)
        button(frame,mw-3,visible+2,4,">",function()openMenu(name,menuOffset+1)end)
    end
    frame:onScroll(function(_,d)openMenu(name,menuOffset+d)end)
end
local function commitFields()
    if settingsInputs then
        local a=trim(settingsInputs.home.text);local b=trim(settingsInputs.engine.text)
        prefs.home=a~="" and a or defaults.home; prefs.searchEngine=b~="" and b or defaults.searchEngine
        savePrefs()
    end
end
openSettings=function()
    menuName="settings";local parent=overlay();local t=theme()
    local wide=W>=70 and H>=29
    local w=math.min(W,64);local h=wide and 27 or math.min(H,17)
    local frame=parent:addFrame({x=math.floor((W-w)/2)+1,y=math.max(1,math.floor((H-h)/2)+1),width=w,height=h,background=C.gray,z=1})
    label(frame,1,1,w," Browser settings",t.ink,t.first)
    local function done() commitFields();closeModal();signature=nil;rebuild() end
    button(frame,w-2,1,3,"x",done,t.ink,t.first)
    local rows=wide and {home=3,preset=6,engine=8,newtab=11,bookmarks=13,status=15,theme=17,swatch=20,foot=22,done=24}
        or {home=2,preset=4,engine=5,newtab=7,bookmarks=8,status=9,theme=10,swatch=11,foot=14,done=15}
    local function field(y,title,value)
        label(frame,3,y,w-4,title,t.accent)
        local f=frame:addInput({x=3,y=y+1,width=w-11,height=1,text=value,background=C.black,foreground=C.white,z=2})
        f:onEnter(function()commitFields()end)
        button(frame,w-7,y+1,6,"Save",commitFields,C.black,t.accent)
        return f
    end
    settingsInputs={home=field(rows.home,"Home page",prefs.home),engine=field(rows.engine,"Search engine",prefs.searchEngine)}
    button(frame,3,rows.preset,math.min(23,math.floor(w/2)-3),"Use current page",function()
        settingsInputs.home.text=state.address;commitFields()
    end,C.white,C.black)
    button(frame,math.floor(w/2)+1,rows.preset,math.min(20,math.floor(w/2)-2),"Use start page",function()
        settingsInputs.home.text="start";commitFields()
    end,C.white,C.black)
    local function change(k,v)
        commitFields();prefs[k]=v;savePrefs();signature=nil;rebuild();openSettings()
    end
    label(frame,3,rows.newtab,w-25,"New tabs open",C.white)
    button(frame,w-23,rows.newtab,22,prefs.newTabHome and "Home page >" or "Start page >",function()change("newTabHome",not prefs.newTabHome)end,C.white,C.black)
    local function toggle(y,title,k)
        label(frame,3,y,w-13,title,C.white)
        button(frame,w-9,y,8,prefs[k] and "ON" or "OFF",function()change(k,not prefs[k])end,C.white,prefs[k] and C.green or C.black)
    end
    toggle(rows.bookmarks,"Bookmarks bar","bookmarksBar")
    toggle(rows.status,"Status bar","statusBar")
    label(frame,3,rows.theme,w-4,"Theme   "..t.name,t.accent)
    local bx,by=3,rows.swatch
    for _,k in ipairs(themeOrder) do
        local choice=k;local style=themes[k]
        local text=(prefs.theme==k and "* " or "")..style.name;local bw=math.max(9,#text+1)
        if bx+bw>w-1 then bx=3;by=by+1 end
        button(frame,bx,by,bw,text,function()change("theme",choice)end,C.black,style.accent)
        bx=bx+bw+1
    end
    if wide then label(frame,3,rows.foot,w-4,"Changes are saved automatically.",C.lightGray) end
    button(frame,3,rows.done,math.min(20,w-16),"Restore defaults",function()
        applyDefaults({});savePrefs();signature=nil;rebuild();openSettings()
    end,C.white,C.black)
    button(frame,w-12,rows.done,11,"Done",done,C.black,t.accent)
end
rebuild()
program:execute("explorer/render.lua")
cmd("history",history);cmd("init",prefs,favorites)
basalt.schedule(function()
    while true do
        local ev,a=os.pullEvent()
        if ev=="ie_state" then
            state=a
            local parts={state.address,tostring(state.active),tostring(state.back),tostring(state.forward)}
            for _,tab in ipairs(state.tabs) do parts[#parts+1]=tab.title..tostring(tab.loading) end
            local stamp=table.concat(parts,"|")
            if stamp~=signature then signature=stamp;rebuild() else updateStatus() end
        elseif ev=="ie_history" then history=addresses(a);writeData("explorer/history.lua",history)
        elseif ev=="term_resize" then
            W,H=term.getSize()
            local m=menuName;closeModal();signature=nil;rebuild()
            if m=="settings" then openSettings() end
        elseif ev=="key" then
            -- Keyboard shortcuts also work when the page Program has focus.
            if main:getFocused()~=input then key(nil,a) end
        end
    end
end)
basalt.run()
