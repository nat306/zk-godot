function widget:GetInfo()
  return { name = "ZKG Testende", desc = "Nur fuer tests/couple_run.py: sprengt auf Zuruf die eigenen Einheiten",
    layer = 0, enabled = true }
end

-- Die Datei zkg_ende.flag im Datenordner loest das Spielende aus. Nie in einer Spielinstallation verwenden.
local done = false

function widget:GameFrame(frame)
  if done or frame % 30 ~= 0 or not VFS.FileExists("zkg_ende.flag", VFS.RAW) then return end
  done = true
  local units = Spring.GetTeamUnits(Spring.GetMyTeamID())
  Spring.Echo("ZKG Testende: Selbstzerstoerung von " .. #units .. " Einheiten")
  for _, id in ipairs(units) do Spring.GiveOrderToUnit(id, CMD.SELFD, {}, 0) end
end
