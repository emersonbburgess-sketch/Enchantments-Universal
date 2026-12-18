----------------------------------------------------------------
-- START (runs after all feature packs)
----------------------------------------------------------------
local startOk, startErr = pcall(function()
	UI.rebuildFavs()
	UI.select("Studio")
	refreshAll()
	openWindow()
	notify("Visual Enhancer", "Press " .. CONFIG.ToggleKey.Name .. " or tap VE to toggle")
end)
if not startOk then
	warn("[Visual Enhancer] startup error: " .. tostring(startErr))
	pcall(function()
		notify("Error", tostring(startErr))
	end)
end
