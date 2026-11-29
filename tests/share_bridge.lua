-- The CHAT and SHARE blocks of the bridge (path in arg[1]) with a stubbed engine (tests/test_share.py).
-- The whole file is also compiled, which checks Lua's limit of 200 locals.
local file = assert(io.open(arg[1], "rb"))
local source = file:read("*a")
file:close()
assert(loadstring(source, "bridge"))

local function cut(from, to)
  local a = assert(source:find(from, 1, true), from)
  local _, b = assert(source:find(to, a, true))
  return source:sub(a, b)
end

-- The world: me (player 0) leads team 0 with player 1 in the squad; ally player 2 (team 2), ally AI (team 3),
-- enemy player 3 (team 1), dead ally team 4; team 9 is Gaia; player 7 watches.
local W
local function world()
  W = {
    me = 0, team = 0, phase = "running", own = 0, mode = nil, selection = { 55 }, mirrored = { 101, 102, 103 },
    units = { [101] = true, [102] = true, [103] = true }, refuse = false,
    resources = { metal = 212.5, energy = 0.5 }, rules = {}, teamRules = {},
    players = {
      [0] = { "me", true, false, 0, 0, 0.04, 0.2 }, [1] = { "squad", true, false, 0, 0, 0.1, 0.1 },
      [2] = { "friend", true, false, 2, 0, 0.12, 0.55 }, [3] = { "foe", true, false, 1, 1, 3, 0.9 },
      [7] = { "watcher", true, true, 0, 0, 0, 0 },
    },
    teams = { [0] = { 0, false, false, 0 }, [1] = { 3, false, false, 1 }, [2] = { 2, false, false, 0 },
              [3] = { -1, false, true, 0 }, [4] = { -1, true, false, 0 }, [9] = { -1, false, false, 2 } },
    errors = {}, log = {}, lines = {},
  }
end
world()

local preamble = [[
local MAX_TEXT, OUT_SOFT = 256, 1000
local connected, outbuf = true, ""
local mirrored
local W = ...
local function sendError(code) W.errors[#W.errors + 1] = code end
local function jsonStr(s) return '"' .. s .. '"' end
local function jsonNum(n) return tostring(n) end
local function jsonBool(b) return tostring(b) end
local function jsonList(l) return "[" .. table.concat(l, ",") .. "]" end
local function jsonObj(l) return "{" .. table.concat(l, ",") .. "}" end
local function field(key, value) return key .. "=" .. value end
local function message(kind, fields) return kind .. "|" .. table.concat(fields, "|") end
local function queueLine(line) W.lines[#W.lines + 1] = line end
local function phase() return W.phase end
local function ownTeam() return W.own end
local function isInteger(v) return type(v) == "number" and v == math.floor(v) and math.abs(v) < 2^31 end
local function parseUnits(v, least)
  if type(v) ~= "table" or #v < least or #v > 256 then return nil end
  local seen = {}
  for _, id in ipairs(v) do
    if not isInteger(id) or seen[id] then return nil end
    seen[id] = true
  end
  return v
end
local function ownUnits(ids)
  local list = {}
  for _, id in ipairs(ids) do if W.units[id] then list[#list + 1] = id end end
  return list
end
local saved
local function applySelection(ids) saved = W.selection; if not W.refuse then W.selection = ids end end
local function isSelected(ids)
  if #ids ~= #W.selection then return false end
  for i, id in ipairs(ids) do if W.selection[i] ~= id then return false end end
  return true
end
local function restoreSelection() W.selection = saved end
local Spring = {
  SendCommands = function(c) W.log[#W.log + 1] = "cmd " .. c end,
  GetGameFrame = function() return 7 end,
  SendLuaRulesMsg = function(m) W.log[#W.log + 1] = "rules " .. m end,
  ShareResources = function(team, kind, amount)
    W.log[#W.log + 1] = "share " .. team .. " " .. kind .. " " .. (amount and tostring(amount)
      or table.concat(W.selection, ","))
  end,
  GetModOptions = function() return { sharemode = W.mode } end,
  GetMyPlayerID = function() return W.me end,
  GetMyTeamID = function() return W.team end,
  GetMyAllyTeamID = function() return 0 end,
  GetGaiaTeamID = function() return 9 end,
  GetPlayerList = function() local l = {} for id in pairs(W.players) do l[#l + 1] = id end return l end,
  GetPlayerInfo = function(id) local p = W.players[id] if p then return unpack(p) end end,
  GetTeamList = function() return { 0, 1, 2, 3, 4, 9 } end,
  GetTeamInfo = function(id) local t = W.teams[id] return id, t[1], t[2], t[3], "", t[4] end,
  GetTeamRulesParam = function(id, key) return W.teamRules[id .. key] end,
  GetPlayerRulesParam = function(id, key) return W.rules[id .. key] end,
  GetAIInfo = function() return 1, "CAI" end,
  GetTeamResources = function(_, kind) return W.resources[kind] end,
}
]]
local chunk = preamble .. cut("local function cleanText(", "\nend\n") .. cut("-- BEGIN CHAT", "-- END CHAT") .. "\n"
  .. cut("-- BEGIN SHARE", "-- END SHARE") .. [[

return Share, function(c, o) connected, outbuf = c, o end, function() mirrored = W.mirrored end,
  function() return mirrored end
]]
local load = assert(loadstring(chunk, "share"))

local checks = 0
local function check(ok, text)
  checks = checks + 1
  if not ok then error("SHARE FAIL: " .. text, 0) end
end

local Share, link, mirror, mirrorNow
local function fresh()
  world()
  Share, link, mirror, mirrorNow = load(W)
  mirror()
end
local function row(team, player)
  for _, r in ipairs(Share.rows()) do
    if r.team == team and r.player == player then return r end
  end
end
local function actions(team, player) return table.concat(row(team, player).actions, " ") end
local function send(action, team, player, extra)
  local msg = { action = action, team = team, player = player }
  for k, v in pairs(extra or {}) do msg[k] = v end
  W.errors, W.log = {}, {}
  Share.handle(msg)
  return W.errors[1], W.log
end
local function rejected(code, action, team, player, extra)
  local before = #W.selection
  local err, log = send(action, team, player, extra)
  check(err == code and #log == 0 and #W.selection == before,
    code .. " for " .. tostring(action) .. " " .. tostring(team) .. " " .. tostring(player) .. ": " .. tostring(err))
end

fresh()
local order = {}
for i, r in ipairs(Share.rows()) do order[i] = r.team .. ":" .. r.player end
check(table.concat(order, " ") == "0:0 0:1 1:3 2:2 3:-1 4:-1", "rows: " .. table.concat(order, " "))
check(actions(0, 0) == "" and actions(0, 1) == "kick", "squad leader: kick")
check(actions(2, 2) == "invite units metal energy", "ally: " .. actions(2, 2))
check(actions(3, -1) == "units metal energy", "ally AI")
check(actions(1, 3) == "" and actions(4, -1) == "", "enemy and dead team")
check(row(4, -1).state == "dead" and row(1, 3).state == "lagging" and row(3, -1).name == "CAI", "states, AI name")
W.teams[0][1] = 1
check(actions(0, 0) == "leave" and actions(0, 1) == "", "squad member: leave")
W.mode = "all"
check(actions(0, 0) == "", "mode all: no leave")
W.mode = "none"
check(actions(2, 2) == "units metal energy", "mode none: no invite")
-- Only the mode "invite" allows to take a squad apart again (game_share_mode.lua, gui_chili_share.lua).
for _, mode in ipairs({ "all", "none", "other" }) do
  fresh()
  W.mode = mode
  check(actions(0, 1) == "", "mode " .. mode .. ": no kick, got " .. actions(0, 1))
  rejected("bad_param", "kick", 0, 1)
end
for _, mode in ipairs({ "invite", "" }) do
  fresh()
  W.mode = mode
  check(actions(0, 1) == "kick", "mode '" .. mode .. "': kick")
end
-- Player 2 joined my squad: game_share_mode.lua moves him to my team and marks his emptied team.
local function keys()
  local list = {}
  for i, r in ipairs(Share.rows()) do list[i] = r.team .. ":" .. r.player end
  return table.concat(list, " ")
end
fresh()
W.players[2][4] = 0
W.teamRules["2isCommsharing"] = 0  -- team 0 is a valid target
check(keys() == "0:0 0:1 0:2 1:3 3:-1 4:-1", "one row per squad member: " .. keys())
W.teamRules["2isCommsharing"] = nil
check(keys() == "0:0 0:1 0:2 1:3 2:-1 3:-1 4:-1", "a team left empty without a squad stays: " .. keys())
fresh()
W.rules["0commshare_invitecount"], W.rules["0commshare_invite_1_id"] = 1, 2
W.rules["0commshare_invite_1_timeleft"] = 30
check(actions(2, 2) == "accept units metal energy" and row(2, 2).invite == 30, "invitation")
W.rules["0commshare_invite_1_timeleft"] = 1
check(actions(2, 2) == "invite units metal energy", "invitation expired")
W.players[2][2] = false
check(row(2, 2).state == "waiting", "waiting")
W.players[2][2], W.rules["2lagmonitor_lagging"] = true, 1
check(row(2, 2).state == "afk", "afk")
for _, case in ipairs({ { "pregame", 0 }, { "over", 0 }, { "running", nil } }) do
  W.phase, W.own = case[1], case[2]
  check(actions(2, 2) == "" and actions(0, 1) == "", "no actions: " .. case[1])
  rejected("not_running", "metal", 2, 2, { amount = 5 })
end

fresh()
for _, a in ipairs({ "give", 5, "sharemode kick", "units metal" }) do rejected("bad_param", a, 2, 2) end
rejected("bad_param", nil, 2, 2)
rejected("bad_param", "metal", "2", 2, { amount = 5 })
rejected("bad_param", "metal", 2.5, 2, { amount = 5 })
rejected("bad_param", "metal", 2, "2 //cheat", { amount = 5 })
rejected("bad_param", "leave", 0, nil)
rejected("bad_param", "metal", 1, 3, { amount = 5 })
rejected("bad_param", "metal", 4, -1, { amount = 5 })
rejected("bad_param", "metal", 2, 3, { amount = 5 })
rejected("bad_param", "metal", 0, 0, { amount = 5 })
rejected("bad_param", "kick", 2, 2)
rejected("bad_param", "accept", 2, 2)
rejected("bad_param", "leave", 0, 0)
for _, amount in ipairs({ 0, -5, 1.5, 10000001, "5", 0 / 0, 1 / 0 }) do rejected("bad_param", "metal", 2, 2, { amount = amount }) end
rejected("bad_param", "metal", 2, 2)
rejected("bad_param", "energy", 2, 2, { amount = 5 })  -- less than 1 stored

local err, log = send("metal", 2, 2, { amount = 100 })
check(not err and log[1] == "cmd say a:I gave 100 metal to friend." and log[2] == "share 2 metal 100" and #log == 2,
  "metal: " .. table.concat(log, ";"))
err, log = send("metal", 3, -1, { amount = 10000000 })
check(not err and log[2] == "share 3 metal 212.5", "at most the stored amount: " .. tostring(log[2]))
W.players[2][1] = "evil//cheat\n/give"
err, log = send("metal", 2, 2, { amount = 5 })
check(not err and log[1]:find("^cmd say a:I gave 5 metal to evil") and not log[1]:find("//", 1, true)
  and not log[1]:find("\n"), "name in the note: " .. log[1])
W.players[2][1] = "friend"

for _, ids in ipairs({ {}, { 101, 101 }, { 101, 999 }, { 1.5 }, "101" }) do
  rejected("bad_units", "units", 2, 2, { units = ids })
end
rejected("bad_units", "units", 2, 2)
W.refuse = true
rejected("bad_units", "units", 2, 2, { units = { 101 } })
W.refuse = false
check(#mirrorNow() == 3 and W.selection[1] == 55, "nothing changed")
err, log = send("units", 2, 2, { units = { 101, 103 } })
check(not err and log[1] == "cmd say a:I gave 2 units to friend." and log[2] == "share 2 units 101,103" and #log == 2,
  "units: " .. table.concat(log, ";"))
check(W.selection[1] == 55 and #mirrorNow() == 1 and mirrorNow()[1] == 102, "selection restored, mirrored cleaned")

err, log = send("invite", 2, 2)
check(not err and log[2] == "rules sharemode invite 2" and log[1] == "cmd say a:I invited friend to join my squad.",
  "invite: " .. table.concat(log, ";"))
err, log = send("kick", 0, 1)
check(not err and log[2] == "rules sharemode kick 1", "kick")
W.rules["0commshare_invitecount"], W.rules["0commshare_invite_1_id"] = 1, 2
W.rules["0commshare_invite_1_timeleft"] = 30
err, log = send("accept", 2, 2)
check(not err and log[1] == "rules sharemode accept 2" and #log == 1, "accept")
rejected("bad_param", "invite", 2, 2)
W.teams[0][1] = 1
err, log = send("leave", 0, 0)
check(not err and log[2] == "rules sharemode unmerge" and log[1] == "cmd say a:I left squad's squad.", "leave")

fresh()
Share.report()
check(#W.lines == 1 and W.lines[1]:find("^players|players=%[{player=0|?,?team=0"), "report: " .. tostring(W.lines[1]))
check(W.lines[1]:find("ping=40,cpu=20", 1, true), "ping in ms, cpu in percent")
Share.report()
W.players[2][6] = 0.121
Share.update(0.5)
Share.update(0.5)
check(#W.lines == 1, "unchanged and jitter: not sent again")
W.players[2][6] = 0.5
Share.update(0.5)
check(#W.lines == 1, "not before the interval")
Share.update(0.5)
check(#W.lines == 2, "sent after a change")
link(true, string.rep("x", 1001))
W.players[2][6] = 0.9
Share.report()
check(#W.lines == 2, "send buffer full")
print("SHARE OK: " .. checks .. " checks")
