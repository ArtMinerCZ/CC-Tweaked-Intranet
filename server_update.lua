fs.delete("startup.lua")
shell.run("wget run https://basalt.madefor.cc/2.5/install.lua")
shell.run("wget https://raw.githubusercontent.com/ArtMinerCZ/CC-Tweaked-Intranet/refs/heads/main/server.lua startup.lua")
shell.run("startup.lua")
