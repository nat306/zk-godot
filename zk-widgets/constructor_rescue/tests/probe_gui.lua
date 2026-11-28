function widget:GetInfo()
	return { name = "ZKG151 GUI Probe", desc = "Test only: cheats, selects constructors, takes screenshots",
		layer = 10, enabled = true, handler = true }
end

-- Is the evade button really part of the visible Chili command menu? Only for tests/run.py --gui.
local frame, co = 0
local function log(...) Spring.Echo("GP " .. string.format(...)) end
local function wait(n)
	local untilFrame = frame + n
	repeat coroutine.yield() until frame >= untilFrame
end

local function spawn(name, x, z)
	local seen = {}
	for _, id in ipairs(Spring.GetAllUnits()) do seen[id] = true end
	Spring.SendCommands(string.format("give 1 %s 0 @%d,%d,%d", name, x, Spring.GetGroundHeight(x, z), z))
	for _ = 1, 300 do
		coroutine.yield()
		for _, id in ipairs(Spring.GetAllUnits()) do
			if not seen[id] and UnitDefs[Spring.GetUnitDefID(id)].name == name then return id end
		end
	end
	error("spawn failed " .. name)
end

-- All buttons of the two command panels which are attached to the screen.
local function panelButtons()
	local out = {}
	local function walk(o, shown)
		shown = shown and o.visible ~= false and not o.hidden
		local panel, x, y = string.match(o.name or "", "^(%a+)_(%d+)_(%d+)$")
		if shown and (panel == "orders" or panel == "statePanel") then
			local sx, sy = o:LocalToScreen(0, 0)
			local p = o.parent
			local psx, psy = p:LocalToScreen(0, 0)
			out[#out + 1] = { panel = panel, x = tonumber(x), y = tonumber(y), sx = sx, sy = sy, w = o.width,
				h = o.height, tooltip = o.tooltip or "", inside = sx >= psx - 2 and sy >= psy - 2
				and sx + o.width <= psx + p.width + 2 and sy + o.height <= psy + p.height + 2 }
		end
		for i = 1, #(o.children or {}) do walk(o.children[i], shown) end
	end
	walk(WG.Chili.Screen0, true)
	return out
end

local function find(tag)
	local custom = {}
	for _, c in ipairs(widgetHandler.customCommands or {}) do
		if string.find(string.lower((c.tooltip or "") .. (c.name or "")), "evade", 1, true) then
			custom[#custom + 1] = string.format("id=%d type=%d params=%d", c.id, c.type, #(c.params or {}))
		end
	end
	local engine = 0
	for _, c in ipairs(Spring.GetActiveCmdDescs()) do
		if string.find(string.lower((c.tooltip or "") .. (c.name or "")), "evade", 1, true) then engine = engine + 1 end
	end
	local button
	local counts = {}
	for _, b in ipairs(panelButtons()) do
		counts[b.panel] = (counts[b.panel] or 0) + 1
		log("button %s %s grid=%d,%d screen=%d,%d size=%dx%d inside=%s tip=%s", tag, b.panel, b.x, b.y, b.sx, b.sy,
			b.w, b.h, tostring(b.inside), (string.gsub(string.sub(b.tooltip, 1, 40), "[\n\r\255]", " ")))
		if string.find(string.lower(b.tooltip), "evade", 1, true) then button = b end
	end
	log("%s selected=%d customCommands_evade=[%s] engine_desc_evade=%d orders_buttons=%d state_buttons=%d", tag,
		#Spring.GetSelectedUnits(), table.concat(custom, ";"), engine, counts.orders or 0, counts.statePanel or 0)
	return button
end

local function shot(tag)
	wait(20)
	Spring.SendCommands("screenshot png")
	log("screenshot %s", tag)
	wait(40)
end

local function check(tag, units)
	Spring.SelectUnitArray(units)
	wait(60)
	log("%s wanted=%d selected=%d", tag, #units, #Spring.GetSelectedUnits())
	assert(#Spring.GetSelectedUnits() >= 1, "selection failed")
	local b = find(tag)
	local ok = b and b.inside and b.sx >= 0 and b.sy >= 0
	log("RESULT button.%s %s %s", tag, ok and "PASS" or "FAIL", b and string.format(
		"panel=%s grid=%d,%d screen=%d,%d inside=%s", b.panel, b.x, b.y, b.sx, b.sy, tostring(b.inside)) or "no button")
	shot(tag)
	return b
end

local function run()
	wait(30)
	for _, c in ipairs({ "cheat 1", "godmode 3", "globallos" }) do Spring.SendCommands(c) end
	-- Cheating arrives through the network, which takes longer on a slow display.
	for _ = 1, 600 do
		if Spring.IsCheatingEnabled() then break end
		coroutine.yield()
	end
	wait(10)
	local rescue = false
	for _, w in ipairs(widgetHandler.widgets) do
		if w.whInfo.name == "Constructor Rescue" then rescue = true end
	end
	log("widget_loaded=%s chili=%s", tostring(rescue), tostring(WG.Chili ~= nil))
	local con = spawn("cloakcon", 1100, 900)
	local com = spawn("dynstrike1", 1300, 900)
	local planeCon = spawn("planecon", 900, 900)
	local raider = spawn("cloakraid", 1100, 1100)
	Spring.SetCameraTarget(1100, Spring.GetGroundHeight(1100, 900), 900, 0)
	wait(60)
	check("constructor", { con })
	check("two", { con, com }) -- One on, one off: shown as off.
	check("aircon", { planeCon })
	check("commander", { com })
	-- Switch the constructor off with a click on its button, then look again.
	-- The same way the command menu handles a click on the button, twice.
	for _, step in ipairs({ { "constructor_off", "OFF" }, { "constructor_on_again", "ON" } }) do
		Spring.SelectUnitArray({ con })
		wait(30)
		local index
		for _, id in ipairs({ 39871, 39872 }) do index = index or Spring.GetCmdDescIndex(id) end
		assert(index, "no command description")
		Spring.SetActiveCommand(index, 1, true, false, false, false, false, false)
		wait(30)
		local b = check(step[1], { con })
		local shown = b and string.match(b.tooltip, "Evade enemies: (%u+)")
		log("RESULT button.%s_state %s tooltip shows %s", step[1], shown == step[2] and "PASS" or "FAIL", tostring(shown))
	end
	Spring.SelectUnitArray({ raider })
	wait(60)
	local b = find("raider_only")
	log("RESULT button.absent_for_non_constructor %s", b and "FAIL button shown" or "PASS none")
	log("DONE")
end

function widget:GameFrame(n)
	frame = n
	co = co or coroutine.create(run)
	if coroutine.status(co) ~= "dead" then
		local ok, err = coroutine.resume(co)
		if not ok then
			log("RESULT probe.crash FAIL %s", tostring(err))
			log("DONE")
		end
	end
end
