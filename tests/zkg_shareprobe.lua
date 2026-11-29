function widget:GetInfo()
  return { name = "ZKG share probe", desc = "Logs storage and unit count of the own and the allied team",
           layer = 0, enabled = true }
end

-- tests/share_check.py reads these lines from the infolog: an observer beside the bridge.
function widget:GameFrame(frame)
  if frame % 15 ~= 0 then return end
  for _, team in ipairs({ 0, 2 }) do
    local metal = Spring.GetTeamResources(team, "metal")
    local energy = Spring.GetTeamResources(team, "energy")
    Spring.Echo(string.format("SHAREPROBE team=%d metal=%.1f energy=%.1f units=%d", team, metal or -1, energy or -1,
                              #(Spring.GetTeamUnits(team) or {})))
  end
end
