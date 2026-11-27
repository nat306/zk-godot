function widget:GetInfo()
  return { name = "ZKG AFK-Probe", desc = "Nur fuer tests/couple_run.py afk: meldet den Stand des Lag-Monitors",
    layer = 0, enabled = true }
end

-- Je Spielsekunde eine Zeile "ZKGP afk <sekunde> <abwesend 0|1>" ins infolog. Schaltet Cheats ein, damit
-- game_lagmonitor.lua jede empfangene Meldung ausgibt (/luarules debuglagplayer). Nie in eine
-- Spielinstallation.
function widget:GameFrame(frame)
  if frame == 30 then Spring.SendCommands("cheat 1") end
  if frame == 90 then Spring.SendCommands("luarules debuglagplayer " .. Spring.GetMyPlayerID()) end
  if frame % 30 ~= 0 then return end
  local lagging = Spring.GetPlayerRulesParam(Spring.GetMyPlayerID(), "lagmonitor_lagging")
  Spring.Echo(string.format("ZKGP afk %d %d", Spring.GetGameSeconds(), lagging == 1 and 1 or 0))
end
