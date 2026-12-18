----------------------------------------------------------------
-- Features/AvatarStudio/Main.lua
-- Private PREVIEW only — does not change your live character unless
-- the user explicitly presses "Apply preview to me".
-- Adds a new "Avatar Studio" tab; does not modify existing Character tab.
----------------------------------------------------------------
do
	----------------------------------------------------------------
	-- State (isolated)
	----------------------------------------------------------------
	local AS = {
		previewModel = nil,
		world = nil,
		vf = nil,
		cam = nil,
		spin = 0,
		spinConn = nil,
		outfits = {}, -- name -> description snapshot (serialized table)
		animTracks = {},
		loadedDesc = nil,
	}

	----------------------------------------------------------------
	-- Page
	----------------------------------------------------------------
	if not UI.pages["Avatar Studio"] then
		UI.page("Avatar Studio")
	end
	Use("Avatar Studio")

	UI.section("About")
	UI.note("Avatar Studio is a private 3D preview. Changes here stay in the preview until you press Apply. Other players never see the preview rig.")

	----------------------------------------------------------------
	-- Preview host UI
	----------------------------------------------------------------
	UI.section("3D preview")
	local previewHost = new("Frame", {
		Size = UDim2.new(1, 0, 0, 220),
		BackgroundColor3 = Theme.Elevated,
		BorderSizePixel = 0,
	}, UI.pages["Avatar Studio"])
	corner(previewHost, 12)
	stroke(previewHost, Theme.Stroke, 1, 0)

	local vf = new("ViewportFrame", {
		Size = UDim2.new(1, -16, 1, -16),
		Position = UDim2.new(0, 8, 0, 8),
		BackgroundColor3 = C(24, 28, 36),
		BorderSizePixel = 0,
		Ambient = C(140, 145, 160),
		LightColor = C(255, 255, 250),
		LightDirection = Vector3.new(-0.5, -1, -0.4),
	}, previewHost)
	corner(vf, 10)
	AS.vf = vf

	local world = Instance.new("WorldModel")
	world.Parent = vf
	AS.world = world

	local cam = Instance.new("Camera")
	cam.Parent = vf
	vf.CurrentCamera = cam
	AS.cam = cam

	local function clearPreview()
		if AS.previewModel then
			AS.previewModel:Destroy()
			AS.previewModel = nil
		end
		for _, t in pairs(AS.animTracks) do
			pcall(function() t:Stop() end)
		end
		table.clear(AS.animTracks)
	end

	local function updateCamera()
		if not AS.previewModel or not AS.cam then return end
		local hrp = AS.previewModel:FindFirstChild("HumanoidRootPart")
			or AS.previewModel.PrimaryPart
			or AS.previewModel:FindFirstChildWhichIsA("BasePart")
		if not hrp then return end
		local dist = S["as.zoom"] or 6
		local ang = AS.spin
		local offset = Vector3.new(math.sin(ang) * dist, 1.5, math.cos(ang) * dist)
		AS.cam.CFrame = CFrame.new(hrp.Position + offset, hrp.Position + Vector3.new(0, 1, 0))
	end

	local function buildPreviewFromLocal()
		clearPreview()
		local ch = LocalPlayer.Character
		if not ch then
			notify("Avatar Studio", "No character to clone for preview")
			return
		end
		local ok, clone = pcall(function()
			ch.Archivable = true
			local c = ch:Clone()
			ch.Archivable = false
			return c
		end)
		if not ok or not clone then
			notify("Avatar Studio", "Could not clone character")
			return
		end
		-- strip scripts
		for _, d in ipairs(clone:GetDescendants()) do
			if d:IsA("BaseScript") or d:IsA("LocalScript") or d:IsA("Script") then
				d:Destroy()
			end
		end
		clone.Parent = AS.world
		AS.previewModel = clone
		local hrp = clone:FindFirstChild("HumanoidRootPart")
		if hrp then
			clone.PrimaryPart = hrp
			hrp.Anchored = true
			hrp.CFrame = CFrame.new(0, 2, 0)
		end
		updateCamera()
		notify("Avatar Studio", "Preview loaded from your character")
	end

	local function buildPreviewFromUserId(userId)
		clearPreview()
		notify("Avatar Studio", "Loading catalog avatar…")
		task.spawn(function()
			local ok, model = pcall(function()
				return Players:CreateHumanoidModelFromUserIdAsync(userId)
			end)
			if not ok or not model then
				notify("Avatar Studio", "Could not load that user")
				return
			end
			for _, d in ipairs(model:GetDescendants()) do
				if d:IsA("BaseScript") or d:IsA("LocalScript") or d:IsA("Script") then
					d:Destroy()
				end
			end
			model.Parent = AS.world
			AS.previewModel = model
			local hrp = model:FindFirstChild("HumanoidRootPart")
			if hrp then
				model.PrimaryPart = hrp
				hrp.Anchored = true
				hrp.CFrame = CFrame.new(0, 2, 0)
			end
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hum then
				pcall(function()
					AS.loadedDesc = hum:GetAppliedDescription()
				end)
			end
			updateCamera()
			notify("Avatar Studio", "Preview loaded")
		end)
	end

	Bt("Load my character into preview", function()
		buildPreviewFromLocal()
	end, true)

	In("as.user", "Preview username / userId", "e.g. builderman", function() end, { nocfg = true })
	Bt("Load user into preview", function()
		local raw = tostring(S["as.user"] or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^@", "")
		if raw == "" then
			notify("Avatar Studio", "Enter a username")
			return
		end
		task.spawn(function()
			local uid = tonumber(raw)
			if not uid then
				local ok, id = pcall(function() return Players:GetUserIdFromNameAsync(raw) end)
				if ok then uid = id end
			end
			if not uid then
				notify("Avatar Studio", "User not found")
				return
			end
			buildPreviewFromUserId(uid)
		end)
	end, true)

	Sl("as.zoom", "Preview zoom", 3, 14, 0.5, 6, function() updateCamera() end)
	T("as.spin", "Auto-rotate preview", function(v)
		if AS.spinConn then AS.spinConn:Disconnect() AS.spinConn = nil end
		if not v then return end
		AS.spinConn = RunService.RenderStepped:Connect(function(dt)
			AS.spin += dt * (S["as.spin.speed"] or 0.6)
			updateCamera()
		end)
	end)
	Sl("as.spin.speed", "Rotate speed", 0.1, 2, 0.1, 0.6, function() end, { auto = "as.spin" })
	Bt("Reset preview camera", function()
		AS.spin = 0
		updateCamera()
	end)

	----------------------------------------------------------------
	-- Body editor (preview only)
	----------------------------------------------------------------
	UI.section("Body editor (preview only)")
	local function applyPreviewScales()
		local model = AS.previewModel
		if not model then return end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		local ok, desc = pcall(function() return hum:GetAppliedDescription() end)
		if not ok or not desc then return end
		desc.HeightScale = S["as.body.height"] or 1
		desc.WidthScale = S["as.body.width"] or 1
		desc.DepthScale = S["as.body.depth"] or 1
		desc.HeadScale = S["as.body.head"] or 1
		desc.BodyTypeScale = S["as.body.type"] or 0
		desc.ProportionScale = S["as.body.prop"] or 0
		if S["as.body.color.on"] then
			local c = S["as.body.color"] or C(255, 204, 153)
			desc.HeadColor = c
			desc.TorsoColor = c
			desc.LeftArmColor = c
			desc.RightArmColor = c
			desc.LeftLegColor = c
			desc.RightLegColor = c
		end
		pcall(function() hum:ApplyDescription(desc) end)
		AS.loadedDesc = desc
		task.defer(updateCamera)
	end

	Sl("as.body.height", "Height", 0.5, 1.5, 0.05, 1, function() applyPreviewScales() end)
	Sl("as.body.width", "Width", 0.5, 1.5, 0.05, 1, function() applyPreviewScales() end)
	Sl("as.body.depth", "Depth", 0.5, 1.5, 0.05, 1, function() applyPreviewScales() end)
	Sl("as.body.head", "Head scale", 0.5, 1.5, 0.05, 1, function() applyPreviewScales() end)
	Sl("as.body.type", "Body type", 0, 1, 0.05, 0, function() applyPreviewScales() end)
	Sl("as.body.prop", "Proportion", 0, 1, 0.05, 0, function() applyPreviewScales() end)
	T("as.body.color.on", "Override body color", function() applyPreviewScales() end)
	Co("as.body.color", "Body color", C(255, 204, 153), function() applyPreviewScales() end)

	----------------------------------------------------------------
	-- Clothing / accessories by asset id (preview)
	----------------------------------------------------------------
	UI.section("Clothing & accessories (preview)")
	UI.note("Use catalog template / asset IDs. Applied to the preview rig only.")

	In("as.shirt", "Shirt template ID", "asset id", function() end, { nocfg = true })
	In("as.pants", "Pants template ID", "asset id", function() end, { nocfg = true })
	In("as.accessory", "Accessory asset ID", "asset id", function() end, { nocfg = true })

	Bt("Apply shirt/pants to preview", function()
		local model = AS.previewModel
		if not model then
			notify("Avatar Studio", "Load a preview first")
			return
		end
		local shirtId = tostring(S["as.shirt"] or ""):match("%d+")
		local pantsId = tostring(S["as.pants"] or ""):match("%d+")
		if shirtId then
			local sh = model:FindFirstChildOfClass("Shirt") or new("Shirt", { Name = "Shirt" }, model)
			sh.ShirtTemplate = "rbxassetid://" .. shirtId
		end
		if pantsId then
			local p = model:FindFirstChildOfClass("Pants") or new("Pants", { Name = "Pants" }, model)
			p.PantsTemplate = "rbxassetid://" .. pantsId
		end
		notify("Avatar Studio", "Clothing applied to preview")
	end, true)

	Bt("Add accessory to preview", function()
		local model = AS.previewModel
		if not model then
			notify("Avatar Studio", "Load a preview first")
			return
		end
		local id = tostring(S["as.accessory"] or ""):match("%d+")
		if not id then
			notify("Avatar Studio", "Enter accessory asset ID")
			return
		end
		task.spawn(function()
			local ok, acc = pcall(function()
				return game:GetService("InsertService"):LoadAsset(tonumber(id))
			end)
			if not ok or not acc then
				notify("Avatar Studio", "Could not load accessory")
				return
			end
			local item = acc:FindFirstChildOfClass("Accessory") or acc:FindFirstChildWhichIsA("Accoutrement")
			if item then
				item.Parent = model
				notify("Avatar Studio", "Accessory added to preview")
			else
				-- try first child
				local c = acc:GetChildren()[1]
				if c then c.Parent = model end
				notify("Avatar Studio", "Asset inserted (check preview)")
			end
			acc:Destroy()
		end)
	end)

	----------------------------------------------------------------
	-- Animation previews (preview rig)
	----------------------------------------------------------------
	UI.section("Animation studio (preview)")
	In("as.anim.id", "Animation asset ID", "rbxassetid numbers", function() end, { nocfg = true })
	Sl("as.anim.speed", "Playback speed", 0.25, 2, 0.05, 1, function()
		for _, t in pairs(AS.animTracks) do
			pcall(function() t:AdjustSpeed(S["as.anim.speed"] or 1) end)
		end
	end)
	T("as.anim.loop", "Loop animation", function() end, { default = true })

	Bt("Play animation on preview", function()
		local model = AS.previewModel
		if not model then
			notify("Avatar Studio", "Load a preview first")
			return
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		local id = tostring(S["as.anim.id"] or ""):match("%d+")
		if not id then
			notify("Avatar Studio", "Enter animation asset ID")
			return
		end
		for _, t in pairs(AS.animTracks) do pcall(function() t:Stop() end) end
		table.clear(AS.animTracks)
		local anim = Instance.new("Animation")
		anim.AnimationId = "rbxassetid://" .. id
		local ok, track = pcall(function() return hum:LoadAnimation(anim) end)
		if ok and track then
			track.Looped = S["as.anim.loop"] ~= false
			track:AdjustSpeed(S["as.anim.speed"] or 1)
			track:Play()
			AS.animTracks[1] = track
			notify("Avatar Studio", "Playing on preview")
		else
			notify("Avatar Studio", "Could not load animation")
		end
	end, true)

	Bt("Stop preview animations", function()
		for _, t in pairs(AS.animTracks) do pcall(function() t:Stop() end) end
		table.clear(AS.animTracks)
	end)

	----------------------------------------------------------------
	-- Outfit manager (local session storage)
	----------------------------------------------------------------
	UI.section("Outfit manager (local)")
	In("as.outfit.name", "Outfit name", "My outfit", function() end, { nocfg = true })

	Bt("Save preview as outfit", function()
		local name = tostring(S["as.outfit.name"] or ""):match("^%s*(.-)%s*$")
		if name == "" then name = "Outfit " .. tostring(#AS.outfits + 1) end
		local model = AS.previewModel
		local hum = model and model:FindFirstChildOfClass("Humanoid")
		if not hum then
			notify("Avatar Studio", "No preview to save")
			return
		end
		local ok, desc = pcall(function() return hum:GetAppliedDescription() end)
		if not ok or not desc then
			notify("Avatar Studio", "Could not snapshot description")
			return
		end
		AS.outfits[name] = desc:Clone()
		notify("Avatar Studio", "Saved outfit: " .. name)
	end, true)

	Bt("Load outfit into preview", function()
		local name = tostring(S["as.outfit.name"] or ""):match("^%s*(.-)%s*$")
		local desc = AS.outfits[name]
		if not desc then
			notify("Avatar Studio", "No outfit named: " .. tostring(name))
			return
		end
		local model = AS.previewModel
		local hum = model and model:FindFirstChildOfClass("Humanoid")
		if not hum then
			notify("Avatar Studio", "Load a preview first")
			return
		end
		pcall(function() hum:ApplyDescription(desc) end)
		AS.loadedDesc = desc
		notify("Avatar Studio", "Outfit loaded into preview")
	end)

	Bt("Delete named outfit", function()
		local name = tostring(S["as.outfit.name"] or ""):match("^%s*(.-)%s*$")
		AS.outfits[name] = nil
		notify("Avatar Studio", "Deleted: " .. tostring(name))
	end)

	----------------------------------------------------------------
	-- Apply to live character (explicit only)
	----------------------------------------------------------------
	UI.section("Apply to live character")
	UI.note("Optional. This is the only action that affects your real avatar (local client).")
	Bt("Apply preview description to ME", function()
		local model = AS.previewModel
		local srcHum = model and model:FindFirstChildOfClass("Humanoid")
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not srcHum or not hum then
			notify("Avatar Studio", "Need preview + live character")
			return
		end
		local ok, desc = pcall(function() return srcHum:GetAppliedDescription() end)
		if not ok or not desc then
			notify("Avatar Studio", "No description on preview")
			return
		end
		-- reuse existing Avatar hold system if present
		if Avatar and Avatar.captureOrig then pcall(Avatar.captureOrig) end
		local applied = false
		if Avatar and Avatar.applyDesc then
			applied = Avatar.applyDesc(hum, desc:Clone())
		else
			applied = pcall(function()
				if hum.ApplyDescriptionReset then
					hum:ApplyDescriptionReset(desc)
				else
					hum:ApplyDescription(desc)
				end
			end)
		end
		if Avatar then
			Avatar.desc = desc:Clone()
			Avatar.keep = true
			if Avatar.startHold then Avatar.startHold() end
		end
		notify("Avatar Studio", applied and "Applied to you" or "Apply attempted (game may block)")
	end, true)

	Bt("Clear preview", function()
		clearPreview()
		notify("Avatar Studio", "Preview cleared")
	end)

	-- Registry metadata (optional)
	if VE_Registry and VE_Registry.register then
		VE_Registry.register({
			id = "avatar_studio",
			name = "Avatar Studio",
			category = "AvatarStudio",
			description = "Private 3D avatar preview, body editor, outfits, animations",
			perf = "medium",
			cleanup = function()
				clearPreview()
				if AS.spinConn then AS.spinConn:Disconnect() AS.spinConn = nil end
			end,
		})
	end
end
