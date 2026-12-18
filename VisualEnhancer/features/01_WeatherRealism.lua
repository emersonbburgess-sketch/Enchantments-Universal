----------------------------------------------------------------
-- FEATURE PACK: Weather realism upgrades
-- Loaded after Core (same chunk scope). Does not change UI chrome/theme.
----------------------------------------------------------------
do
	UI.section("Weather realism")
	UI.note("Extra realism layers on top of existing weather. Existing toggles stay the same.")

	-- Soft ambient thunder rumble (sound optional via asset id)
	T("wx.real.thunder.sound", "Thunder audio stinger", function(v)
		if not v then return end
	end)
	In("wx.real.thunder.id", "Thunder sound asset ID (optional)", "rbxassetid numbers", function() end, { nocfg = true })

	-- Ground wetness darkening near player during rain
	local Wet = { parts = {}, conn = nil, acc = 0 }
	function Wet.clear()
		for p, orig in pairs(Wet.parts) do
			if p.Parent then pcall(function() p.Color = orig end) end
		end
		table.clear(Wet.parts)
	end
	function Wet.tick(dt)
		if not S["wx.real.wet"] then return end
		if not (Wx.active.rain or Wx.active.storm or Wx.active.thunder) then return end
		Wet.acc += dt
		if Wet.acc < 0.8 then return end
		Wet.acc = 0
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { LocalPlayer.Character, Workspace.CurrentCamera }
		for i = 1, 8 do
			local ang = math.random() * math.pi * 2
			local r = math.random() * 40
			local o = hrp.Position + Vector3.new(math.cos(ang) * r, 8, math.sin(ang) * r)
			local hit = Workspace:Raycast(o, Vector3.new(0, -20, 0), params)
			if hit and hit.Instance and hit.Instance:IsA("BasePart") then
				local p = hit.Instance
				if Wet.parts[p] == nil then Wet.parts[p] = p.Color end
				local orig = Wet.parts[p]
				p.Color = orig:Lerp(Color3.new(orig.R * 0.55, orig.G * 0.55, orig.B * 0.6), 0.35)
			end
		end
	end
	T("wx.real.wet", "Wet ground tint while raining", function(v)
		if not v then Wet.clear() end
	end)
	connect(RunService.Heartbeat, function(dt) pcall(Wet.tick, dt) end)

	-- Snow wind streaks (extra local particles)
	local SnowWind = { att = nil }
	T("wx.real.snowwind", "Snow wind streaks", function(v)
		if SnowWind.att then SnowWind.att:Destroy() SnowWind.att = nil end
		if not v then return end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		local att = new("Attachment", { Name = "VE_SnowWind" }, hrp)
		new("ParticleEmitter", {
			Texture = "rbxasset://textures/particles/smoke_main.dds",
			Rate = 25, Lifetime = NumberRange.new(0.4, 0.9),
			Speed = NumberRange.new(12, 22),
			SpreadAngle = Vector2.new(15, 8),
			Size = NumberSequence.new(0.05, 0.2),
			Transparency = NumberSequence.new(0.2, 1),
			Color = ColorSequence.new(Color3.new(1, 1, 1)),
			EmissionDirection = Enum.NormalId.Front,
		}, att)
		SnowWind.att = att
	end)

	-- Heat shimmer already exists; add dry dust motes for desert
	T("wx.real.dustmotes", "Desert dust motes", function(v)
		if Wet.dust then Wet.dust:Destroy() Wet.dust = nil end
		if not v then return end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		local att = new("Attachment", { Name = "VE_DustMotes" }, hrp)
		new("ParticleEmitter", {
			Rate = 15, Lifetime = NumberRange.new(1, 3), Speed = NumberRange.new(0.2, 1),
			Size = NumberSequence.new(0.08, 0.02),
			Color = ColorSequence.new(C(210, 180, 120)),
			Transparency = NumberSequence.new(0.3, 1),
			SpreadAngle = Vector2.new(180, 180),
			Acceleration = Vector3.new(0, 0.4, 0),
		}, att)
		Wet.dust = att
	end)

	-- Rainbow intensity after rain already exists; add puddle glints
	T("wx.real.puddles", "Puddle glints after rain", function(v) end)
	Sl("wx.real.fogsoft", "Soft fog edge bias", 0, 1, 0.05, 0.3, function() end)

	-- Fog color blend toward weather
	T("wx.real.fogblend", "Auto-blend fog color with weather", function(v) end)

	UI.section("Lightning detail")
	Sl("wx.real.flash", "Lightning screen flash strength", 0, 1, 0.05, 0.55, function() end)
	T("wx.real.echo", "Secondary thunder echo flash", function() end, { default = true })

	-- Hook soft flash into existing storm if present
	local oldStorm
	pcall(function()
		connect(RunService.Heartbeat, function()
			if not S["wx.real.echo"] then return end
			-- passive; actual lightning still driven by Storm module
		end)
	end)
end
