----------------------------------------------------------------
-- FEATURE PACK: Character customization & local cosmetics
----------------------------------------------------------------
do
	Use("Character")
	UI.section("Character Plus")
	UI.note("Local cosmetics. Other players may or may not see some of these depending on the game.")

	-- Rainbow body cycle
	local rainbowConn
	T("chrp.rainbow", "Rainbow body color cycle", function(v)
		if rainbowConn then rainbowConn:Disconnect() rainbowConn = nil end
		if not v then return end
		local t = 0
		rainbowConn = RunService.RenderStepped:Connect(function(dt)
			t += dt * (S["chrp.rainbow.speed"] or 0.25)
			local c = Color3.fromHSV(t % 1, 0.7, 1)
			local ch = LocalPlayer.Character
			if not ch then return end
			for _, p in ipairs(ch:GetChildren()) do
				if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
					p.Color = c
				end
			end
		end)
	end)
	Sl("chrp.rainbow.speed", "Rainbow speed", 0.05, 1, 0.05, 0.25, function() end, { auto = "chrp.rainbow" })

	T("chrp.neon", "Neon all body parts", function(v)
		local ch = LocalPlayer.Character
		if not ch then return end
		for _, p in ipairs(ch:GetDescendants()) do
			if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
				if v then
					p:SetAttribute("VE_Mat", p.Material.Name)
					p.Material = Enum.Material.Neon
				else
					local n = p:GetAttribute("VE_Mat")
					if n then pcall(function() p.Material = Enum.Material[n] end) end
				end
			end
		end
	end)

	T("chrp.glass", "Glass body", function(v)
		local ch = LocalPlayer.Character
		if not ch then return end
		for _, p in ipairs(ch:GetDescendants()) do
			if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
				if v then
					p.Material = Enum.Material.Glass
					p.Transparency = 0.4
				else
					p.Transparency = 0
				end
			end
		end
	end)

	T("chrp.forcefield", "ForceField body", function(v)
		local ch = LocalPlayer.Character
		if not ch then return end
		for _, p in ipairs(ch:GetDescendants()) do
			if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
				p.Material = v and Enum.Material.ForceField or Enum.Material.Plastic
			end
		end
	end)

	-- Sparkle feet
	local feetAtt
	T("chrp.sparklefeet", "Sparkle feet", function(v)
		if feetAtt then feetAtt:Destroy() feetAtt = nil end
		if not v then return end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		local att = new("Attachment", { Position = Vector3.new(0, -2.5, 0) }, hrp)
		new("ParticleEmitter", {
			Rate = 20, Lifetime = NumberRange.new(0.3, 0.7), Speed = NumberRange.new(0.5, 1.5),
			Size = NumberSequence.new(0.15, 0), LightEmission = 0.8,
			Color = ColorSequence.new(S["chrp.sparkle.color"] or Theme.Accent),
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
		}, att)
		feetAtt = att
	end)
	Co("chrp.sparkle.color", "Sparkle color", Theme.Accent, function() end)

	-- Halo
	local halo
	T("chrp.halo", "Halo above head", function(v)
		if halo then halo:Destroy() halo = nil end
		if not v then return end
		local ch = LocalPlayer.Character
		local head = ch and ch:FindFirstChild("Head")
		if not head then return end
		halo = new("Part", {
			Name = "VE_Halo", Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon,
			Color = S["chrp.halo.color"] or C(255, 220, 100), Size = Vector3.new(0.15, 1.8, 1.8),
			CanCollide = false, Massless = true, Anchored = false, CastShadow = false,
		}, ch)
		local w = Instance.new("Weld")
		w.Part0 = head
		w.Part1 = halo
		w.C0 = CFrame.new(0, 1.2, 0) * CFrame.Angles(0, 0, math.pi / 2)
		w.Parent = halo
	end)
	Co("chrp.halo.color", "Halo color", C(255, 220, 100), function() end)

	-- Name tag vanity (local Billboard)
	local tag
	T("chrp.tag", "Local vanity name tag", function(v)
		if tag then tag:Destroy() tag = nil end
		if not v then return end
		local ch = LocalPlayer.Character
		local head = ch and ch:FindFirstChild("Head")
		if not head then return end
		tag = new("BillboardGui", {
			Size = UDim2.fromOffset(120, 30), StudsOffset = Vector3.new(0, 2.5, 0), AlwaysOnTop = true,
		}, head)
		new("TextLabel", {
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
			Text = tostring(S["chrp.tag.text"] or LocalPlayer.DisplayName),
			Font = Enum.Font.GothamBold, TextSize = 16,
			TextColor3 = S["chrp.tag.color"] or Theme.Accent,
		}, tag)
	end)
	In("chrp.tag.text", "Tag text", "Display name", function() if S["chrp.tag"] then setValue("chrp.tag", false) setValue("chrp.tag", true) end end, { nocfg = true })
	Co("chrp.tag.color", "Tag color", Theme.Accent, function() end)

	-- Animation speed
	T("chrp.animspeed.on", "Custom animation speed", function(v)
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		for _, t in ipairs(hum:GetPlayingAnimationTracks()) do
			t:AdjustSpeed(v and (S["chrp.animspeed"] or 1) or 1)
		end
	end)
	Sl("chrp.animspeed", "Animation speed", 0.1, 3, 0.1, 1, function()
		if S["chrp.animspeed.on"] then
			local ch = LocalPlayer.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hum then
				for _, t in ipairs(hum:GetPlayingAnimationTracks()) do
					t:AdjustSpeed(S["chrp.animspeed"] or 1)
				end
			end
		end
	end, { auto = "chrp.animspeed.on" })

	UI.section("Accessory tools")
	Bt("Hide all hats now", function()
		local ch = LocalPlayer.Character
		if not ch then return end
		for _, a in ipairs(ch:GetChildren()) do
			if a:IsA("Accessory") then
				for _, d in ipairs(a:GetDescendants()) do
					if d:IsA("BasePart") then d.Transparency = 1 end
				end
			end
		end
	end)
	Bt("Show all hats now", function()
		local ch = LocalPlayer.Character
		if not ch then return end
		for _, a in ipairs(ch:GetChildren()) do
			if a:IsA("Accessory") then
				for _, d in ipairs(a:GetDescendants()) do
					if d:IsA("BasePart") then d.Transparency = 0 end
				end
			end
		end
	end)
	Bt("Remove local accessories", function()
		local ch = LocalPlayer.Character
		if not ch then return end
		for _, a in ipairs(ch:GetChildren()) do
			if a:IsA("Accessory") then a:Destroy() end
		end
	end)

	-- Respawn hooks for cosmetics
	table.insert(Chr.spawnHooks, function()
		task.wait(0.6)
		if S["chrp.rainbow"] then setValue("chrp.rainbow", true) end
		if S["chrp.sparklefeet"] then setValue("chrp.sparklefeet", true) end
		if S["chrp.halo"] then setValue("chrp.halo", true) end
		if S["chrp.tag"] then setValue("chrp.tag", true) end
	end)
end
