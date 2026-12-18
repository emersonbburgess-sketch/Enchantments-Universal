----------------------------------------------------------------
-- FEATURE PACK: Visual Plus (screen / camera / atmosphere extras)
----------------------------------------------------------------
do
	Use("Post FX")
	UI.section("Visual Plus")
	UI.note("Additional screen treatments. Does not replace existing Post FX controls.")

	-- Soft blur pulse
	T("vplus.pulseblur", "Heartbeat blur pulse", function(v)
		if not v then return end
	end)
	Sl("vplus.pulseblur.amt", "Pulse blur amount", 0, 12, 0.5, 3, function() end, { auto = "vplus.pulseblur" })
	Sl("vplus.pulseblur.rate", "Pulse rate", 0.4, 2, 0.1, 1, function() end, { auto = "vplus.pulseblur" })

	local pulseT = 0
	connect(RunService.RenderStepped, function(dt)
		if not S["vplus.pulseblur"] then return end
		pulseT += dt * (S["vplus.pulseblur.rate"] or 1)
		local a = (math.sin(pulseT * math.pi * 2) * 0.5 + 0.5) * (S["vplus.pulseblur.amt"] or 3)
		pcall(function() Eff.set("blur", "Size", a) end)
	end)

	T("vplus.cold", "Cold blue wash", function(v)
		if v then
			Eff.set("cc", "TintColor", C(200, 220, 255))
			Eff.set("cc", "Saturation", -0.1)
		end
	end)
	T("vplus.warm", "Warm golden wash", function(v)
		if v then
			Eff.set("cc", "TintColor", C(255, 230, 200))
			Eff.set("cc", "Saturation", 0.1)
		end
	end)
	T("vplus.toxic", "Toxic green wash", function(v)
		if v then
			Eff.set("cc", "TintColor", C(180, 255, 160))
		end
	end)
	T("vplus.noirplus", "High-contrast noir", function(v)
		if v then
			setValue("flt.bw", 1, false, true)
			setValue("cc.contrast", 0.35, false, true)
			setValue("vig.i", 0.55, false, true)
		end
	end)

	UI.section("Edge treatments")
	Sl("vplus.edge", "Soft edge darken", 0, 1, 0.05, 0, function(v) Scr.vignette(math.max(S["vig.i"] or 0, v)) end)
	T("vplus.letterbox.soft", "Soft letterbox fade", function(v) Scr.bars(v) end)
	Sl("vplus.letterbox.h", "Letterbox height", 0.05, 0.25, 0.01, 0.12, function() end)

	UI.section("Motion feel")
	T("vplus.fovpunch.jump", "FOV punch on jump", function(v) end)
	Sl("vplus.fovpunch.amt", "FOV punch amount", 1, 15, 1, 6, function() end)
	connect(UserInputService.JumpRequest, function()
		if not S["vplus.fovpunch.jump"] then return end
		local cam = Workspace.CurrentCamera
		if not cam then return end
		local base = cam.FieldOfView
		local amt = S["vplus.fovpunch.amt"] or 6
		cam.FieldOfView = base + amt
		tween(cam, 0.35, { FieldOfView = base })
	end)

	T("vplus.land.shake", "Camera nod on land", function(v) end)
	local wasAir = false
	connect(RunService.Heartbeat, function()
		if not S["vplus.land.shake"] then return end
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		local air = hum.FloorMaterial == Enum.Material.Air
		if wasAir and not air then
			Cam.shake(0.25, 0.2)
		end
		wasAir = air
	end)

	UI.section("Look filters (quick presets)")
	local function quick(...)
		local t = { ... }
		return function()
			UI.batch(function()
				for i = 1, #t, 2 do
					setValue(t[i], t[i + 1], false, true)
				end
			end)
		end
	end
	Bt("Look: Bleach bypass", quick("cc.contrast", 0.25, "cc.saturation", -0.25, "vig.i", 0.35, "grain.i", 0.2), false)
	Bt("Look: Teal & orange", quick("cc.tint", C(255, 220, 190), "cc.saturation", 0.2, "cc.contrast", 0.15), false)
	Bt("Look: Moonlight", quick("cc.tint", C(180, 200, 255), "cc.saturation", -0.15, "light.brightness", 1.8), false)
	Bt("Look: Harsh noon", quick("cc.contrast", 0.2, "cc.saturation", 0.15, "bloom.intensity", 0.7), false)
	Bt("Look: Soft pastel", quick("cc.saturation", 0.25, "cc.contrast", -0.05, "bloom.intensity", 0.9, "bloom.size", 40), false)
	Bt("Look: Gameboy green", quick("cc.tint", C(180, 255, 160), "flt.bw", 0.3, "pix.on", true), false)
	Bt("Look: Infrared", quick("cc.tint", C(255, 80, 80), "cc.saturation", -0.2, "cc.contrast", 0.3), false)
	Bt("Look: Deep ocean", quick("cc.tint", C(120, 160, 255), "flt.bw", 0.15, "vig.i", 0.4), false)
end
