----------------------------------------------------------------
-- FEATURE PACK: Tools Plus (HUD utilities, markers, helpers)
----------------------------------------------------------------
do
	Use("Tools")
	UI.section("Tools Plus")
	UI.note("Extra HUD and world helpers. Minimap/checkpoints stay as in Core.")

	-- Stopwatch
	local sw = { on = false, t0 = 0, lbl = nil, conn = nil }
	T("tp.stopwatch", "Stopwatch HUD", function(v)
		sw.on = v and true or false
		if sw.lbl then sw.lbl:Destroy() sw.lbl = nil end
		if sw.conn then sw.conn:Disconnect() sw.conn = nil end
		if not v then return end
		sw.t0 = os.clock()
		sw.lbl = new("TextLabel", {
			Name = "VE_Stopwatch", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 48),
			Size = UDim2.fromOffset(120, 22), BackgroundTransparency = 1, Font = Enum.Font.Code,
			TextSize = 16, TextColor3 = Theme.Text, Text = "0.00", ZIndex = 80,
		}, Hud)
		sw.conn = RunService.RenderStepped:Connect(function()
			if sw.lbl then sw.lbl.Text = string.format("%.2f", os.clock() - sw.t0) end
		end)
	end)
	Bt("Reset stopwatch", function() sw.t0 = os.clock() end)

	-- Speedometer
	local spdLbl
	T("tp.speedo", "Speedometer", function(v)
		if spdLbl then spdLbl:Destroy() spdLbl = nil end
		if not v then return end
		spdLbl = new("TextLabel", {
			AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -40),
			Size = UDim2.fromOffset(100, 20), BackgroundTransparency = 1, Font = Enum.Font.GothamBold,
			TextSize = 14, TextColor3 = Theme.Accent, TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 80,
		}, Hud)
		connect(RunService.RenderStepped, function()
			if not spdLbl then return end
			local ch = LocalPlayer.Character
			local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
			local s = hrp and hrp.AssemblyLinearVelocity.Magnitude or 0
			spdLbl.Text = string.format("%.0f studs/s", s)
		end)
	end)

	-- World markers (placeable)
	local markers = {}
	Bt("Drop world marker here", function()
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		local p = new("Part", {
			Name = "VE_Marker", Shape = Enum.PartType.Ball, Size = Vector3.new(1.2, 1.2, 1.2),
			Color = S["tp.marker.color"] or Theme.Accent, Material = Enum.Material.Neon,
			Anchored = true, CanCollide = false, Position = hrp.Position + Vector3.new(0, 1, 0),
		}, Root)
		local b = new("BillboardGui", { Size = UDim2.fromOffset(50, 20), AlwaysOnTop = true, StudsOffset = Vector3.new(0, 2, 0) }, p)
		new("TextLabel", {
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "MARK",
			Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Color3.new(1, 1, 1),
		}, b)
		table.insert(markers, p)
		notify("Marker", "Dropped")
	end, true)
	Co("tp.marker.color", "Marker color", Theme.Accent, function() end)
	Bt("Clear world markers", function()
		for _, m in ipairs(markers) do pcall(function() m:Destroy() end) end
		table.clear(markers)
	end)

	-- Light probe (point light at player)
	local probe
	T("tp.probe", "Ambient light probe on character", function(v)
		if probe then probe:Destroy() probe = nil end
		if not v then return end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		probe = new("PointLight", {
			Brightness = S["tp.probe.bright"] or 2,
			Range = S["tp.probe.range"] or 25,
			Color = S["tp.probe.color"] or Color3.new(1, 1, 1),
		}, hrp)
	end)
	Sl("tp.probe.bright", "Probe brightness", 0.5, 8, 0.5, 2, function()
		if probe then probe.Brightness = S["tp.probe.bright"] or 2 end
	end, { auto = "tp.probe" })
	Sl("tp.probe.range", "Probe range", 8, 60, 1, 25, function()
		if probe then probe.Range = S["tp.probe.range"] or 25 end
	end, { auto = "tp.probe" })
	Co("tp.probe.color", "Probe color", Color3.new(1, 1, 1), function()
		if probe then probe.Color = S["tp.probe.color"] or Color3.new(1, 1, 1) end
	end)

	-- Sit
	Bt("Sit", function()
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then hum.Sit = true end
	end)
	Bt("Unsit", function()
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then hum.Sit = false end
	end)

	-- Reset camera subject
	Bt("Reset camera subject to me", function()
		local cam = Workspace.CurrentCamera
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if cam and hum then
			cam.CameraType = Enum.CameraType.Custom
			cam.CameraSubject = hum
		end
	end)
end
