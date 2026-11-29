-- The functions cleanText and the CHAT block of the bridge (path in arg[1]) with stubbed engine and sending
-- (tests/test_chat.py). The whole file is also compiled, which checks Lua's limit of 200 locals.
local file = assert(io.open(arg[1], "rb"))
local source = file:read("*a")
file:close()
assert(loadstring(source, "bridge"))

local function cut(from, to)
  local a = assert(source:find(from, 1, true), from)
  local _, b = assert(source:find(to, a, true))
  return source:sub(a, b)
end

local preamble = [[
local MAX_TEXT, OUT_SOFT = 256, 1000
local connected, outbuf = true, ""
local errors, commands, lines = {}, {}, {}
local function sendError(code) errors[#errors + 1] = code end
local function jsonStr(s) return s end
local function jsonNum(n) return n end
local function jsonBool(b) return tostring(b) end
local function field(key, value) return key .. "=" .. value end
local function message(kind, fields) return kind .. "|" .. table.concat(fields, "|") end
local function queueLine(line) lines[#lines + 1] = line end
local Spring = { SendCommands = function(c) commands[#commands + 1] = c end,
                 GetGameFrame = function() return 7 end }
]]
local chunk = preamble .. cut("local function cleanText(", "\nend\n") .. cut("-- BEGIN CHAT", "-- END CHAT") .. [[

return Chat, errors, commands, lines, function(c, o) connected, outbuf = c, o end
]]
local Chat, errors, commands, lines, link = assert(loadstring(chunk, "chat"))()

local checks = 0
local function check(ok, text)
  checks = checks + 1
  if not ok then error("CHAT FAIL: " .. text, 0) end
end

local function said(channel, text)
  local before = #commands
  Chat.handle({ channel = channel, text = text })
  check(#commands <= before + 1, "at most one command")
  return commands[before + 1]
end

check(said("all", "hello there") == "say hello there", "all")
check(said("allies", "hello") == "say a:hello", "allies")
check(said("all", "/cheat") == "say cheat", "leading slash")
check(said("all", "  / //  /give 1") == "say give 1", "slashes and spaces")
check(said("all", "\n/quit") == "say quit", "newline before a slash")
check(said("all", "hi\n/cheat\r\0x") == "say hi /cheat  x", "one line")
check(said("allies", "\t\127/x\194\133y\226\128\168z\226\128\174!") == "say a:x y z !", "control characters")
check(said("all", "a:x") == "say a :x", "no redirect to the allies")
check(said("all", "S:x") == "say S :x", "no redirect to the spectators")
check(said("all", "/a:x") == "say a :x", "redirect behind a slash")
check(said("all", "\255abc/x") == "say x", "colour code before a slash")
check(said("all", "[b]x[/b] \195\164") == "say [b]x[/b] \195\164", "text unchanged")
local long = said("all", string.rep("\195\164", 300))
check(#long == 4 + 126, "cut to 127 bytes: " .. #long)
check(said("all", string.rep("\195\164", 100)) == "say " .. string.rep("\195\164", 63), "cut between characters")
check(#said("all", string.rep("x", 200)) == 4 + 127, "127 bytes kept")
check(#errors == 0, "no error so far")
for _, case in ipairs({ { "team", "x" }, { nil, "x" }, { "all", 5 }, { "all", nil }, { "all", "" },
                        { "all", " /// " }, { "allies", "\n" } }) do
  local before = #errors
  check(said(case[1], case[2]) == nil and errors[before + 1] == "bad_param", "rejected " .. tostring(case[2]))
end

local function report(msg)
  local before = #lines
  Chat.report(msg)
  return lines[before + 1]
end

check(report({ msgtype = "player_to_allies", playername = "bob", argument = "go\nnow", text = "<bob> Allies: go",
               player = { spec = false } }) == "chat|frame=7|kind=allies|text=go now|name=bob|spectator=false", "allies line")
check(report({ msgtype = "spec_to_everyone", playername = "eve", argument = "hi", text = "x",
               player = { spec = true } }) == "chat|frame=7|kind=all|text=hi|name=eve|spectator=true", "spectator")
check(report({ msgtype = "player_to_player_sent", playername = "bob", argument = "psst", text = "You whispered bob: psst" })
      == "chat|frame=7|kind=private|text=You whispered bob: psst", "sent whisper")
check(report({ msgtype = "autohost", argument = "vote", text = "> vote" }) == "chat|frame=7|kind=host|text=vote", "host")
check(report({ msgtype = "other", text = "bob paused the game" }) == "chat|frame=7|kind=game|text=bob paused the game", "info")
check(report({ msgtype = "other", text = "Loading" }) == "chat|frame=7|kind=console|text=Loading", "console")
for _, text in ipairs({ "Error: OpenGL: source x", "bob added point", "ZKG Bridge: sent", "", "  " }) do
  check(report({ msgtype = "other", text = text }) == nil, "hidden: " .. text)
end
check(report({ msgtype = "point", text = "x" }) == nil and report({ msgtype = "other" }) == nil, "points, no text")
link(false, "")
check(report({ msgtype = "other", text = "x" }) == nil, "not connected")
link(true, string.rep("x", 1001))
check(report({ msgtype = "other", text = "x" }) == nil, "send buffer full")
print("CHAT OK: " .. checks .. " checks")
