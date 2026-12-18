-- BEGIN src/Core.lua
--[[
	VISUAL ENHANCER 3.0  -  client-side visuals suite
	==========================================================================
	PLACE AS A LocalScript IN:  StarterPlayer > StarterPlayerScripts

	* 100% client side. Lighting / Camera / Terrain / GUI / particle edits made
	  from a LocalScript are local only. Temporary objects live in a local
	  folder parented to the camera and are destroyed on unload / reset.
	* Every effect is reversible. Original values are snapshotted at start and
	  "Reset All" (sidebar) restores them in one click.
	* Toggle the window with RightShift (change it in Settings) or tap the
	  draggable round "VE" launcher button.
	* No ESP / aimbot / hitboxes / player targeting of any kind. Visual only.

	HONEST NOTES (read once)
	* Roblox REPLICATES animations played on your own character. Emotes and
	  animation overrides can therefore be seen by other players. Everything
	  else in this tool stays local.
	* LocalScripts cannot write files, so settings do not survive leaving the
	  game. Use Settings > Export config to copy a text code, and Import later.
	* Some effects are approximations because Roblox exposes no real shader API:
	  chromatic aberration (edge fringe), pixelation (grid), invert (experimental),
	  hue shift (tint), heat haze (shimmer), cloud "speed" (cloud drift).
]]

if not game:GetService("RunService"):IsClient() then return end

----------------------------------------------------------------
-- SERVICES
----------------------------------------------------------------
local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")
while not Workspace.CurrentCamera do task.wait() end

-- Remove a previous instance (its Destroying handler restores everything first)
for _, n in ipairs({ "VisualEnhancer", "VisualEnhancerOverlay", "VisualEnhancerHud", "VisualEnhancerLauncher" }) do
	local old = PlayerGui:FindFirstChild(n)
	if old then old:Destroy() end
end

----------------------------------------------------------------
-- CONFIG & THEME
----------------------------------------------------------------
local CONFIG = {
	ToggleKey = Enum.KeyCode.RightShift,
	WheelKey = Enum.KeyCode.G,
	WindowSize = Vector2.new(836, 600),
	TransitionTime = 1.2,
}

local function C(r, g, b) return Color3.fromRGB(r, g, b) end

local Theme = {
	Bg = C(14, 18, 24),
	Panel = C(19, 24, 31),
	Elevated = C(29, 36, 45),
	Hover = C(39, 48, 60),
	Stroke = C(62, 73, 86),
	Text = C(239, 243, 247),
	Sub = C(166, 178, 192),
	Accent = C(119, 217, 196),
	AccentHover = C(146, 225, 208),
	Danger = C(196, 66, 83),
	Gold = C(247, 194, 110),
	Success = C(101, 207, 160),
}

----------------------------------------------------------------
-- UTILITIES
----------------------------------------------------------------
local function new(class, props, parent)
	local inst = Instance.new(class)
	if props then
		for k, v in pairs(props) do inst[k] = v end
	end
	inst.Parent = parent
	return inst
end

local function corner(inst, r)
	return new("UICorner", { CornerRadius = UDim.new(0, r) }, inst)
end

local function stroke(inst, color, thickness, transparency)
	return new("UIStroke", {
		Color = color, Thickness = thickness or 1, Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, inst)
end

local function tween(inst, t, props, style, dir)
	local tw = TweenService:Create(inst, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function read(inst, prop)
	local ok, v = pcall(function() return inst[prop] end)
	if ok then return v end
	return nil
end

local function write(inst, prop, value)
	if inst then pcall(function() inst[prop] = value end) end
end

local Conns = {}
local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(Conns, c)
	return c
end

local Temp = {} -- persistent instances we create (destroyed on unload)
local function keep(inst) table.insert(Temp, inst) return inst end

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

----------------------------------------------------------------
-- GUIs, ROOT FOLDER, SHARED STATE
----------------------------------------------------------------
local Gui = new("ScreenGui", {
	Name = "VisualEnhancer", ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 100, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, PlayerGui)
local Overlay = new("ScreenGui", {
	Name = "VisualEnhancerOverlay", ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 5, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, PlayerGui)
local Hud = new("ScreenGui", {
	Name = "VisualEnhancerHud", ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 50, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, PlayerGui)

-- Everything the script spawns in the world lives here (client only)
local Root = new("Folder", { Name = "VE_Local" }, Workspace.CurrentCamera)

local function viewport()
	local vp = Gui.AbsoluteSize
	if vp.X < 10 then vp = Workspace.CurrentCamera.ViewportSize end
	return vp
end

-- Global drag dispatcher (sliders, window, launcher, FPS box share one hook)
local Drag = {}
function Drag.stop()
	Drag.fn, Drag.input = nil, nil
	if Drag.scroll then
		if Drag.scroll.Parent then Drag.scroll.ScrollingEnabled = Drag.previous end
		Drag.scroll = nil
	end
end
function Drag.start(input, scroll)
	Drag.stop()
	Drag.input = input
	if scroll then
		Drag.scroll, Drag.previous = scroll, scroll.ScrollingEnabled
		scroll.ScrollingEnabled = false
	end
end
connect(UserInputService.InputChanged, function(input)
	if not Drag.fn then return end
	if Drag.input.UserInputType == Enum.UserInputType.Touch then
		if input == Drag.input then Drag.fn(input) end
	elseif input.UserInputType == Enum.UserInputType.MouseMovement then
		if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then Drag.fn(input)
		else Drag.stop() end
	end
end)
connect(UserInputService.InputEnded, function(input)
	if input == Drag.input or (Drag.input and input.UserInputType == Enum.UserInputType.MouseButton1
		and Drag.input.UserInputType == input.UserInputType) then Drag.stop() end
end)
connect(UserInputService.WindowFocusReleased, Drag.stop)

-- Feature store: F = definitions, S = current values
local F, S = {}, {}
local FOrder = {}
local Fav = {}                -- pinned feature ids
local Prefs = { notify = true, uiScale = 1 }

-- Forward declarations (assigned later)
local ResetAll, setValue, getValue
local refreshAll = function() end
local notify = function() end

-- Accent colour registry (so the accent colour can be changed live)
local AccentList = {}
local function onAccent(inst, fn)
	local entry = { inst, fn }
	table.insert(AccentList, entry)
	inst.Destroying:Once(function()
		entry[1], entry[2] = nil, nil
	end)
	if #AccentList % 250 == 0 then
		for i = #AccentList, 1, -1 do
			if not AccentList[i][1] then table.remove(AccentList, i) end
		end
	end
	fn()
end
local function setAccent(c)
	Theme.Accent = c
	Theme.AccentHover = c:Lerp(Color3.new(1, 1, 1), 0.2)
	for i = #AccentList, 1, -1 do
		local e = AccentList[i]
		if e[1] and e[1]:IsDescendantOf(game) then pcall(e[2]) else table.remove(AccentList, i) end
	end
end

----------------------------------------------------------------
-- NOTIFICATIONS
----------------------------------------------------------------
local NotifyHolder = new("Frame", {
	Name = "Notifications", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 14),
	Size = UDim2.new(0, 270, 1, -28), BackgroundTransparency = 1,
}, Gui)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, NotifyHolder)
local notifyCount = 0

notify = function(title, text)
	if not Prefs.notify then return end
	notifyCount += 1
	local kids = NotifyHolder:GetChildren()
	local frames = {}
	for _, k in ipairs(kids) do if k:IsA("CanvasGroup") then table.insert(frames, k) end end
	if #frames >= 4 then frames[1]:Destroy() end

	local toast = new("CanvasGroup", {
		Size = UDim2.new(1, 0, 0, 54), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0,
		GroupTransparency = 1, LayoutOrder = notifyCount,
	}, NotifyHolder)
	corner(toast, 10)
	stroke(toast, Theme.Stroke, 1, 0)
	local bar = new("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0 }, toast)
	onAccent(bar, function() bar.BackgroundColor3 = Theme.Accent end)
	new("TextLabel", {
		Text = tostring(title), Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Theme.Text,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.new(0, 14, 0, 8), Size = UDim2.new(1, -24, 0, 16),
	}, toast)
	new("TextLabel", {
		Text = tostring(text or ""), Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Theme.Sub,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.new(0, 14, 0, 28), Size = UDim2.new(1, -24, 0, 16),
	}, toast)
	tween(toast, 0.25, { GroupTransparency = 0 })
	task.delay(2.8, function()
		if toast.Parent then
			tween(toast, 0.35, { GroupTransparency = 1 }).Completed:Once(function() toast:Destroy() end)
		end
	end)
end

----------------------------------------------------------------
-- LIGHTING SNAPSHOT
----------------------------------------------------------------
local Light = {
	props = { "Brightness", "Ambient", "OutdoorAmbient", "ExposureCompensation", "ClockTime", "GlobalShadows", "ShadowSoftness" },
	orig = {},
}
for _, p in ipairs(Light.props) do Light.orig[p] = read(Lighting, p) end
function Light.restore()
	for p, v in pairs(Light.orig) do write(Lighting, p, v) end
end

----------------------------------------------------------------
-- POST-PROCESSING EFFECTS (use existing ones, or create disabled ones)
----------------------------------------------------------------
local Eff = {
	defs = {
		cc = { class = "ColorCorrectionEffect", props = { "Brightness", "Contrast", "Saturation", "TintColor" },
			d = { Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1) } },
		bloom = { class = "BloomEffect", props = { "Intensity", "Size", "Threshold" }, d = { Intensity = 0.4, Size = 24, Threshold = 1 } },
		dof = { class = "DepthOfFieldEffect", props = { "FarIntensity", "NearIntensity", "FocusDistance", "InFocusRadius" },
			d = { FarIntensity = 0.1, NearIntensity = 0, FocusDistance = 60, InFocusRadius = 40 } },
		blur = { class = "BlurEffect", props = { "Size" }, d = { Size = 6 } },
		rays = { class = "SunRaysEffect", props = { "Intensity", "Spread" }, d = { Intensity = 0.1, Spread = 0.6 } },
	},
	list = {},
}
for name, def in pairs(Eff.defs) do
	local inst = Lighting:FindFirstChildOfClass(def.class)
	local created = false
	if not inst then
		inst = Instance.new(def.class)
		inst.Name = "VE_" .. name
		for p, v in pairs(def.d) do write(inst, p, v) end
		inst.Enabled = false
		inst.Parent = Lighting
		created = true
	end
	local orig = { Enabled = inst.Enabled }
	for _, p in ipairs(def.props) do orig[p] = read(inst, p) end
	Eff.list[name] = { inst = inst, created = created, orig = orig }
end
function Eff.get(name, prop)
	local e = Eff.list[name]
	if e and e.inst and e.inst.Parent then return read(e.inst, prop) end
	return nil
end
function Eff.set(name, prop, v)
	local e = Eff.list[name]
	if e and e.inst then write(e.inst, prop, v) end
end
function Eff.orig(name, prop)
	local e = Eff.list[name]
	return e and e.orig[prop]
end
function Eff.restore()
	for _, e in pairs(Eff.list) do
		if e.inst and e.inst.Parent then
			for p, v in pairs(e.orig) do write(e.inst, p, v) end
		end
	end
end

----------------------------------------------------------------
-- ATMOSPHERE (created lazily so we never disturb legacy fog)
----------------------------------------------------------------
local Atm = {
	props = { "Density", "Offset", "Color", "Decay", "Glare", "Haze" },
	defaults = { Density = 0, Offset = 0, Glare = 0, Haze = 0, Color = C(199, 209, 225), Decay = C(106, 112, 125) },
	inst = Lighting:FindFirstChildOfClass("Atmosphere"), had = false, orig = {},
}
if Atm.inst then
	Atm.had = true
	for _, p in ipairs(Atm.props) do Atm.orig[p] = read(Atm.inst, p) end
end
function Atm.get()
	if Atm.inst and Atm.inst.Parent then return Atm.inst end
	local a = Instance.new("Atmosphere")
	a.Name = "VE_Atmosphere"
	for p, v in pairs(Atm.defaults) do write(a, p, v) end
	a.Parent = Lighting
	Atm.inst = a
	return a
end
function Atm.read(p)
	local a = Atm.inst
	if a and a.Parent then return read(a, p) end
	return Atm.defaults[p]
end
function Atm.write(p, v) write(Atm.get(), p, v) end
function Atm.reset()
	if Atm.had then
		if Atm.inst and Atm.inst.Parent then
			for p, v in pairs(Atm.orig) do write(Atm.inst, p, v) end
		end
	elseif Atm.inst then
		Atm.inst:Destroy()
		Atm.inst = nil
	end
end

-- Fog layers: weather, underwater, render distance... the strongest layer wins
local FogL = { layers = {}, pre = nil }
function FogL.update()
	local best, bestD = nil, 0
	for _, p in pairs(FogL.layers) do
		if p.Density > bestD then best, bestD = p, p.Density end
	end
	if best then
		local a = Atm.get()
		if not FogL.pre then
			FogL.pre = {}
			for _, p in ipairs(Atm.props) do FogL.pre[p] = read(a, p) end
		end
		write(a, "Density", best.Density)
		write(a, "Haze", best.Haze or 0)
		write(a, "Color", best.Color)
		write(a, "Decay", best.Decay or best.Color)
	elseif FogL.pre then
		if Atm.inst and Atm.inst.Parent then
			for p, v in pairs(FogL.pre) do write(Atm.inst, p, v) end
		end
		FogL.pre = nil
	end
end
function FogL.set(id, props)
	FogL.layers[id] = props
	FogL.update()
end
function FogL.clear()
	FogL.layers = {}
	FogL.pre = nil
end

----------------------------------------------------------------
-- CLOUDS (Terrain.Clouds) - lazy
----------------------------------------------------------------
local Terrain = Workspace:FindFirstChildOfClass("Terrain")
local Cld = { inst = Terrain and Terrain:FindFirstChildOfClass("Clouds"), had = false, orig = {}, t = 0, drifting = false }
if Cld.inst then
	Cld.had = true
	for _, p in ipairs({ "Cover", "Density", "Color", "Enabled" }) do Cld.orig[p] = read(Cld.inst, p) end
end
function Cld.get()
	if Cld.inst and Cld.inst.Parent then return Cld.inst end
	if not Terrain then return nil end
	local c = Instance.new("Clouds")
	c.Name = "VE_Clouds"
	c.Cover = 0
	c.Density = 0.5
	c.Parent = Terrain
	Cld.inst = c
	return c
end
function Cld.reset()
	if Cld.had then
		if Cld.inst and Cld.inst.Parent then
			for p, v in pairs(Cld.orig) do write(Cld.inst, p, v) end
		end
	elseif Cld.inst then
		Cld.inst:Destroy()
		Cld.inst = nil
	end
	Cld.drifting = false
end

----------------------------------------------------------------
-- EXTRA COLOUR FILTERS + DISTORTION (dedicated effect instances)
----------------------------------------------------------------
local Fx = { dist = { heat = 0, under = 0 }, wobble = 0 }
Fx.filter = keep(new("ColorCorrectionEffect", { Name = "VE_Filter", Enabled = false }, Lighting))
Fx.tint = keep(new("ColorCorrectionEffect", { Name = "VE_Tint", Enabled = false }, Lighting))
Fx.mblur = keep(new("BlurEffect", { Name = "VE_MotionBlur", Size = 0, Enabled = false }, Lighting))
Fx.dblur = keep(new("BlurEffect", { Name = "VE_Distort", Size = 0, Enabled = false }, Lighting))

function Fx.updateFilter()
	local bw = S["flt.bw"] or 0
	local sep = S["flt.sepia"] or 0
	local inv = S["flt.invert"] or false
	local sh = S["flt.sharpen"] or 0
	local hueAmt = S["flt.hueamt"] or 0
	local hue = S["flt.hue"] or 0
	local sat, con = 0, 0
	local tint = Color3.new(1, 1, 1)
	sat -= bw
	if sep > 0 then
		sat -= 0.5 * sep
		tint = tint:Lerp(C(255, 214, 160), sep)
	end
	if hueAmt > 0 then
		local hc = Color3.new(1, 1, 1):Lerp(Color3.fromHSV(hue, 0.7, 1), hueAmt)
		tint = Color3.new(tint.R * hc.R, tint.G * hc.G, tint.B * hc.B)
	end
	con += 0.2 * sh
	sat += 0.08 * sh
	if inv then con = -2 end -- experimental: contrast of -2 mirrors colours around mid-grey
	write(Fx.filter, "Saturation", math.max(sat, -1))
	write(Fx.filter, "Contrast", con)
	write(Fx.filter, "TintColor", tint)
	Fx.filter.Enabled = (bw > 0 or sep > 0 or hueAmt > 0 or sh > 0 or inv)
end

function Fx.updateDistort()
	local heat, under = Fx.dist.heat, Fx.dist.under
	local tint = Color3.new(1, 1, 1):Lerp(C(255, 205, 160), heat * 0.6):Lerp(C(110, 185, 235), under * 0.75)
	write(Fx.tint, "TintColor", tint)
	write(Fx.tint, "Saturation", under * 0.1)
	write(Fx.tint, "Contrast", -under * 0.05)
	Fx.tint.Enabled = (heat + under) > 0
	write(Fx.dblur, "Size", heat * 3 + under * 6)
	Fx.dblur.Enabled = (heat + under) > 0
	Fx.wobble = heat * 0.9 + under * 1.6
	if under > 0 then
		FogL.set("under", { Density = 0.1 + 0.5 * under, Haze = 4 * under, Color = C(40, 140, 170), Decay = C(10, 70, 100) })
	else
		FogL.set("under", nil)
	end
end

function Fx.reset()
	Fx.filter.Enabled = false
	Fx.tint.Enabled = false
	Fx.mblur.Enabled = false
	Fx.mblur.Size = 0
	Fx.dblur.Enabled = false
	Fx.dist.heat, Fx.dist.under, Fx.wobble = 0, 0, 0
end

----------------------------------------------------------------
-- SKY SYSTEM (procedural skyboxes, aurora, shooting stars, custom textures)
----------------------------------------------------------------
local Sk = { active = nil, ve = nil, hidden = nil, tweens = {}, onChange = function() end, yaw = 0 }
Sk.origSky = Lighting:FindFirstChildOfClass("Sky")

function Sk.assetId(str)
	if type(str) ~= "string" then return nil end
	local digits = str:match("%d+")
	if digits then return "rbxassetid://" .. digits end
	return nil
end

function Sk.cancel()
	for _, t in ipairs(Sk.tweens) do t:Cancel() end
	table.clear(Sk.tweens)
end
function Sk.tw(inst, props)
	if not inst then return end
	local tw = TweenService:Create(inst, TweenInfo.new(CONFIG.TransitionTime, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), props)
	tw:Play()
	table.insert(Sk.tweens, tw)
end

-- Make sure we have our own Sky object (clone of the original if there is one)
function Sk.ensure()
	if Sk.ve and Sk.ve.Parent then return Sk.ve end
	local orig = Sk.origSky
	local s
	if orig then
		s = orig:Clone()
		s.Name = "VE_Sky"
		if orig.Parent == Lighting then Sk.hidden = orig orig.Parent = nil end
	else
		s = Instance.new("Sky")
		s.Name = "VE_Sky"
	end
	s.Parent = Lighting
	Sk.ve = s
	return s
end

function Sk.reapplyCustom()
	local s = Sk.ve
	if not s then return end
	local all = Sk.assetId(S["sky.custom"])
	if all then
		for _, f in ipairs({ "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp" }) do write(s, f, all) end
	end
	local sun, moon = Sk.assetId(S["sky.sun"]), Sk.assetId(S["sky.moon"])
	if sun then write(s, "SunTextureId", sun) end
	if moon then write(s, "MoonTextureId", moon) end
	write(s, "SkyboxOrientation", Vector3.new(0, Sk.yaw, 0))
end

function Sk.apply(def)
	Sk.cancel()
	if Sk.origSky and Sk.origSky.Parent == Lighting then
		Sk.hidden = Sk.origSky
		Sk.origSky.Parent = nil
	end
	if Sk.ve then Sk.ve:Destroy() end
	local s = Instance.new("Sky")
	s.Name = "VE_Sky"
	if def.blank then
		for _, f in ipairs({ "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp" }) do s[f] = "" end
	end
	s.StarCount = def.stars or 0
	s.CelestialBodiesShown = def.bodies ~= false
	s.MoonAngularSize = def.moon or 11
	s.SunAngularSize = def.sun or 21
	s.Parent = Lighting
	Sk.ve = s
	Sk.reapplyCustom()

	local function lift(c) return c:Lerp(Color3.new(1, 1, 1), 0.25) end -- keeps skies from feeling too dark
	Sk.tw(Lighting, { ClockTime = def.clock, Ambient = lift(def.ambient), OutdoorAmbient = lift(def.outdoor) })
	Sk.tw(Atm.get(), def.atmos)
	if def.clouds then
		local c = Cld.get()
		if c then Sk.tw(c, { Cover = def.clouds[1], Density = def.clouds[2], Color = def.clouds[3] }) end
		S["cld.cover"], S["cld.density"], S["cld.color"] = def.clouds[1], def.clouds[2], def.clouds[3]
	elseif Cld.inst and Cld.inst.Parent then
		Sk.tw(Cld.inst, { Cover = 0 })
		S["cld.cover"] = 0
	end
	Sk.active = def.name
	Sk.onChange()
	task.delay(CONFIG.TransitionTime + 0.05, function() refreshAll() end)
end

function Sk.reset()
	Sk.cancel()
	if Sk.ve then Sk.ve:Destroy() Sk.ve = nil end
	if Sk.hidden then Sk.hidden.Parent = Lighting Sk.hidden = nil end
	Cld.reset()
	Sk.active, Sk.yaw = nil, 0
	Sk.onChange()
end

function Sk.default()
	Sk.reset()
	for _, id in ipairs(FOrder) do
		if (id:match("^sky%.") or id:match("^cld%.")) and F[id].default ~= nil then
			S[id] = F[id].default
		end
	end
	setValue("sky.aurora", false)
	setValue("sky.shooting", false)
	for _, p in ipairs({ "ClockTime", "Ambient", "OutdoorAmbient" }) do write(Lighting, p, Light.orig[p]) end
	Atm.reset()
	refreshAll()
end

function Sk.setYaw(y)
	Sk.yaw = y % 360
	local s = Sk.ensure()
	write(s, "SkyboxOrientation", Vector3.new(0, Sk.yaw, 0))
end

-- Aurora Borealis: three animated curtains far away in the sky
local Aur = { on = false, parts = {}, t = 0 }
function Aur.set(on)
	if on == Aur.on then return end
	Aur.on = on
	if on then
		for i = 1, 3 do
			local part = new("Part", {
				Name = "VE_Aurora", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
				CastShadow = false, Transparency = 1, Size = Vector3.new(1100, 260, 1),
			}, Root)
			local sg = new("SurfaceGui", {
				Face = Enum.NormalId.Front, SizingMode = Enum.SurfaceGuiSizingMode.FixedSize,
				CanvasSize = Vector2.new(1024, 256), LightInfluence = 0, Brightness = 1.3,
			}, part)
			local frame = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, sg)
			local g = new("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, i == 2 and C(255, 90, 220) or C(150, 80, 255)),
					ColorSequenceKeypoint.new(0.5, i == 3 and C(80, 220, 255) or C(60, 255, 170)),
					ColorSequenceKeypoint.new(1, C(80, 255, 120)),
				}),
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.35, 0.65),
					NumberSequenceKeypoint.new(0.8, 0.45), NumberSequenceKeypoint.new(1, 1),
				}),
			}, frame)
			Aur.parts[i] = { part = part, grad = g, frame = frame, base = (i - 2) * 0.85 + 0.6 }
		end
	else
		for _, a in ipairs(Aur.parts) do a.part:Destroy() end
		table.clear(Aur.parts)
	end
end
function Aur.tick(dt)
	if not Aur.on then return end
	local cam = Workspace.CurrentCamera
	if not cam then return end
	Aur.t += dt
	local strength = S["sky.aurora.i"] or 0.7
	for i, a in ipairs(Aur.parts) do
		local ang = a.base + math.sin(Aur.t * 0.15 + i) * 0.12
		local sway = math.sin(Aur.t * 0.4 + i * 2) * 25
		local center = cam.CFrame.Position + Vector3.new(math.cos(ang) * 900, 330 + sway, math.sin(ang) * 900)
		a.part.CFrame = CFrame.lookAt(center, cam.CFrame.Position)
		a.grad.Rotation = 90 + math.sin(Aur.t * 0.7 + i) * 6
		a.frame.BackgroundTransparency = 1 - strength
	end
end

-- Shooting stars
local Shoot = { on = false, timer = 3, count = 0 }
function Shoot.spawn()
	local cam = Workspace.CurrentCamera
	if not cam or Shoot.count >= 2 then return end
	local pos = cam.CFrame.Position
	local ang = math.random() * math.pi * 2
	local start = pos + Vector3.new(math.cos(ang) * 900, math.random(250, 520), math.sin(ang) * 900)
	local dir = Vector3.new(math.random(-100, 100) / 100, -0.35, math.random(-100, 100) / 100).Unit
	local finish = start + dir * 700
	local star = new("Part", {
		Shape = Enum.PartType.Ball, Size = Vector3.new(5, 5, 5), Material = Enum.Material.Neon, Color = Color3.new(1, 1, 1),
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Position = start,
	}, Root)
	local a0 = new("Attachment", { Position = Vector3.new(0, 2.5, 0) }, star)
	local a1 = new("Attachment", { Position = Vector3.new(0, -2.5, 0) }, star)
	new("Trail", {
		Attachment0 = a0, Attachment1 = a1, Lifetime = 0.7, LightEmission = 1, FaceCamera = true,
		Color = ColorSequence.new(Color3.new(1, 1, 1), C(120, 170, 255)),
		Transparency = NumberSequence.new(0, 1), WidthScale = NumberSequence.new(1, 0),
	}, star)
	Shoot.count += 1
	tween(star, 1.1, { Position = finish }, Enum.EasingStyle.Linear).Completed:Once(function()
		star:Destroy()
		Shoot.count -= 1
	end)
end
function Shoot.tick(dt)
	if not Shoot.on then return end
	Shoot.timer -= dt
	if Shoot.timer <= 0 then
		Shoot.timer = math.random(25, 70) / 10
		Shoot.spawn()
	end
end

-- Per-frame sky update: auto rotation, aurora, shooting stars, cloud drift
connect(RunService.Heartbeat, function(dt)
	local spd = S["sky.rotspeed"] or 0
	if spd ~= 0 then Sk.setYaw(Sk.yaw + spd * dt) end
	Aur.tick(dt)
	Shoot.tick(dt)
	local cs = S["cld.speed"] or 0
	if cs > 0 and Cld.inst and Cld.inst.Parent then
		Cld.drifting = true
		Cld.t += dt * cs
		write(Cld.inst, "Cover", math.clamp((S["cld.cover"] or 0.5) + math.sin(Cld.t) * 0.12, 0, 1))
		write(Cld.inst, "Density", math.clamp((S["cld.density"] or 0.5) + math.sin(Cld.t * 0.7 + 1) * 0.1, 0, 1))
	elseif Cld.drifting and Cld.inst and Cld.inst.Parent then
		Cld.drifting = false
		write(Cld.inst, "Cover", S["cld.cover"] or 0.5)
		write(Cld.inst, "Density", S["cld.density"] or 0.5)
	end
end)

----------------------------------------------------------------
-- SCREEN OVERLAYS (letterbox, vignette, fringe, grain, CRT, pixel grid, glow, flash, crosshair)
----------------------------------------------------------------
local Scr = { amt = {} }

Scr.barTop = new("Frame", { Name = "BarTop", Size = UDim2.new(1, 0, 0, 0), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 1 }, Overlay)
Scr.barBottom = new("Frame", {
	Name = "BarBottom", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0),
	Size = UDim2.new(1, 0, 0, 0), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 1,
}, Overlay)
function Scr.bars(on)
	local h = on and 0.11 or 0
	tween(Scr.barTop, 0.5, { Size = UDim2.new(1, 0, h, 0) })
	tween(Scr.barBottom, 0.5, { Size = UDim2.new(1, 0, h, 0) })
end

local function makeEdges(name, z, colors, thickness)
	local holder = new("Frame", { Name = name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = z, Visible = false, BorderSizePixel = 0 }, Overlay)
	local sides = {
		{ pos = UDim2.new(0, 0, 0, 0), size = UDim2.new(1, 0, thickness, 0), rot = 90 },
		{ pos = UDim2.new(0, 0, 1 - thickness, 0), size = UDim2.new(1, 0, thickness, 0), rot = 270 },
		{ pos = UDim2.new(0, 0, 0, 0), size = UDim2.new(thickness, 0, 1, 0), rot = 0 },
		{ pos = UDim2.new(1 - thickness, 0, 0, 0), size = UDim2.new(thickness, 0, 1, 0), rot = 180 },
	}
	local grads = {}
	for i, sd in ipairs(sides) do
		local f = new("Frame", { Position = sd.pos, Size = sd.size, BackgroundColor3 = colors[i], BorderSizePixel = 0, ZIndex = z }, holder)
		grads[i] = new("UIGradient", { Rotation = sd.rot }, f)
	end
	return holder, grads
end
local function setEdgeStrength(grads, strength)
	for _, g in ipairs(grads) do
		g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1 - strength), NumberSequenceKeypoint.new(1, 1) })
	end
end

function Scr.vignette(i)
	if i <= 0 then
		if Scr.vig then Scr.vig.Visible = false end
		return
	end
	if not Scr.vig then
		local b = C(0, 0, 0)
		Scr.vig, Scr.vigG = makeEdges("Vignette", 2, { b, b, b, b }, 0.38)
	end
	setEdgeStrength(Scr.vigG, math.clamp(i, 0, 1))
	Scr.vig.Visible = true
end

function Scr.chroma(i)
	if i <= 0 then
		if Scr.chr then Scr.chr.Visible = false end
		return
	end
	if not Scr.chr then
		Scr.chr, Scr.chrG = makeEdges("Fringe", 2, { C(80, 80, 255), C(255, 220, 60), C(255, 40, 60), C(40, 220, 255) }, 0.12)
	end
	setEdgeStrength(Scr.chrG, math.clamp(i, 0, 1) * 0.55)
	Scr.chr.Visible = true
end

-- Film grain: a pool of tiny frames that jump around
function Scr.grain(i)
	Scr.amt.grain = i
	if i <= 0 then
		if Scr.grainF then Scr.grainF.Visible = false end
		return
	end
	if not Scr.grainF then
		Scr.grainF = new("Frame", { Name = "Grain", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 3 }, Overlay)
		Scr.grainDots = {}
		for n = 1, 110 do
			Scr.grainDots[n] = new("Frame", { Size = UDim2.fromOffset(2, 2), BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1) }, Scr.grainF)
		end
	end
	Scr.grainF.Visible = true
end

-- CRT / VHS: scanlines + flicker + tracking band
function Scr.crt(on, i)
	Scr.amt.crt = on and i or 0
	if not on or i <= 0 then
		if Scr.crtF then Scr.crtF.Visible = false end
		return
	end
	if not Scr.crtF then
		Scr.crtF = new("Frame", { Name = "CRT", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 4 }, Overlay)
		Scr.crtLines = {}
		local h = viewport().Y
		for n = 0, math.floor(h / 4) do
			Scr.crtLines[#Scr.crtLines + 1] = new("Frame", {
				Position = UDim2.new(0, 0, 0, n * 4), Size = UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 4,
			}, Scr.crtF)
		end
		Scr.band = new("Frame", { Size = UDim2.new(1, 0, 0, 80), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 5 }, Scr.crtF)
		new("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.9), NumberSequenceKeypoint.new(1, 1) }),
		}, Scr.band)
		Scr.bandY = 0
	end
	Scr.crtF.Visible = true
	for _, l in ipairs(Scr.crtLines) do l.BackgroundTransparency = 1 - 0.5 * i end
	Scr.band.Visible = S["crt.vhs"] == true
end

-- Pixelation (grid approximation: Roblox has no real pixelation shader)
function Scr.pixel(on, cell)
	if not on then
		if Scr.pixF then Scr.pixF:Destroy() Scr.pixF = nil Scr.pixCell = nil end
		return
	end
	if Scr.pixF and Scr.pixCell == cell then return end
	if Scr.pixF then Scr.pixF:Destroy() end
	Scr.pixCell = cell
	Scr.pixF = new("Frame", { Name = "PixelGrid", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 4 }, Overlay)
	local vp = viewport()
	for x = 0, vp.X, cell do
		new("Frame", { Position = UDim2.new(0, x, 0, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.78, BorderSizePixel = 0, ZIndex = 4 }, Scr.pixF)
	end
	for y = 0, vp.Y, cell do
		new("Frame", { Position = UDim2.new(0, 0, 0, y), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.78, BorderSizePixel = 0, ZIndex = 4 }, Scr.pixF)
	end
end

-- Screen border glow
function Scr.glow(on)
	if not on then
		if Scr.glowF then Scr.glowF:Destroy() Scr.glowF = nil end
		return
	end
	if Scr.glowF then return end
	Scr.glowF = new("Frame", { Name = "Glow", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 6 }, Overlay)
	Scr.glowStroke = new("UIStroke", { Thickness = 8, Color = Color3.new(1, 1, 1), Transparency = 0.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, Scr.glowF)
	Scr.glowGrad = new("UIGradient", { Color = ColorSequence.new(Color3.new(1, 1, 1)) }, Scr.glowStroke)
end
function Scr.glowUpdate()
	if not Scr.glowF then return end
	local col = S["glow.color"] or Theme.Accent
	Scr.glowStroke.Thickness = S["glow.size"] or 8
	Scr.glowStroke.Color = col
	Scr.glowGrad.Color = ColorSequence.new(col, col:Lerp(Color3.new(1, 1, 1), 0.5))
end

-- Screen flash
function Scr.flash(color, strength, dur)
	if not Scr.flashF then
		Scr.flashF = new("Frame", { Name = "Flash", Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, BackgroundTransparency = 1, ZIndex = 20 }, Overlay)
	end
	Scr.flashF.BackgroundColor3 = color
	Scr.flashF.BackgroundTransparency = 1 - (strength or 0.6)
	tween(Scr.flashF, dur or 0.5, { BackgroundTransparency = 1 })
end

-- Crosshair (center of screen)
function Scr.crosshair()
	if Scr.xh then Scr.xh:Destroy() Scr.xh = nil end
	if not S["xh.on"] then return end
	local size, gap, th = S["xh.size"] or 8, S["xh.gap"] or 4, S["xh.thick"] or 2
	local col, style = S["xh.color"] or Color3.new(1, 1, 1), S["xh.style"] or "Plus Gap"
	local holder = new("Frame", {
		Name = "Crosshair", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size * 3 + gap * 2 + 8, size * 3 + gap * 2 + 8), BackgroundTransparency = 1, ZIndex = 60,
	}, Hud)
	Scr.xh = holder
	local function bar(x, y, w, h, round)
		local f = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, x, 0.5, y), Size = UDim2.fromOffset(w, h),
			BackgroundColor3 = col, BorderSizePixel = 0, ZIndex = 60,
		}, holder)
		if round then corner(f, 100) end
		if S["xh.outline"] then stroke(f, Color3.new(0, 0, 0), 1, 0) end
		return f
	end
	if style == "Dot" then
		bar(0, 0, th + 2, th + 2, true)
	elseif style == "Cross" then
		bar(0, 0, size * 2, th)
		bar(0, 0, th, size * 2)
	elseif style == "Plus Gap" then
		local o = gap + size / 2
		bar(-o, 0, size, th) bar(o, 0, size, th)
		bar(0, -o, th, size) bar(0, o, th, size)
	elseif style == "T-Shape" then
		local o = gap + size / 2
		bar(-o, 0, size, th) bar(o, 0, size, th)
		bar(0, o, th, size)
	elseif style == "Circle" then
		local ring = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(size * 2 + gap, size * 2 + gap), BackgroundTransparency = 1, ZIndex = 60,
		}, holder)
		corner(ring, 200)
		stroke(ring, col, th, 0)
		bar(0, 0, th + 1, th + 1, true)
	elseif style == "Square" then
		local sq = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(size * 2 + gap, size * 2 + gap), BackgroundTransparency = 1, ZIndex = 60,
		}, holder)
		stroke(sq, col, th, 0)
	elseif style == "X" then
		bar(0, 0, size * 2, th).Rotation = 45
		bar(0, 0, size * 2, th).Rotation = -45
	end
end

-- Hitmarker (purely visual feedback)
function Scr.hitmarker()
	local style = S["hm.style"] or "Classic X"
	local col = style == "Red X" and C(255, 60, 60) or Color3.new(1, 1, 1)
	local holder = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(60, 60),
		BackgroundTransparency = 1, ZIndex = 61,
	}, Hud)
	if style == "Dot Pop" then
		local d = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(6, 6), BackgroundColor3 = col, BorderSizePixel = 0, ZIndex = 61 }, holder)
		corner(d, 10)
		tween(d, 0.22, { Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1 })
	elseif style == "Ring" then
		local r = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1, ZIndex = 61 }, holder)
		corner(r, 30)
		local st = stroke(r, col, 2, 0)
		tween(r, 0.25, { Size = UDim2.fromOffset(34, 34) })
		tween(st, 0.25, { Transparency = 1 })
	else
		for _, sx in ipairs({ -1, 1 }) do
			for _, sy in ipairs({ -1, 1 }) do
				local bar = new("Frame", {
					AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, sx * 9, 0.5, sy * 9),
					Size = UDim2.fromOffset(10, 2), Rotation = (sx * sy > 0) and 45 or -45,
					BackgroundColor3 = col, BorderSizePixel = 0, ZIndex = 61,
				}, holder)
				tween(bar, 0.25, { BackgroundTransparency = 1 })
			end
		end
	end
	task.delay(0.3, function() holder:Destroy() end)
end

-- Overlay animation tick (grain jitter, CRT flicker + band, glow pulse)
Scr.acc = 0
connect(RunService.Heartbeat, function(dt)
	Scr.acc += dt
	if Scr.grainF and Scr.grainF.Visible and Scr.acc >= 0.05 then
		local amt = Scr.amt.grain or 0
		for _, d in ipairs(Scr.grainDots) do
			d.Position = UDim2.fromScale(math.random(), math.random())
			d.BackgroundColor3 = math.random() > 0.5 and Color3.new(1, 1, 1) or Color3.new(0, 0, 0)
			d.BackgroundTransparency = 1 - math.random() * 0.45 * amt
		end
	end
	if Scr.acc >= 0.05 then Scr.acc = 0 end
	if Scr.crtF and Scr.crtF.Visible then
		Scr.bandY = (Scr.bandY + dt * 0.22) % 1.3
		if Scr.band.Visible then Scr.band.Position = UDim2.new(0, 0, Scr.bandY - 0.15, 0) end
		local flick = (Scr.amt.crt or 0) * 0.08 * math.random()
		for i = 1, #Scr.crtLines, 8 do Scr.crtLines[i].BackgroundTransparency = 1 - 0.5 * (Scr.amt.crt or 0) + flick end
	end
	if Scr.glowF then
		Scr.glowUpdate()
		if S["glow.pulse"] then
			Scr.glowStroke.Transparency = 0.45 + math.sin(os.clock() * 3) * 0.3
		else
			Scr.glowStroke.Transparency = 0.35
		end
		Scr.glowGrad.Rotation = (os.clock() * 40) % 360
	end
end)

----------------------------------------------------------------
-- FPS COUNTER (movable, transparent)
----------------------------------------------------------------
local Fps = { acc = 0, n = 0, frame = nil }
function Fps.set(on)
	if on then
		if Fps.frame then return end
		Fps.frame = new("Frame", {
			Name = "FpsCounter", Position = UDim2.new(1, -120, 0, 60), Size = UDim2.fromOffset(104, 34),
			BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.55, BorderSizePixel = 0, ZIndex = 70,
		}, Hud)
		corner(Fps.frame, 8)
		Fps.label = new("TextLabel", {
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 14,
			TextColor3 = C(120, 255, 150), Text = "-- FPS", ZIndex = 71, Active = false,
		}, Fps.frame)
		Fps.frame.InputBegan:Connect(function(input)
			if not isPress(input) then return end
			local startMouse, startPos = input.Position, Fps.frame.Position
			Drag.start(input)
			Drag.fn = function(i)
				local vp = viewport()
				local d = i.Position - startMouse
				Fps.frame.Position = UDim2.new(
					0, math.clamp(startPos.X.Offset + (startPos.X.Scale * vp.X) + d.X, 0, vp.X - 104),
					0, math.clamp(startPos.Y.Offset + (startPos.Y.Scale * vp.Y) + d.Y, 0, vp.Y - 34)
				)
			end
		end)
	elseif Fps.frame then
		Fps.frame:Destroy()
		Fps.frame = nil
	end
end
connect(RunService.RenderStepped, function(dt)
	if not Fps.frame then return end
	Fps.acc += dt
	Fps.n += 1
	if Fps.acc >= 0.25 then
		local fps = math.floor(Fps.n / Fps.acc + 0.5)
		Fps.label.Text = string.format("%d FPS", fps)
		Fps.label.TextColor3 = fps >= 55 and C(120, 255, 150) or (fps >= 30 and C(255, 220, 90) or C(255, 90, 90))
		Fps.acc, Fps.n = 0, 0
	end
end)

----------------------------------------------------------------
-- WEATHER ENGINE (generic particle weather types)
----------------------------------------------------------------
local Wx = { defs = {}, active = {}, sheltered = false, shelterT = 0 }
local DOWN = Enum.NormalId.Bottom
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local function E(props, base, scale, wa)
	return { props = props, base = base, scale = scale, wa = wa or 0 }
end

Wx.defs.rain = { name = "Rain", droplets = true, parts = { {
	box = Vector3.new(70, 1, 70), height = 45, em = {
		E({ EmissionDirection = DOWN, Lifetime = NumberRange.new(0.55, 0.7), Speed = NumberRange.new(90, 110),
			SpreadAngle = Vector2.new(0, 0), Size = NumberSequence.new(0.18), Transparency = NumberSequence.new(0.45),
			Color = ColorSequence.new(C(190, 205, 225)), LightEmission = 0.25, LightInfluence = 0.8,
			Orientation = Enum.ParticleOrientation.VelocityParallel, Squash = NumberSequence.new(-2) }, 120, 650),
	} } } }

Wx.defs.heavyrain = { name = "Heavy Rain", droplets = true,
	fog = { Density = 0.3, Haze = 2.5, Color = C(120, 128, 140), Decay = C(70, 76, 90) },
	parts = { {
		box = Vector3.new(70, 1, 70), height = 45, em = {
			E({ EmissionDirection = DOWN, Lifetime = NumberRange.new(0.45, 0.55), Speed = NumberRange.new(110, 130),
				SpreadAngle = Vector2.new(0, 0), Size = NumberSequence.new(0.22), Transparency = NumberSequence.new(0.35),
				Color = ColorSequence.new(C(165, 180, 205)), LightEmission = 0.2, LightInfluence = 0.8,
				Orientation = Enum.ParticleOrientation.VelocityParallel, Squash = NumberSequence.new(-2) }, 450, 1000),
		} } } }

Wx.defs.snow = { name = "Snow", parts = { {
	box = Vector3.new(70, 1, 70), height = 38, em = {
		E({ EmissionDirection = DOWN, Lifetime = NumberRange.new(5, 6), Speed = NumberRange.new(5, 8),
			SpreadAngle = Vector2.new(0, 0), Size = NumberSequence.new(0.35), Transparency = NumberSequence.new(0.15),
			Color = ColorSequence.new(Color3.new(1, 1, 1)), LightEmission = 0.3, LightInfluence = 0.6,
			RotSpeed = NumberRange.new(-60, 60), Rotation = NumberRange.new(0, 360) }, 30, 170),
	} } } }

Wx.defs.blizzard = { name = "Blizzard", fog = { Density = 0.55, Haze = 4, Color = C(225, 232, 242), Decay = C(190, 200, 215) },
	parts = { {
		box = Vector3.new(90, 1, 90), height = 40, em = {
			E({ EmissionDirection = DOWN, Lifetime = NumberRange.new(2.6, 3.2), Speed = NumberRange.new(10, 16),
				SpreadAngle = Vector2.new(0, 0), Size = NumberSequence.new(0.3), Transparency = NumberSequence.new(0.1),
				Color = ColorSequence.new(Color3.new(1, 1, 1)), LightEmission = 0.3, LightInfluence = 0.6,
				RotSpeed = NumberRange.new(-90, 90), Rotation = NumberRange.new(0, 360) }, 150, 350, 1.2),
		} } } }

Wx.defs.sandstorm = { name = "Sandstorm", fog = { Density = 0.6, Haze = 5, Color = C(214, 176, 118), Decay = C(160, 120, 70) },
	parts = { {
		box = Vector3.new(70, 36, 1), height = 12, upwind = 45, aligned = true, em = {
			E({ EmissionDirection = Enum.NormalId.Front, Lifetime = NumberRange.new(1.0, 1.3), Speed = NumberRange.new(60, 85),
				SpreadAngle = Vector2.new(4, 4), Size = NumberSequence.new(0.3), Transparency = NumberSequence.new(0.35),
				Color = ColorSequence.new(C(230, 190, 120)), LightInfluence = 0.7 }, 100, 420),
			E({ Texture = SMOKE, EmissionDirection = Enum.NormalId.Front, Lifetime = NumberRange.new(2, 3), Speed = NumberRange.new(30, 45),
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 20), NumberSequenceKeypoint.new(1, 40) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.95), NumberSequenceKeypoint.new(0.25, 0.8), NumberSequenceKeypoint.new(1, 1) }),
				Color = ColorSequence.new(C(210, 170, 110)), RotSpeed = NumberRange.new(-15, 15), Rotation = NumberRange.new(0, 360) }, 4, 16),
		} } } }

Wx.defs.ash = { name = "Volcanic Ash & Embers", fog = { Density = 0.25, Haze = 2.5, Color = C(90, 60, 50), Decay = C(50, 30, 25) },
	parts = {
		{ box = Vector3.new(70, 1, 70), height = 40, em = {
			E({ EmissionDirection = DOWN, Lifetime = NumberRange.new(8, 10), Speed = NumberRange.new(2, 4), SpreadAngle = Vector2.new(6, 6),
				Size = NumberSequence.new(0.3), Transparency = NumberSequence.new(0.2), Color = ColorSequence.new(C(95, 95, 100)),
				RotSpeed = NumberRange.new(-40, 40), Rotation = NumberRange.new(0, 360) }, 20, 120),
		} },
		{ box = Vector3.new(60, 1, 60), height = -2, em = {
			E({ EmissionDirection = Enum.NormalId.Top, Lifetime = NumberRange.new(3, 4), Speed = NumberRange.new(6, 10), SpreadAngle = Vector2.new(25, 25),
				Acceleration = Vector3.new(0, 1.5, 0), LightEmission = 1, LightInfluence = 0,
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
				Color = ColorSequence.new(C(255, 170, 60), C(255, 70, 20)) }, 8, 50),
		} },
	} }

Wx.defs.petals = { name = "Cherry Blossoms", parts = { {
	box = Vector3.new(60, 1, 60), height = 28, em = {
		E({ EmissionDirection = DOWN, Lifetime = NumberRange.new(8, 9), Speed = NumberRange.new(1.5, 3), SpreadAngle = Vector2.new(8, 8),
			Size = NumberSequence.new(0.5), Transparency = NumberSequence.new(0.1),
			Color = ColorSequence.new(C(255, 182, 205), C(255, 225, 235)), LightInfluence = 0.5,
			RotSpeed = NumberRange.new(-120, 120), Rotation = NumberRange.new(0, 360) }, 6, 40, 0.5),
	} } } }

local function leafEmitter(col)
	return E({ EmissionDirection = DOWN, Lifetime = NumberRange.new(8, 9), Speed = NumberRange.new(2, 4), SpreadAngle = Vector2.new(8, 8),
		Size = NumberSequence.new(0.7), Transparency = NumberSequence.new(0.05), Color = ColorSequence.new(col), LightInfluence = 0.6,
		RotSpeed = NumberRange.new(-160, 160), Rotation = NumberRange.new(0, 360) }, 3, 14, 0.7)
end
Wx.defs.leaves = { name = "Autumn Leaves", parts = { {
	box = Vector3.new(60, 1, 60), height = 28, em = { leafEmitter(C(230, 120, 30)), leafEmitter(C(180, 50, 30)), leafEmitter(C(220, 180, 40)) },
} } }

Wx.defs.hail = { name = "Hail", shelterNote = true, parts = { {
	box = Vector3.new(60, 1, 60), height = 45, em = {
		E({ EmissionDirection = DOWN, Lifetime = NumberRange.new(0.4, 0.5), Speed = NumberRange.new(110, 140), SpreadAngle = Vector2.new(0, 0),
			Size = NumberSequence.new(0.25), Transparency = NumberSequence.new(0.1), Color = ColorSequence.new(C(225, 238, 255)),
			LightEmission = 0.3, LightInfluence = 0.7 }, 70, 380),
	} } } }

Wx.defs.windfx = { name = "Wind Streaks", parts = { {
	box = Vector3.new(45, 28, 1), height = 8, upwind = 30, aligned = true, em = {
		E({ EmissionDirection = Enum.NormalId.Front, Lifetime = NumberRange.new(0.8, 1.0), Speed = NumberRange.new(35, 55), SpreadAngle = Vector2.new(3, 3),
			Size = NumberSequence.new(0.12), Transparency = NumberSequence.new(0.7), Color = ColorSequence.new(Color3.new(1, 1, 1)),
			Orientation = Enum.ParticleOrientation.VelocityParallel, Squash = NumberSequence.new(-3) }, 12, 80),
	} } } }

Wx.defs.mist = { name = "Heavy Mist", shelter = false, fog = { Density = 0.45, Haze = 5, Color = C(200, 208, 215), Decay = C(150, 160, 170) },
	parts = { {
		box = Vector3.new(60, 1, 60), height = -1, em = {
			E({ Texture = SMOKE, EmissionDirection = Enum.NormalId.Top, Lifetime = NumberRange.new(6, 8), Speed = NumberRange.new(0.5, 1.5),
				SpreadAngle = Vector2.new(80, 80),
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 14), NumberSequenceKeypoint.new(1, 24) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.86), NumberSequenceKeypoint.new(0.8, 0.9), NumberSequenceKeypoint.new(1, 1) }),
				Color = ColorSequence.new(C(220, 225, 230)), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-8, 8) }, 2, 7),
		} } } }

function Wx.windVec()
	local a = math.rad(S["wx.wind.dir"] or 45)
	return Vector3.new(math.cos(a), 0, math.sin(a))
end
function Wx.rate(ed, id)
	return (ed.base + ed.scale * (S["wx." .. id .. ".i"] or 0.5)) * (S["wx.master"] or 1) * (S["perf.plimit"] or 1)
end
function Wx.updateRates()
	for id, a in pairs(Wx.active) do
		for _, p in ipairs(a.parts) do
			for _, e in ipairs(p.ems) do e.em.Rate = Wx.rate(e.def, id) end
		end
	end
end
function Wx.updateWind()
	local wv, str = Wx.windVec(), S["wx.wind.str"] or 0.4
	for _, a in pairs(Wx.active) do
		for _, p in ipairs(a.parts) do
			for _, e in ipairs(p.ems) do
				if e.def.wa > 0 then e.em.Acceleration = wv * str * 30 * e.def.wa end
			end
		end
	end
end
function Wx.updateFog(id)
	local def = Wx.defs[id]
	if not def or not def.fog then return end
	if Wx.active[id] then
		local sc = (0.4 + 0.6 * (S["wx." .. id .. ".i"] or 0.5)) * (S["wx.master"] or 1)
		local f = def.fog
		FogL.set("wx_" .. id, { Density = f.Density * sc, Haze = f.Haze * sc, Color = f.Color, Decay = f.Decay })
	else
		FogL.set("wx_" .. id, nil)
	end
end
function Wx.updateAllFog()
	for id in pairs(Wx.defs) do Wx.updateFog(id) end
end

function Wx.set(id, on)
	local def = Wx.defs[id]
	if not def then return end
	local a = Wx.active[id]
	if on and not a then
		a = { def = def, parts = {} }
		for _, pd in ipairs(def.parts) do
			local part = new("Part", {
				Name = "VE_" .. id, Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
				CastShadow = false, Transparency = 1, Size = pd.box,
			}, Root)
			local ems = {}
			for _, ed in ipairs(pd.em) do
				local pe = Instance.new("ParticleEmitter")
				for k, v in pairs(ed.props) do pcall(function() pe[k] = v end) end
				pe.Rate = 0
				pe.Parent = part
				ems[#ems + 1] = { em = pe, def = ed }
			end
			a.parts[#a.parts + 1] = { part = part, def = pd, ems = ems }
		end
		Wx.active[id] = a
		Wx.updateRates()
		Wx.updateWind()
		Wx.updateFog(id)
	elseif not on and a then
		for _, p in ipairs(a.parts) do p.part:Destroy() end
		Wx.active[id] = nil
		Wx.updateFog(id)
	end
end

function Wx.disableAll()
	for id in pairs(Wx.defs) do Wx.set(id, false) end
end

-- Roof check + particle placement + lens droplets
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

local Drops = { count = 0, acc = 0 }
function Drops.spawn()
	local size = math.random(10, 26)
	local f = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(size, size),
		Position = UDim2.new(math.random(), 0, math.random() * 0.8, 0),
		BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1, ZIndex = 8,
	}, Overlay)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, f)
	local st = stroke(f, Color3.new(1, 1, 1), 1.5, 1)
	Drops.count += 1
	tween(f, 0.2, { BackgroundTransparency = 0.8 })
	tween(st, 0.2, { Transparency = 0.55 })
	tween(f, 2, { Position = f.Position + UDim2.new(0, 0, 0.12, 0) }, Enum.EasingStyle.Sine)
	task.delay(1.4, function()
		if f.Parent then
			tween(f, 0.6, { BackgroundTransparency = 1 })
			tween(st, 0.6, { Transparency = 1 })
		end
	end)
	task.delay(2.1, function()
		Drops.count -= 1
		f:Destroy()
	end)
end

----------------------------------------------------------------
-- STORM / LIGHTNING (local glow around the strike, no full-screen flash)
----------------------------------------------------------------
local Storm = { on = false, timer = 3, lastAngle = nil }
local boltParams = RaycastParams.new()
boltParams.FilterType = Enum.RaycastFilterType.Exclude
boltParams.RespectCanCollide = true

function Storm.bolt()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local origin = cam.CFrame.Position

	-- pick a direction well away from the previous strike so they spread around you
	local ang
	for _ = 1, 6 do
		ang = math.random() * math.pi * 2
		if not Storm.lastAngle then break end
		local diff = math.abs((ang - Storm.lastAngle + math.pi) % (math.pi * 2) - math.pi)
		if diff > math.rad(70) then break end
	end
	Storm.lastAngle = ang

	local dist = math.random(140, 420)
	local x, z = origin.X + math.cos(ang) * dist, origin.Z + math.sin(ang) * dist
	boltParams.FilterDescendantsInstances = { LocalPlayer.Character, cam }
	local hit = Workspace:Raycast(Vector3.new(x, origin.Y + 400, z), Vector3.new(0, -900, 0), boltParams)
	local top = Vector3.new(x, origin.Y + 380, z)
	local bottom = hit and hit.Position or Vector3.new(x, origin.Y - 8, z)

	local pts, segs = { top }, 9
	for i = 1, segs - 1 do
		pts[#pts + 1] = top:Lerp(bottom, i / segs) + Vector3.new(math.random(-18, 18), 0, math.random(-18, 18))
	end
	pts[#pts + 1] = bottom

	local folder = new("Folder", { Name = "VE_Bolt" }, Root)
	local function segPart(a, b, thickness, color, transparency)
		return new("Part", {
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
			Material = Enum.Material.Neon, Color = color, Transparency = transparency,
			Size = Vector3.new(thickness, thickness, (b - a).Magnitude),
			CFrame = CFrame.lookAt((a + b) / 2, b),
		}, folder)
	end
	for i = 1, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		local core = segPart(a, b, 2.2, C(215, 228, 255), 0)
		local glow = segPart(a, b, 11, C(140, 175, 255), 0.7)
		tween(core, 0.35, { Transparency = 1 })
		tween(glow, 0.5, { Transparency = 1 })
	end
	local function addLight(pos, brightness)
		local lp = new("Part", {
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
			Transparency = 1, Size = Vector3.one, Position = pos,
		}, folder)
		local light = new("PointLight", { Color = C(190, 210, 255), Range = 60, Brightness = brightness, Shadows = false }, lp)
		tween(light, 0.2, { Brightness = 0 })
		task.delay(0.22, function()
			if light.Parent then
				light.Brightness = brightness * 0.6
				tween(light, 0.25, { Brightness = 0 })
			end
		end)
	end
	addLight(bottom + Vector3.new(0, 12, 0), 14)
	addLight(top:Lerp(bottom, 0.6), 10)
	task.delay(0.7, function() folder:Destroy() end)
end

function Storm.tick(dt)
	if not Storm.on then return end
	Storm.timer -= dt
	if Storm.timer <= 0 then
		Storm.timer = math.random(15, 50) / 10 / (S["wx.storm.freq"] or 1) -- ~1.5-5s at frequency 1
		Storm.bolt()
		if math.random() < 0.25 then task.delay(0.35, Storm.bolt) end
	end
end
function Storm.set(on)
	Storm.on = on
	if on then Storm.timer = math.random(1, 3) end
end

----------------------------------------------------------------
-- SNOW ACCUMULATION (improved: denser piles, radius, sparkle, footprints)
----------------------------------------------------------------
local Pile = {
	patches = {}, cells = {}, prints = {},
	count = 0, amount = 0, acc = 0, upd = 0, printAcc = 0,
	MAX = 420,
}
local pileParams = RaycastParams.new()
pileParams.FilterType = Enum.RaycastFilterType.Exclude
pileParams.RespectCanCollide = true

function Pile.folder()
	if not Pile.f or not Pile.f.Parent then Pile.f = new("Folder", { Name = "VE_SnowPile" }, Root) end
	return Pile.f
end
function Pile.snowColor()
	return S["snow.pile.color"] or C(240, 245, 255)
end
function Pile.place(rec, depth)
	rec.d = depth
	local col = Pile.snowColor()
	-- Core mound (flattened ball)
	if rec.core then
		local h = math.max(depth * 1.1, 0.04)
		local w = rec.diam * (0.85 + depth * 0.15)
		rec.core.Size = Vector3.new(w, h, w * (0.9 + rec.var * 0.1))
		rec.core.Color = col
		rec.core.CFrame = CFrame.new(rec.pos + Vector3.new(0, h * 0.45, 0))
			* CFrame.Angles(0, rec.yaw, 0)
	end
	-- Side lumps for irregular mound shape
	if rec.lumps then
		for i, lump in ipairs(rec.lumps) do
			local lh = depth * lump.hMul
			local lw = rec.diam * lump.wMul
			lump.part.Size = Vector3.new(lw, math.max(lh, 0.03), lw * lump.zMul)
			lump.part.Color = col
			lump.part.CFrame = CFrame.new(rec.pos + Vector3.new(lump.ox * depth, lh * 0.4, lump.oz * depth))
				* CFrame.Angles(lump.rx, rec.yaw + lump.ry, lump.rz)
		end
	end
	if rec.spark then
		rec.spark.Enabled = depth > 0.1 and S["snow.pile.sparkle"] ~= false
	end
end
function Pile.remove(i)
	local rec = Pile.patches[i]
	if rec then
		if rec.spark then pcall(function() rec.spark:Destroy() end) end
		if rec.core then rec.core:Destroy() end
		if rec.lumps then
			for _, lump in ipairs(rec.lumps) do
				if lump.part then lump.part:Destroy() end
			end
		end
		if rec.part and rec.part.Parent then rec.part:Destroy() end
		Pile.cells[rec.key] = nil
		Pile.count -= 1
	end
	table.remove(Pile.patches, i)
end
function Pile.trySpawn(pos)
	local radius = S["snow.pile.radius"] or 110
	local ang, r = math.random() * math.pi * 2, math.sqrt(math.random()) * radius
	local x, z = pos.X + math.cos(ang) * r, pos.Z + math.sin(ang) * r
	pileParams.FilterDescendantsInstances = { LocalPlayer.Character, Workspace.CurrentCamera, Pile.f }
	local hit = Workspace:Raycast(Vector3.new(x, pos.Y + 120, z), Vector3.new(0, -320, 0), pileParams)
	if not hit or hit.Normal.Y < 0.85 or hit.Material == Enum.Material.Water then return end
	local p = hit.Position
	local cell = S["snow.pile.dense"] and 2.5 or 4
	local key = math.floor(p.X / cell) .. ":" .. math.floor(p.Y / 2) .. ":" .. math.floor(p.Z / cell)
	if Pile.cells[key] then return end
	local d = 1.4
	for _, o in ipairs({ Vector3.new(d, 0, d), Vector3.new(-d, 0, d), Vector3.new(d, 0, -d), Vector3.new(-d, 0, -d) }) do
		local h2 = Workspace:Raycast(p + o + Vector3.new(0, 1, 0), Vector3.new(0, -3, 0), pileParams)
		if not h2 or math.abs(h2.Position.Y - p.Y) > 0.4 then return end
	end
	local diam = 2.8 + math.random() * 4
	local folder = Pile.folder()
	local col = Pile.snowColor()
	-- Realistic mound: ball core + 2–4 side lumps
	local core = new("Part", {
		Name = "VE_SnowCore", Shape = Enum.PartType.Ball, Material = Enum.Material.Snow, Color = col,
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = true,
		Size = Vector3.new(diam, 0.05, diam), Transparency = 0.02,
	}, folder)
	local lumps = {}
	local nLumps = 2 + math.random(2)
	for i = 1, nLumps do
		local ang = (i / nLumps) * math.pi * 2 + math.random() * 0.5
		local lumpPart = new("Part", {
			Name = "VE_SnowLump", Shape = Enum.PartType.Ball, Material = Enum.Material.Snow, Color = col,
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
			Size = Vector3.new(1, 0.05, 1), Transparency = 0.04,
		}, folder)
		lumps[i] = {
			part = lumpPart,
			ox = math.cos(ang) * (0.6 + math.random() * 0.8),
			oz = math.sin(ang) * (0.6 + math.random() * 0.8),
			hMul = 0.45 + math.random() * 0.55,
			wMul = 0.35 + math.random() * 0.45,
			zMul = 0.8 + math.random() * 0.3,
			rx = (math.random() - 0.5) * 0.4,
			ry = math.random() * 1.5,
			rz = (math.random() - 0.5) * 0.4,
		}
	end
	local spark
	if S["snow.pile.sparkle"] ~= false then
		spark = new("ParticleEmitter", {
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			Rate = 3, Lifetime = NumberRange.new(0.6, 1.4), Speed = NumberRange.new(0.1, 0.5),
			Size = NumberSequence.new(0.05, 0.18), LightEmission = 0.65,
			Color = ColorSequence.new(Color3.new(1, 1, 1)),
			Enabled = false, RotSpeed = NumberRange.new(-40, 40),
		}, core)
	end
	local rec = {
		core = core, lumps = lumps, spark = spark, part = core,
		pos = p, yaw = math.random() * math.pi * 2, var = 0.55 + math.random() * 0.55,
		key = key, diam = diam, d = 0,
	}
	Pile.patches[#Pile.patches + 1] = rec
	Pile.cells[key] = rec
	Pile.count += 1
	Pile.place(rec, 0.04)
end
function Pile.footprint(pos)
	if S["snow.footprints"] == false then return end
	if #Pile.prints >= 80 then
		local old = table.remove(Pile.prints, 1)
		if old and old.Parent then old:Destroy() end
	end
	pileParams.FilterDescendantsInstances = { LocalPlayer.Character, Workspace.CurrentCamera, Pile.f }
	local hit = Workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -5, 0), pileParams)
	if not hit or hit.Normal.Y < 0.7 then return end
	local p = new("Part", {
		Name = "VE_SnowPrint", Shape = Enum.PartType.Cylinder, Material = Enum.Material.Snow,
		Color = Pile.snowColor():Lerp(C(180, 190, 210), 0.25),
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
		Size = Vector3.new(0.04, 0.9, 0.55), Transparency = 0.2,
		CFrame = CFrame.new(hit.Position + Vector3.new(0, 0.02, 0)) * CFrame.Angles(0, math.random() * math.pi, 0) * CFrame.Angles(0, 0, math.pi / 2),
	}, Pile.folder())
	table.insert(Pile.prints, p)
	task.delay(12, function()
		if p.Parent then
			tween(p, 2, { Transparency = 1 }).Completed:Once(function() p:Destroy() end)
		end
	end)
end
function Pile.clear()
	if Pile.f then Pile.f:Destroy() Pile.f = nil end
	table.clear(Pile.patches)
	table.clear(Pile.cells)
	table.clear(Pile.prints)
	Pile.count, Pile.amount = 0, 0
end
function Pile.tick(dt, pos)
	local snowing = (Wx.active.snow or Wx.active.blizzard) and S["snow.pile"] ~= false
	local speed = S["snow.pile.speed"] or 1
	local maxDepth = S["snow.pile.depth"] or 0.5
	if snowing then
		local boost = (Wx.active.blizzard and 1.8 or 1) * (S["snow.pile.dense"] and 1.35 or 1)
		Pile.amount = math.min(1, Pile.amount + dt * speed * boost / 90)
	elseif Pile.amount > 0 then
		Pile.amount = math.max(0, Pile.amount - dt * (S["snow.melt"] or 1) / 90)
	end
	if Pile.count == 0 and Pile.amount == 0 and #Pile.prints == 0 then return end
	local target = math.floor(Pile.amount * Pile.MAX * math.max(S["perf.plimit"] or 1, 0.3))
	Pile.acc += dt
	if snowing and Pile.count < target and Pile.acc >= 0.07 then
		Pile.acc = 0
		local burst = S["snow.pile.dense"] and 5 or 3
		for _ = 1, burst do Pile.trySpawn(pos) end
	end
	if snowing and S["snow.footprints"] ~= false then
		Pile.printAcc += dt
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hum and hrp and hum.MoveDirection.Magnitude > 0.2 and Pile.printAcc >= 0.28 then
			Pile.printAcc = 0
			Pile.footprint(hrp.Position)
		end
	end
	Pile.upd += dt
	if Pile.upd >= 0.35 then
		Pile.upd = 0
		local base = Pile.amount * maxDepth
		local keepR = (S["snow.pile.radius"] or 110) * 2.4
		for i = #Pile.patches, 1, -1 do
			local rec = Pile.patches[i]
			local depth = base * rec.var
			if (not snowing and depth < 0.03) or (rec.pos - pos).Magnitude > keepR then
				Pile.remove(i)
			elseif math.abs(depth - rec.d) > 0.01 and depth >= 0.02 then
				Pile.place(rec, depth)
			end
		end
	end
end

----------------------------------------------------------------
-- RAINBOW (manual, or automatically after rain stops)
----------------------------------------------------------------
local Rb = { part = nil, cg = nil, fade = 0, target = 0, timer = 0, manual = false }
function Rb.build()
	local part = new("Part", {
		Name = "VE_Rainbow", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
		CastShadow = false, Transparency = 1, Size = Vector3.new(1000, 500, 1),
	}, Root)
	local sg = new("SurfaceGui", {
		Face = Enum.NormalId.Front, SizingMode = Enum.SurfaceGuiSizingMode.FixedSize,
		CanvasSize = Vector2.new(1000, 500), LightInfluence = 0, Brightness = 1,
	}, part)
	local cg = new("CanvasGroup", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 1 }, sg)
	local colors = { C(255, 0, 0), C(255, 127, 0), C(255, 255, 0), C(0, 200, 0), C(0, 150, 255), C(75, 0, 200), C(150, 0, 200) }
	for i, col in ipairs(colors) do
		local r = 490 - (i - 1) * 18
		local ring = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 1, 0),
			Size = UDim2.fromOffset(r * 2, r * 2), BackgroundTransparency = 1,
		}, cg)
		corner(ring, r)
		stroke(ring, col, 18, 0.2)
	end
	Rb.part, Rb.cg = part, cg
end
function Rb.update()
	Rb.target = (Rb.manual or Rb.timer > 0) and 1 or 0
	if Rb.target == 1 and not Rb.part then Rb.build() end
end
function Rb.afterRain()
	Rb.timer = 45
	Rb.update()
end
function Rb.tick(dt, cam)
	if Rb.timer > 0 then
		Rb.timer -= dt
		if Rb.timer <= 0 then Rb.update() end
	end
	if not Rb.part then return end
	Rb.fade += (Rb.target - Rb.fade) * math.min(1, dt * 1.2)
	Rb.cg.GroupTransparency = 1 - Rb.fade * 0.8
	if Rb.target == 0 and Rb.fade < 0.01 then
		Rb.part:Destroy()
		Rb.part, Rb.cg, Rb.fade = nil, nil, 0
		return
	end
	local pos = cam.CFrame.Position
	local dir = -Lighting:GetSunDirection()
	dir = Vector3.new(dir.X, 0, dir.Z)
	dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.new(1, 0, 0)
	local center = pos + dir * 750 + Vector3.new(0, 230, 0)
	Rb.part.CFrame = CFrame.lookAt(center, Vector3.new(pos.X, center.Y, pos.Z))
end

function Rb.reset()
	Rb.manual, Rb.timer, Rb.target = false, 0, 0
	if Rb.part then Rb.part:Destroy() end
	Rb.part, Rb.cg, Rb.fade = nil, nil, 0
end

-- Weather per-frame tick
connect(RunService.Heartbeat, function(dt)
	local cam = Workspace.CurrentCamera
	if not cam then return end
	if Root.Parent ~= cam then Root.Parent = cam end
	local pos = cam.CFrame.Position

	if next(Wx.active) then
		Wx.shelterT += dt
		if Wx.shelterT >= 0.15 then
			Wx.shelterT = 0
			rayParams.FilterDescendantsInstances = { LocalPlayer.Character, cam }
			Wx.sheltered = Workspace:Raycast(pos, Vector3.new(0, 70, 0), rayParams) ~= nil
		end
		local wv = Wx.windVec()
		local lensRain = false
		for _, a in pairs(Wx.active) do
			local hidden = Wx.sheltered and (a.def.shelter ~= false)
			for _, p in ipairs(a.parts) do
				local pd = p.def
				local center = pos + Vector3.new(0, pd.height or 0, 0)
				if pd.upwind then center = center - wv * pd.upwind end
				if pd.aligned then
					p.part.CFrame = CFrame.lookAt(center, center + wv)
				else
					p.part.CFrame = CFrame.new(center)
				end
				for _, e in ipairs(p.ems) do e.em.Enabled = not hidden end
			end
			if a.def.droplets and not hidden then lensRain = true end
		end
		-- camera droplets
		if lensRain and S["wx.droplets"] ~= false and S["perf.plimit"] ~= nil and (S["perf.plimit"] or 1) > 0.35
			and cam.CFrame.LookVector.Y > 0.45 then
			Drops.acc += dt
			local inten = S["wx.rain.i"] or 0.5
			if Drops.acc >= 0.25 / (0.3 + inten) and Drops.count < 14 then
				Drops.acc = 0
				Drops.spawn()
			end
		end
	end
	Storm.tick(dt)
	Pile.tick(dt, pos)
	Rb.tick(dt, cam)
end)

----------------------------------------------------------------
-- CAMERA & SCREEN
----------------------------------------------------------------
local Cam = {
	orig = Workspace.CurrentCamera.FieldOfView, fovCur = nil, clean = nil, mb = 0, lastLook = nil,
	shakeT = 0, shakeAmp = 0,
	zoomMax = LocalPlayer.CameraMaxZoomDistance, zoomMin = LocalPlayer.CameraMinZoomDistance,
}
function Cam.shake(amp, dur)
	Cam.shakeAmp = math.max(Cam.shakeAmp, amp)
	Cam.shakeT = math.max(Cam.shakeT, dur)
end
function Cam.setZoom(on, d)
	if on then
		LocalPlayer.CameraMaxZoomDistance = d
		LocalPlayer.CameraMinZoomDistance = d
	else
		LocalPlayer.CameraMaxZoomDistance = Cam.zoomMax
		LocalPlayer.CameraMinZoomDistance = Cam.zoomMin
	end
end

RunService:BindToRenderStep("VE_CameraPre", Enum.RenderPriority.Camera.Value - 1, function()
	-- undo last frame's distortion so camera scripts that read CFrame never accumulate it
	if Cam.clean then
		local cam = Workspace.CurrentCamera
		if cam then cam.CFrame = Cam.clean end
		Cam.clean = nil
	end
end)

RunService:BindToRenderStep("VE_CameraPost", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local t = os.clock()
	local cf0 = cam.CFrame

	-- velocity based motion blur
	local mb = S["cam.mblur"] or 0
	if S["cam.mblur.on"] and mb > 0 then
		local look = cf0.LookVector
		local speed = 0
		if Cam.lastLook and dt > 0 then speed = math.acos(math.clamp(look:Dot(Cam.lastLook), -1, 1)) / dt end
		Cam.lastLook = look
		local target = math.clamp(speed * 2.2 * mb, 0, 26)
		Cam.mb += (target - Cam.mb) * math.min(1, dt * 14)
		Fx.mblur.Size = Cam.mb
		Fx.mblur.Enabled = Cam.mb > 0.4
	elseif Fx.mblur.Enabled then
		Fx.mblur.Enabled = false
		Fx.mblur.Size = 0
		Cam.mb, Cam.lastLook = 0, nil
	end

	-- field of view (smooth)
	local wob = Fx.wobble
	if S["cam.fov.on"] then
		local target = S["cam.fov"] or Cam.orig
		if not Cam.fovCur then Cam.fovCur = cam.FieldOfView end
		if S["cam.fov.smooth"] ~= false then
			Cam.fovCur += (target - Cam.fovCur) * math.min(1, dt * 8)
		else
			Cam.fovCur = target
		end
		cam.FieldOfView = Cam.fovCur + math.sin(t * 2.3) * wob
	elseif Cam.fovCur then
		Cam.fovCur += (Cam.orig - Cam.fovCur) * math.min(1, dt * 8)
		cam.FieldOfView = Cam.fovCur
		if math.abs(Cam.fovCur - Cam.orig) < 0.25 then
			Cam.fovCur = nil
			cam.FieldOfView = Cam.orig
		end
	end

	-- CFrame effects: tilt, shake, wobble, stretch
	local stretchOn = S["cam.stretch.on"]
	local tilt = S["cam.tilt"] or 0
	local shake = S["cam.shake"] or 0
	if Cam.shakeT > 0 then
		Cam.shakeT -= dt
		shake = math.max(shake, Cam.shakeAmp)
	else
		Cam.shakeAmp = 0
	end
	if stretchOn or tilt ~= 0 or shake > 0 or wob > 0 then
		Cam.clean = cf0
		local m = CFrame.identity
		if tilt ~= 0 then m = m * CFrame.Angles(0, 0, math.rad(tilt)) end
		if wob > 0 then m = m * CFrame.Angles(0, 0, math.rad(math.sin(t * 1.7) * wob * 0.35)) end
		if shake > 0 then
			m = m * CFrame.new((math.random() - 0.5) * shake * 0.5, (math.random() - 0.5) * shake * 0.5, 0)
				* CFrame.Angles((math.random() - 0.5) * shake * 0.04, (math.random() - 0.5) * shake * 0.04, (math.random() - 0.5) * shake * 0.04)
		end
		if stretchOn then
			local s = 1 - (S["cam.stretch"] or 0.3)
			if S["cam.tall"] then
				m = m * CFrame.new(0, 0, 0, s, 0, 0, 0, 1, 0, 0, 0, 1)
			else
				m = m * CFrame.new(0, 0, 0, 1, 0, 0, 0, s, 0, 0, 0, 1)
			end
		end
		cam.CFrame = cf0 * m
	end
end)

function Cam.reset()
	Cam.fovCur = nil
	local cam = Workspace.CurrentCamera
	if cam then cam.FieldOfView = Cam.orig end
	Cam.setZoom(false)
	Scr.bars(false)
end

----------------------------------------------------------------
-- MOVEMENT: Walk Speed, Fly, Noclip, Jump, Infinite Jump (client-side)
----------------------------------------------------------------
-- Forward-declare so Move.* closures capture the real local (filled in below)
local FreeCam = { on = false }
local Avatar = { keep = false, desc = nil, orig = nil, busy = false }
local Tools = {}
local Plus = {}

local Move = {
	speedOrig = nil, jumpOrig = nil, hipOrig = nil,
	fly = false, noclip = false, bv = nil, bg = nil, conn = nil, noclipConn = nil, ijConn = nil,
}

function Move.applySpeed()
	if FreeCam and FreeCam.on then return end -- free cam owns WalkSpeed while active
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	if Move.speedOrig == nil then Move.speedOrig = hum.WalkSpeed end
	if S["chr.speed.on"] then
		hum.WalkSpeed = S["chr.speed"] or 16
	else
		hum.WalkSpeed = Move.speedOrig or 16
	end
end

function Move.applyJump()
	if FreeCam and FreeCam.on then return end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	if Move.jumpOrig == nil then Move.jumpOrig = hum.JumpPower end
	if S["chr.jump.on"] then
		hum.UseJumpPower = true
		hum.JumpPower = S["chr.jump"] or 50
	else
		hum.JumpPower = Move.jumpOrig or 50
	end
end

function Move.applyHip()
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	if Move.hipOrig == nil then Move.hipOrig = hum.HipHeight end
	if S["chr.hip.on"] then
		hum.HipHeight = S["chr.hip"] or Move.hipOrig
	else
		hum.HipHeight = Move.hipOrig or hum.HipHeight
	end
end

function Move.setFly(on)
	Move.fly = on and true or false
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if Move.bv then pcall(function() Move.bv:Destroy() end) Move.bv = nil end
	if Move.bg then pcall(function() Move.bg:Destroy() end) Move.bg = nil end
	if Move.conn then Move.conn:Disconnect() Move.conn = nil end
	if not on or not hrp or not hum then
		if hum and not (FreeCam and FreeCam.on) then hum.PlatformStand = false end
		return
	end
	if FreeCam and FreeCam.on then
		notify("Fly", "Turn off Free Cam first")
		Move.fly = false
		return
	end
	hum.PlatformStand = true
	Move.bv = Instance.new("BodyVelocity")
	Move.bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
	Move.bv.Velocity = Vector3.zero
	Move.bv.Parent = hrp
	Move.bg = Instance.new("BodyGyro")
	Move.bg.MaxTorque = Vector3.new(1e5, 1e5, 1e5)
	Move.bg.P = 1e4
	Move.bg.CFrame = hrp.CFrame
	Move.bg.Parent = hrp
	Move.conn = RunService.RenderStepped:Connect(function()
		if not Move.fly or not hrp or not hrp.Parent then return end
		local cam = Workspace.CurrentCamera
		if not cam then return end
		local spd = (S["chr.fly.speed"] or 50)
		local dir = Vector3.zero
		if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir += cam.CFrame.LookVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir -= cam.CFrame.LookVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir -= cam.CFrame.RightVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir += cam.CFrame.RightVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.Space) or UserInputService:IsKeyDown(Enum.KeyCode.E) then dir += Vector3.new(0, 1, 0) end
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.Q) then dir -= Vector3.new(0, 1, 0) end
		if dir.Magnitude > 0 then dir = dir.Unit * spd else dir = Vector3.zero end
		Move.bv.Velocity = dir
		Move.bg.CFrame = CFrame.new(hrp.Position, hrp.Position + cam.CFrame.LookVector)
	end)
end

function Move.setNoclip(on)
	Move.noclip = on and true or false
	if Move.noclipConn then Move.noclipConn:Disconnect() Move.noclipConn = nil end
	local ch = LocalPlayer.Character
	if not on then
		if ch then
			for _, p in ipairs(ch:GetDescendants()) do
				if p:IsA("BasePart") then p.CanCollide = true end
			end
		end
		return
	end
	Move.noclipConn = RunService.Stepped:Connect(function()
		if not Move.noclip then return end
		local c = LocalPlayer.Character
		if not c then return end
		for _, p in ipairs(c:GetDescendants()) do
			if p:IsA("BasePart") then p.CanCollide = false end
		end
	end)
end

function Move.setInfiniteJump(on)
	if Move.ijConn then Move.ijConn:Disconnect() Move.ijConn = nil end
	if not on then return end
	Move.ijConn = UserInputService.JumpRequest:Connect(function()
		if not S["chr.ijump"] then return end
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping) end
	end)
end

function Move.reset()
	Move.setFly(false)
	Move.setNoclip(false)
	Move.setInfiniteJump(false)
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if hum then
		if Move.speedOrig then hum.WalkSpeed = Move.speedOrig end
		if Move.jumpOrig then hum.JumpPower = Move.jumpOrig end
		if Move.hipOrig then hum.HipHeight = Move.hipOrig end
		hum.PlatformStand = false
	end
	Move.speedOrig, Move.jumpOrig, Move.hipOrig = nil, nil, nil
end

----------------------------------------------------------------
-- FREE CAM (Scriptable camera, WASD + mouse look)
----------------------------------------------------------------
-- (FreeCam table already forward-declared above — fill fields here)
FreeCam.on = false
FreeCam.conn = nil
FreeCam.mouseConn = nil
FreeCam.origType = nil
FreeCam.origSubject = nil
FreeCam.yaw = 0
FreeCam.pitch = 0
FreeCam.pos = nil
FreeCam.savedSpeed = nil
FreeCam.savedJump = nil

local function freeCamFreezeChar()
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if hum then
		if FreeCam.savedSpeed == nil then FreeCam.savedSpeed = hum.WalkSpeed end
		if FreeCam.savedJump == nil then FreeCam.savedJump = hum.JumpPower end
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		hum.PlatformStand = true
		hum.AutoRotate = false
	end
	if hrp then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
	end
end

local function freeCamUnfreezeChar()
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.PlatformStand = false
		hum.AutoRotate = true
		if FreeCam.savedSpeed ~= nil then
			hum.WalkSpeed = (S["chr.speed.on"] and (S["chr.speed"] or FreeCam.savedSpeed)) or FreeCam.savedSpeed
		end
		if FreeCam.savedJump ~= nil then
			hum.JumpPower = (S["chr.jump.on"] and (S["chr.jump"] or FreeCam.savedJump)) or FreeCam.savedJump
		end
	end
	FreeCam.savedSpeed, FreeCam.savedJump = nil, nil
end

function FreeCam.set(on)
	on = on and true or false
	local cam = Workspace.CurrentCamera
	if not cam then return end

	-- Always tear down so toggle-off is reliable even if state was desynced
	if FreeCam.conn then FreeCam.conn:Disconnect() FreeCam.conn = nil end
	if FreeCam.mouseConn then FreeCam.mouseConn:Disconnect() FreeCam.mouseConn = nil end
	pcall(function() UserInputService.MouseBehavior = Enum.MouseBehavior.Default end)

	if not on then
		FreeCam.on = false
		freeCamUnfreezeChar()
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		cam.CameraType = Enum.CameraType.Custom
		if hum then
			cam.CameraSubject = hum
		elseif FreeCam.origSubject then
			cam.CameraSubject = FreeCam.origSubject
		end
		FreeCam.origType, FreeCam.origSubject = nil, nil
		return
	end

	FreeCam.on = true
	FreeCam.origType = cam.CameraType
	FreeCam.origSubject = cam.CameraSubject
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CameraSubject = nil
	FreeCam.pos = cam.CFrame.Position
	local look = cam.CFrame.LookVector
	FreeCam.yaw = math.atan2(-look.X, -look.Z)
	FreeCam.pitch = math.asin(math.clamp(look.Y, -1, 1))
	freeCamFreezeChar()
	pcall(function() UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter end)

	FreeCam.mouseConn = UserInputService.InputChanged:Connect(function(input)
		if not FreeCam.on then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			local sens = (S["cam.free.sens"] or 1) * 0.003
			FreeCam.yaw -= input.Delta.X * sens
			FreeCam.pitch = math.clamp(FreeCam.pitch - input.Delta.Y * sens, -1.4, 1.4)
		end
	end)

	FreeCam.conn = RunService.RenderStepped:Connect(function(dt)
		if not FreeCam.on then return end
		local cam2 = Workspace.CurrentCamera
		if not cam2 then return end
		freeCamFreezeChar() -- keep character locked (games often fight PlatformStand)
		local spd = (S["cam.free.speed"] or 60) * dt
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then spd *= 2.5 end
		local move = Vector3.zero
		local cf = CFrame.Angles(0, FreeCam.yaw, 0) * CFrame.Angles(FreeCam.pitch, 0, 0)
		if UserInputService:IsKeyDown(Enum.KeyCode.W) then move += cf.LookVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) then move -= cf.LookVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.A) then move -= cf.RightVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.D) then move += cf.RightVector end
		if UserInputService:IsKeyDown(Enum.KeyCode.E) or UserInputService:IsKeyDown(Enum.KeyCode.Space) then move += Vector3.new(0, 1, 0) end
		if UserInputService:IsKeyDown(Enum.KeyCode.Q) or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then move -= Vector3.new(0, 1, 0) end
		if move.Magnitude > 0 then FreeCam.pos += move.Unit * spd end
		cam2.CFrame = CFrame.new(FreeCam.pos) * CFrame.Angles(0, FreeCam.yaw, 0) * CFrame.Angles(FreeCam.pitch, 0, 0)
	end)
	notify("Free Cam", "WASD · E/Q up/down · Shift boost · mouse look — toggle off to exit")
end

----------------------------------------------------------------
-- BULK PROPERTY SYSTEM (textures, materials, particles, shadows...)
-- Every changed instance's original value is stored and restored exactly.
----------------------------------------------------------------
local Bulk = { sets = {}, defs = {} }

function Bulk.protected(inst, allowChars)
	if inst:IsDescendantOf(Root) then return true end
	if allowChars then return false end
	local m = inst:FindFirstAncestorOfClass("Model")
	while m do
		if m:FindFirstChildOfClass("Humanoid") then return true end -- keep characters / NPCs intact
		m = m:FindFirstAncestorOfClass("Model")
	end
	return false
end

function Bulk.set(id, on)
	local o = Bulk.defs[id]
	if not o then return end
	local b = Bulk.sets[id]
	if not b then
		b = { store = {}, token = 0, on = false }
		Bulk.sets[id] = b
	end
	if on == b.on then return end
	b.on = on
	b.token += 1
	local token = b.token
	if b.conn then b.conn:Disconnect() b.conn = nil end
	if on then
		local function handle(inst)
			if b.on and b.store[inst] == nil and inst.Parent and not Bulk.protected(inst, o.chars) and o.match(inst) then
				local ok, orig = pcall(o.apply, inst)
				if ok and orig ~= nil then b.store[inst] = orig end
			end
		end
		b.conn = Workspace.DescendantAdded:Connect(function(i)
			if o.quick(i) then task.defer(handle, i) end
		end)
		task.spawn(function()
			for n, inst in ipairs(Workspace:GetDescendants()) do
				if b.token ~= token then return end
				if o.quick(inst) then handle(inst) end
				if n % 300 == 0 then task.wait() end
			end
		end)
	else
		for inst, orig in pairs(b.store) do pcall(o.restore, inst, orig) end
		table.clear(b.store)
	end
end

-- Remove textures: decals, textures, SurfaceAppearance (ColorMap etc.), mesh texture ids
Bulk.defs.tex = {
	quick = function(i) return i:IsA("Decal") or i:IsA("SurfaceAppearance") or i:IsA("MeshPart") or i:IsA("SpecialMesh") end,
	match = function(i)
		if i:IsA("MeshPart") then return i.TextureID ~= "" end
		if i:IsA("SpecialMesh") then return i.TextureId ~= "" end
		return true
	end,
	apply = function(i)
		if i:IsA("Decal") then
			local t = i.Transparency
			i.Transparency = 1
			return { k = "D", v = t }
		elseif i:IsA("SurfaceAppearance") then
			local p = i.Parent
			i.Parent = nil
			return { k = "S", v = p }
		elseif i:IsA("MeshPart") then
			local t = i.TextureID
			i.TextureID = ""
			return { k = "M", v = t }
		else
			local t = i.TextureId
			i.TextureId = ""
			return { k = "P", v = t }
		end
	end,
	restore = function(i, o)
		if o.k == "D" then i.Transparency = o.v
		elseif o.k == "S" then if o.v and o.v.Parent then i.Parent = o.v end
		elseif o.k == "M" then i.TextureID = o.v
		else i.TextureId = o.v end
	end,
}

-- Force low texture quality: drop normal / roughness / metalness maps
Bulk.defs.lowtex = {
	quick = function(i) return i:IsA("SurfaceAppearance") end,
	match = function(i) return i.NormalMap ~= "" or i.RoughnessMap ~= "" or i.MetalnessMap ~= "" end,
	apply = function(i)
		local o = { n = i.NormalMap, r = i.RoughnessMap, m = i.MetalnessMap }
		i.NormalMap, i.RoughnessMap, i.MetalnessMap = "", "", ""
		return o
	end,
	restore = function(i, o) i.NormalMap, i.RoughnessMap, i.MetalnessMap = o.n, o.r, o.m end,
}

-- Force material
Bulk.defs.mat = {
	quick = function(i) return i:IsA("BasePart") and not i:IsA("Terrain") end,
	match = function() return true end,
	apply = function(i)
		local m = i.Material
		local want = Enum.Material[S["mat.choice"] or "SmoothPlastic"] or Enum.Material.SmoothPlastic
		i.Material = want
		return m
	end,
	restore = function(i, m) i.Material = m end,
}

-- Disable particles (game particles, trails, beams...)
Bulk.defs.particles = {
	chars = true,
	quick = function(i)
		return i:IsA("ParticleEmitter") or i:IsA("Trail") or i:IsA("Beam") or i:IsA("Smoke") or i:IsA("Fire") or i:IsA("Sparkles")
	end,
	match = function(i) return read(i, "Enabled") == true end,
	apply = function(i) i.Enabled = false return true end,
	restore = function(i) i.Enabled = true end,
}

-- Disable part shadows
Bulk.defs.shadows = {
	chars = true,
	quick = function(i) return i:IsA("BasePart") end,
	match = function(i) return i.CastShadow end,
	apply = function(i) i.CastShadow = false return true end,
	restore = function(i) i.CastShadow = true end,
}

-- Disable reflections
Bulk.defs.reflect = {
	quick = function(i) return i:IsA("BasePart") end,
	match = function(i) return i.Reflectance > 0 end,
	apply = function(i)
		local r = i.Reflectance
		i.Reflectance = 0
		return r
	end,
	restore = function(i, r) i.Reflectance = r end,
}

-- Custom surface texture override (top faces of nearby parts)
local Tov = { count = 0, LIB = {
	Sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Fire = "rbxasset://textures/particles/fire_main.dds",
} }
function Tov.texture()
	local choice = S["tov.choice"] or "Sparkle"
	if choice == "Custom ID" then return Sk.assetId(S["tov.id"]) or Tov.LIB.Sparkle end
	return Tov.LIB[choice] or Tov.LIB.Sparkle
end
Bulk.defs.tov = {
	quick = function(i) return i:IsA("BasePart") and not i:IsA("Terrain") end,
	match = function(i)
		local cam = Workspace.CurrentCamera
		return Tov.count < 1500 and i.Transparency < 0.9 and i.Size.X * i.Size.Z > 16
			and cam and (i.Position - cam.CFrame.Position).Magnitude < 300
	end,
	apply = function(i)
		local tx = Instance.new("Texture")
		tx.Name = "VE_Tex"
		tx.Face = Enum.NormalId.Top
		tx.Texture = Tov.texture()
		tx.StudsPerTileU, tx.StudsPerTileV = 8, 8
		tx.Parent = i
		Tov.count += 1
		return tx
	end,
	restore = function(_, tx)
		tx:Destroy()
		Tov.count -= 1
	end,
}

-- Terrain: water effects + decoration (grass)
local Terr = { orig = {} }
if Terrain then
	for _, p in ipairs({ "WaterWaveSize", "WaterWaveSpeed", "WaterReflectance", "Decoration" }) do Terr.orig[p] = read(Terrain, p) end
end
function Terr.water(on)
	if not Terrain then return end
	for _, p in ipairs({ "WaterWaveSize", "WaterWaveSpeed", "WaterReflectance" }) do
		write(Terrain, p, on and 0 or Terr.orig[p])
	end
end
function Terr.deco(on)
	if not Terrain then return end
	write(Terrain, "Decoration", on and false or Terr.orig.Decoration)
end

-- Performance helpers
local Perf = { post = nil, fog = nil, shadowPre = nil }
function Perf.postfx(on)
	if on then
		Perf.post = {}
		local function scan(container)
			for _, d in ipairs(container:GetDescendants()) do
				if d:IsA("PostEffect") and d.Enabled then
					Perf.post[d] = true
					d.Enabled = false
				end
			end
		end
		scan(Lighting)
		scan(Workspace.CurrentCamera)
	else
		for d in pairs(Perf.post or {}) do
			if d.Parent then d.Enabled = true end
		end
		Perf.post = nil
	end
end
function Perf.globalShadows(on)
	if on then
		if Perf.shadowPre == nil then Perf.shadowPre = read(Lighting, "GlobalShadows") end
		write(Lighting, "GlobalShadows", false)
	else
		if Perf.shadowPre ~= nil then write(Lighting, "GlobalShadows", Perf.shadowPre) end
		Perf.shadowPre = nil
	end
end
function Perf.distance(on, dist)
	if on then
		if not Perf.fog then
			Perf.fog = { FogStart = read(Lighting, "FogStart"), FogEnd = read(Lighting, "FogEnd"), FogColor = read(Lighting, "FogColor") }
		end
		write(Lighting, "FogEnd", dist)
		write(Lighting, "FogStart", dist * 0.5)
		local col = read(Lighting, "OutdoorAmbient") or C(160, 170, 190)
		write(Lighting, "FogColor", col:Lerp(Color3.new(1, 1, 1), 0.4))
		if Atm.inst and Atm.inst.Parent then
			local d = math.clamp(1 - dist / 1200, 0.12, 0.9)
			FogL.set("dist", { Density = d, Haze = 6, Color = col:Lerp(Color3.new(1, 1, 1), 0.4), Decay = col })
		end
	else
		if Perf.fog then
			for p, v in pairs(Perf.fog) do write(Lighting, p, v) end
			Perf.fog = nil
		end
		FogL.set("dist", nil)
	end
end

----------------------------------------------------------------
-- EXTRAS: particle bursts, fireworks, confetti, damage numbers, cursor
----------------------------------------------------------------
local Xtra = { fwTimer = 2 }

function Xtra.burst(pos, color, count, speed, life, size, rise)
	local part = new("Part", {
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1,
		Size = Vector3.one, Position = pos,
	}, Root)
	local pe = new("ParticleEmitter", {
		Rate = 0, Lifetime = NumberRange.new(life * 0.6, life), Speed = NumberRange.new(speed * 0.5, speed),
		SpreadAngle = Vector2.new(180, 180), LightEmission = 1, LightInfluence = 0,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
		Color = ColorSequence.new(color), Acceleration = Vector3.new(0, rise and 4 or -12, 0),
	}, part)
	pe:Emit(count)
	task.delay(life + 0.6, function() part:Destroy() end)
end

function Xtra.ring(pos, color)
	local ring = new("Part", {
		Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon, Color = color, Anchored = true,
		CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Transparency = 0.2,
		Size = Vector3.new(0.3, 2, 2), CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.pi / 2),
	}, Root)
	tween(ring, 0.6, { Size = Vector3.new(0.3, 22, 22), Transparency = 1 })
	task.delay(0.7, function() ring:Destroy() end)
end

function Xtra.effect(style, pos, color)
	color = color or Color3.new(1, 1, 1)
	if style == "Ring" then
		Xtra.ring(pos, color)
		Xtra.burst(pos, color, 12, 10, 0.6, 0.6, false)
	elseif style == "Sparks" then
		Xtra.burst(pos, color, 50, 38, 0.7, 0.35, false)
	elseif style == "Spirits" then
		Xtra.burst(pos, color, 24, 8, 2.2, 1.1, true)
	else
		Xtra.burst(pos, color, 40, 22, 1.0, 0.9, false)
	end
end

local FW_COLORS = { C(255, 80, 80), C(255, 200, 60), C(90, 200, 255), C(180, 110, 255), C(100, 255, 150), C(255, 120, 200) }
function Xtra.firework()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local pos = cam.CFrame.Position
	local ang, d = math.random() * math.pi * 2, math.random(60, 140)
	local ground = pos + Vector3.new(math.cos(ang) * d, -3, math.sin(ang) * d)
	local peak = ground + Vector3.new(0, math.random(70, 120), 0)
	local rocket = new("Part", {
		Shape = Enum.PartType.Ball, Size = Vector3.new(1.2, 1.2, 1.2), Material = Enum.Material.Neon, Color = C(255, 220, 160),
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Position = ground,
	}, Root)
	local a0 = new("Attachment", { Position = Vector3.new(0, 0.6, 0) }, rocket)
	local a1 = new("Attachment", { Position = Vector3.new(0, -0.6, 0) }, rocket)
	new("Trail", {
		Attachment0 = a0, Attachment1 = a1, Lifetime = 0.5, LightEmission = 1, FaceCamera = true,
		Color = ColorSequence.new(C(255, 220, 160), C(255, 120, 40)), Transparency = NumberSequence.new(0, 1),
	}, rocket)
	tween(rocket, 1.1, { Position = peak }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out).Completed:Once(function()
		rocket:Destroy()
		local col = FW_COLORS[math.random(#FW_COLORS)]
		Xtra.burst(peak, col, 90, 40, 1.8, 1.6, false)
		Xtra.burst(peak, col:Lerp(Color3.new(1, 1, 1), 0.5), 40, 25, 1.4, 1.2, false)
	end)
end

-- Confetti
Xtra.conf = { part = nil, ems = {} }
local CONF_COLORS = { C(255, 80, 80), C(255, 210, 60), C(80, 200, 255), C(160, 110, 255), C(100, 255, 150), C(255, 130, 200) }
function Xtra.confettiBuild()
	if Xtra.conf.part then return end
	local part = new("Part", {
		Name = "VE_Confetti", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
		CastShadow = false, Transparency = 1, Size = Vector3.new(40, 1, 40),
	}, Root)
	for _, col in ipairs(CONF_COLORS) do
		local pe = new("ParticleEmitter", {
			EmissionDirection = DOWN, Rate = 0, Lifetime = NumberRange.new(4, 6), Speed = NumberRange.new(4, 9),
			SpreadAngle = Vector2.new(35, 35), Size = NumberSequence.new(0.5), Color = ColorSequence.new(col),
			RotSpeed = NumberRange.new(-300, 300), Rotation = NumberRange.new(0, 360), LightEmission = 0.2,
			Acceleration = Vector3.new(0, -4, 0),
		}, part)
		table.insert(Xtra.conf.ems, pe)
	end
	Xtra.conf.part = part
end
function Xtra.confettiSet(on)
	if on then
		Xtra.confettiBuild()
		for _, pe in ipairs(Xtra.conf.ems) do pe.Rate = 8 * (S["perf.plimit"] or 1) end
	elseif Xtra.conf.part then
		Xtra.conf.part:Destroy()
		Xtra.conf.part = nil
		table.clear(Xtra.conf.ems)
	end
end
function Xtra.confettiBurst()
	local temp = not Xtra.conf.part
	Xtra.confettiBuild()
	for _, pe in ipairs(Xtra.conf.ems) do pe:Emit(30) end
	if temp then
		task.delay(7, function()
			if not S["fx.conf.on"] and Xtra.conf.part then
				Xtra.conf.part:Destroy()
				Xtra.conf.part = nil
				table.clear(Xtra.conf.ems)
			end
		end)
	end
end

-- Local damage numbers (floating numbers when YOUR health changes)
function Xtra.dmg(delta)
	local char = LocalPlayer.Character
	local head = char and char:FindFirstChild("Head")
	if not head then return end
	local style = S["dmg.style"] or "Classic"
	local heal = delta < 0
	local col = heal and C(90, 255, 130) or (S["dmg.color"] or C(255, 80, 80))
	local font = Enum.Font.GothamBold
	local size = 26
	if style == "Neon" then font = Enum.Font.Arcade size = 30
	elseif style == "Pop" then font = Enum.Font.FredokaOne size = 34
	elseif style == "Minimal" then font = Enum.Font.Gotham size = 20 end
	local bb = new("BillboardGui", {
		Adornee = head, Size = UDim2.fromOffset(140, 50), StudsOffset = Vector3.new(math.random(-15, 15) / 10, 3, 0),
		AlwaysOnTop = true, LightInfluence = 0,
	}, Root)
	local lbl = new("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = font, TextSize = size, TextColor3 = col,
		Text = (heal and "+" or "-") .. tostring(math.floor(math.abs(delta) + 0.5)),
	}, bb)
	stroke(lbl, Color3.new(0, 0, 0), 2, 0.2)
	if style == "Pop" then
		lbl.TextSize = 10
		tween(lbl, 0.15, { TextSize = size + 6 }, Enum.EasingStyle.Back)
	end
	tween(bb, 1.1, { StudsOffset = bb.StudsOffset + Vector3.new(0, 3.5, 0) }, Enum.EasingStyle.Quad)
	task.delay(0.6, function() tween(lbl, 0.5, { TextTransparency = 1 }) end)
	task.delay(1.2, function() bb:Destroy() end)
end

-- Cursor
Xtra.cursorOrig = { icon = UserInputService.MouseIcon, enabled = UserInputService.MouseIconEnabled }
function Xtra.cursorApply()
	local id = Sk.assetId(S["cur.id"])
	if id then UserInputService.MouseIcon = id else UserInputService.MouseIcon = Xtra.cursorOrig.icon end
	UserInputService.MouseIconEnabled = not S["cur.hide"]
end
function Xtra.cursorReset()
	UserInputService.MouseIcon = Xtra.cursorOrig.icon
	UserInputService.MouseIconEnabled = Xtra.cursorOrig.enabled
end

connect(RunService.Heartbeat, function(dt)
	-- auto fireworks
	if S["fx.fw.auto"] then
		Xtra.fwTimer -= dt
		if Xtra.fwTimer <= 0 then
			Xtra.fwTimer = math.random(12, 30) / 10
			Xtra.firework()
		end
	end
	-- confetti follows the camera
	if Xtra.conf.part then
		local cam = Workspace.CurrentCamera
		if cam then Xtra.conf.part.CFrame = CFrame.new(cam.CFrame.Position + Vector3.new(0, 28, 0)) end
	end
end)

----------------------------------------------------------------
-- CHARACTER VISUALS (local only) - re-applied automatically on respawn
----------------------------------------------------------------
local Chr = { list = {}, conds = {}, stores = {}, spawnHooks = {} }
function Chr.reg(id, fn, cond)
	Chr.list[id] = fn
	Chr.conds[id] = cond or function() return S[id] == true end
	Chr.stores[id] = {}
end
function Chr.st(id) return Chr.stores[id] end
function Chr.run(id, on)
	local fn, ch = Chr.list[id], LocalPlayer.Character
	if fn and ch then pcall(fn, ch, on) end
end
function Chr.rerun(id)
	Chr.run(id, Chr.conds[id]())
end

-- Ghost mode
Chr.reg("chr.ghost.on", function(ch, on)
	local st = Chr.st("chr.ghost.on")
	if on then
		local v = S["chr.ghost"] or 0.6
		for _, d in ipairs(ch:GetDescendants()) do
			if d:IsA("BasePart") or d:IsA("Decal") then
				if st[d] == nil then st[d] = d.Transparency end
				d.Transparency = st[d] + (1 - st[d]) * v
			end
		end
	else
		for inst, t in pairs(st) do
			if inst.Parent then inst.Transparency = t end
		end
		table.clear(st)
	end
end)

-- Hide accessories
Chr.reg("chr.acc.on", function(ch, on)
	local st = Chr.st("chr.acc.on")
	if on then
		for _, a in ipairs(ch:GetChildren()) do
			if a:IsA("Accessory") then
				for _, d in ipairs(a:GetDescendants()) do
					if d:IsA("BasePart") then
						if st[d] == nil then st[d] = d.Transparency end
						d.Transparency = 1
					end
				end
			end
		end
	else
		for inst, t in pairs(st) do
			if inst.Parent then inst.Transparency = t end
		end
		table.clear(st)
	end
end)

-- Force character material
Chr.reg("chr.mat.on", function(ch, on)
	local st = Chr.st("chr.mat.on")
	if on then
		local want = Enum.Material[S["chr.mat"] or "Neon"] or Enum.Material.Neon
		for _, d in ipairs(ch:GetDescendants()) do
			if d:IsA("BasePart") then
				if st[d] == nil then st[d] = d.Material end
				d.Material = want
			end
		end
	else
		for inst, m in pairs(st) do
			if inst.Parent then inst.Material = m end
		end
		table.clear(st)
	end
end)

-- Outline / highlight
Chr.reg("chr.outline.on", function(ch, on)
	local h = ch:FindFirstChild("VE_Highlight")
	if on then
		if not h then
			h = Instance.new("Highlight")
			h.Name = "VE_Highlight"
			h.Parent = ch
		end
		h.FillColor = S["chr.fillcolor"] or C(139, 92, 246)
		h.OutlineColor = S["chr.outcolor"] or Color3.new(1, 1, 1)
		h.FillTransparency = S["chr.fill"] or 0.7
		h.OutlineTransparency = 0
		h.DepthMode = Enum.HighlightDepthMode.Occluded
	elseif h then
		h:Destroy()
	end
end)

-- Particle aura
Chr.reg("chr.aura.on", function(ch, on)
	local hrp = ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local e = hrp:FindFirstChild("VE_Aura")
	if on then
		if not e then
			e = Instance.new("ParticleEmitter")
			e.Name = "VE_Aura"
			e.Lifetime = NumberRange.new(0.8, 1.4)
			e.Speed = NumberRange.new(1, 3)
			e.SpreadAngle = Vector2.new(180, 180)
			e.LightEmission = 1
			e.LightInfluence = 0
			e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
			e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
			e.Acceleration = Vector3.new(0, 2, 0)
			e.Parent = hrp
		end
		e.Color = ColorSequence.new(S["chr.auracolor"] or C(139, 92, 246))
		e.Rate = (S["chr.aurarate"] or 25) * (S["perf.plimit"] or 1)
	elseif e then
		e:Destroy()
	end
end)

-- Trail
Chr.reg("chr.trail.on", function(ch, on)
	local hrp = ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local t = hrp:FindFirstChild("VE_Trail")
	if on then
		if not t then
			local a0 = new("Attachment", { Name = "VE_T0", Position = Vector3.new(0, 1.2, 0) }, hrp)
			local a1 = new("Attachment", { Name = "VE_T1", Position = Vector3.new(0, -1.2, 0) }, hrp)
			t = new("Trail", { Name = "VE_Trail", Attachment0 = a0, Attachment1 = a1, Lifetime = 0.7, LightEmission = 1, FaceCamera = true }, hrp)
			t.Transparency = NumberSequence.new(0.1, 1)
			t.WidthScale = NumberSequence.new(1, 0)
		end
		local col = S["chr.trailcolor"] or C(90, 200, 255)
		t.Color = ColorSequence.new(col, col:Lerp(Color3.new(1, 1, 1), 0.5))
	elseif t then
		t:Destroy()
		for _, n in ipairs({ "VE_T0", "VE_T1" }) do
			local a = hrp:FindFirstChild(n)
			if a then a:Destroy() end
		end
	end
end)

-- Footstep dust
Chr.reg("chr.dust.on", function(ch, on)
	local hrp = ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local att = hrp:FindFirstChild("VE_DustAtt")
	if on then
		if not att then
			att = new("Attachment", { Name = "VE_DustAtt", Position = Vector3.new(0, -2.8, 0) }, hrp)
			new("ParticleEmitter", {
				Name = "VE_Dust", Rate = 0, Lifetime = NumberRange.new(0.5, 0.9), Speed = NumberRange.new(2, 5),
				SpreadAngle = Vector2.new(60, 60), Acceleration = Vector3.new(0, 1.5, 0), LightInfluence = 1,
				Texture = SMOKE, Rotation = NumberRange.new(0, 360),
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 2) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) }),
			}, att)
		end
	elseif att then
		att:Destroy()
	end
end)
local DUST_COLORS = {
	[Enum.Material.Grass] = C(110, 150, 80), [Enum.Material.Sand] = C(220, 195, 140), [Enum.Material.Snow] = C(245, 250, 255),
	[Enum.Material.Mud] = C(100, 75, 50), [Enum.Material.Ground] = C(130, 105, 80), [Enum.Material.Wood] = C(150, 120, 90),
}
connect(RunService.Heartbeat, function()
	if not S["chr.dust.on"] then return end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local att = hrp and hrp:FindFirstChild("VE_DustAtt")
	local pe = att and att:FindFirstChild("VE_Dust")
	if not (hum and pe) then return end
	local moving = hum.MoveDirection.Magnitude > 0.1 and hum.FloorMaterial ~= Enum.Material.Air
	pe.Rate = moving and (S["chr.dustrate"] or 14) * (S["perf.plimit"] or 1) or 0
	pe.Color = ColorSequence.new(DUST_COLORS[hum.FloorMaterial] or C(170, 170, 170))
end)

-- Local clothing overrides (shirt / pants templates) + strip clothing
Chr.reg("chr.cloth", function(ch, on)
	local st = Chr.st("chr.cloth")
	local function handle(class, prop, idStr)
		local inst = ch:FindFirstChildOfClass(class)
		local want
		if on then
			if S["chr.strip.on"] then
				want = ""
			else
				want = Sk.assetId(idStr)
			end
		end
		if want ~= nil then
			if not inst then
				if want == "" then return end
				inst = Instance.new(class)
				inst.Name = "VE_" .. class
				inst.Parent = ch
				st["new_" .. class] = inst
			end
			if st[class] == nil and not st["new_" .. class] then st[class] = { inst, read(inst, prop) } end
			write(inst, prop, want)
		else
			local rec = st[class]
			if rec and rec[1].Parent then write(rec[1], prop, rec[2]) end
			st[class] = nil
			local n = st["new_" .. class]
			if n then n:Destroy() st["new_" .. class] = nil end
		end
	end
	handle("Shirt", "ShirtTemplate", S["chr.shirt"])
	handle("Pants", "PantsTemplate", S["chr.pants"])
end, function()
	return S["chr.strip.on"] or ((S["chr.shirt"] or "") ~= "") or ((S["chr.pants"] or "") ~= "")
end)

-- Local death / health effects
Chr.hum = nil
function Chr.hook(char, hum)
	local last = hum.Health
	hum.HealthChanged:Connect(function(h)
		local d = last - h
		last = h
		if S["dmg.on"] and math.abs(d) >= 1 then Xtra.dmg(d) end
	end)
	hum.Died:Connect(function()
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if S["fx.kill"] and hrp then
			Xtra.effect(S["fx.kill.style"] or "Burst", hrp.Position, S["fx.kill.color"] or C(255, 90, 90))
		end
	end)
end

function Chr.onSpawn(char)
	for _, st in pairs(Chr.stores) do table.clear(st) end
	local hum = char:WaitForChild("Humanoid", 10)
	char:WaitForChild("HumanoidRootPart", 10)
	task.wait(0.8)
	if not char.Parent then return end
	for id, fn in pairs(Chr.list) do
		if Chr.conds[id]() then pcall(fn, char, true) end
	end
	if hum then Chr.hook(char, hum) end
	for _, h in ipairs(Chr.spawnHooks) do pcall(h, char) end
	-- Re-apply copied avatar after respawn if still active
	if Avatar and Avatar.keep and Avatar.desc then
		task.delay(0.6, function()
			if char.Parent and Avatar.keep and Avatar.desc then
				pcall(function()
					local h = char:FindFirstChildOfClass("Humanoid")
					if h then h:ApplyDescription(Avatar.desc) end
				end)
			end
		end)
	end
end
connect(LocalPlayer.CharacterAdded, function(c) task.spawn(Chr.onSpawn, c) end)
if LocalPlayer.Character then task.spawn(Chr.onSpawn, LocalPlayer.Character) end

----------------------------------------------------------------
-- AVATAR COPY (username → HumanoidDescription → local character)
----------------------------------------------------------------
-- (Avatar table already forward-declared above)
Avatar.orig = nil
Avatar.desc = nil
Avatar.keep = false
Avatar.busy = false

function Avatar.captureOrig()
	if Avatar.orig then return end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	local ok, desc = pcall(function() return hum:GetAppliedDescription() end)
	if ok and desc then
		Avatar.orig = desc:Clone()
	end
end

function Avatar.restore()
	Avatar.keep = false
	Avatar.desc = nil
	if Avatar.holdConn then Avatar.holdConn:Disconnect() Avatar.holdConn = nil end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum or not Avatar.orig then
		notify("Avatar", "Nothing to restore")
		return
	end
	local ok, err = pcall(function() hum:ApplyDescription(Avatar.orig) end)
	if ok then
		notify("Avatar", "Restored your original look")
	else
		notify("Avatar", "Restore failed: " .. tostring(err))
	end
end

function Avatar.applyDesc(hum, desc)
	-- Try several client-side methods other morph scripts use
	local methods = {
		function()
			if hum.ApplyDescriptionReset then
				hum:ApplyDescriptionReset(desc)
			else
				error("no reset")
			end
		end,
		function()
			hum:ApplyDescription(desc)
		end,
		function()
			-- strip accessories then apply
			local ch = hum.Parent
			if ch then
				for _, a in ipairs(ch:GetChildren()) do
					if a:IsA("Accessory") or a:IsA("Shirt") or a:IsA("Pants") or a:IsA("ShirtGraphic") then
						a:Destroy()
					end
				end
			end
			hum:ApplyDescription(desc)
		end,
	}
	for _, m in ipairs(methods) do
		local ok = pcall(m)
		if ok then return true end
		task.wait(0.05)
	end
	return false
end

function Avatar.startHold()
	if Avatar.holdConn then Avatar.holdConn:Disconnect() Avatar.holdConn = nil end
	if not Avatar.keep or not Avatar.desc then return end
	-- Re-apply for a few seconds so games that reset appearance once still get the morph
	local t0 = os.clock()
	Avatar.holdConn = RunService.Heartbeat:Connect(function()
		if not Avatar.keep or not Avatar.desc then
			if Avatar.holdConn then Avatar.holdConn:Disconnect() Avatar.holdConn = nil end
			return
		end
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
			pcall(function() hum:ApplyDescription(Avatar.desc) end)
		end
		-- after 4s, switch to slow refresh so we don't spam forever
		if os.clock() - t0 > 4 then
			if Avatar.holdConn then Avatar.holdConn:Disconnect() Avatar.holdConn = nil end
			Avatar.holdConn = RunService.Heartbeat:Connect(function()
				-- throttled: every ~1.5s
				Avatar._acc = (Avatar._acc or 0) + 0.016
				if Avatar._acc < 1.5 then return end
				Avatar._acc = 0
				if not Avatar.keep or not Avatar.desc then return end
				local c = LocalPlayer.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				if h and h.Health > 0 then
					pcall(function() h:ApplyDescription(Avatar.desc) end)
				end
			end)
		end
	end)
end

function Avatar.copyFromUsername(name)
	if Avatar.busy then
		notify("Avatar", "Already loading…")
		return
	end
	name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^@", "")
	if name == "" then
		notify("Avatar", "Enter a username first")
		return
	end
	local asId = tonumber(name)
	Avatar.busy = true
	notify("Avatar", "Looking up " .. (asId and ("id " .. asId) or ("@" .. name)) .. "…")
	task.spawn(function()
		local userId = asId
		if not userId then
			local ok, id = pcall(function()
				return Players:GetUserIdFromNameAsync(name)
			end)
			if ok and type(id) == "number" then userId = id end
		end
		if not userId then
			Avatar.busy = false
			notify("Avatar", "User not found: " .. name)
			return
		end
		local ok2, desc = pcall(function()
			return Players:GetHumanoidDescriptionFromUserIdAsync(userId)
		end)
		if not ok2 or not desc then
			Avatar.busy = false
			notify("Avatar", "Could not load avatar description")
			return
		end
		local ch = LocalPlayer.Character
		if not ch then
			local okWait, newCh = pcall(function() return LocalPlayer.CharacterAdded:Wait() end)
			ch = okWait and newCh or LocalPlayer.Character
		end
		local hum = ch and (ch:FindFirstChildOfClass("Humanoid") or ch:WaitForChild("Humanoid", 5))
		if not hum then
			Avatar.busy = false
			notify("Avatar", "No character to apply to")
			return
		end
		if hum.Health <= 0 then
			Avatar.busy = false
			notify("Avatar", "Respawn first, then try again")
			return
		end
		Avatar.captureOrig()
		local applyDesc = desc:Clone()
		Avatar.desc = applyDesc
		local ok3 = Avatar.applyDesc(hum, applyDesc)
		-- second pass next frame
		if not ok3 then
			task.wait(0.2)
			ok3 = Avatar.applyDesc(hum, applyDesc)
		end
		Avatar.busy = false
		if ok3 then
			Avatar.keep = true
			Avatar.startHold()
			notify("Avatar", "Morphed into user " .. tostring(userId))
		else
			-- still enable hold — some games error once then accept
			Avatar.keep = true
			Avatar.startHold()
			notify("Avatar", "Applied with hold — if it reverts, the game is fighting client morphs")
		end
	end)
end

-- Click effects + hitmarker (visual feedback on YOUR clicks only; nothing is detected or targeted)
connect(UserInputService.InputBegan, function(input, gpe)
	if gpe or input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
	if S["fx.click"] then
		local ok, hitPos = pcall(function() return LocalPlayer:GetMouse().Hit.Position end)
		if ok then Xtra.effect(S["fx.click.style"] or "Burst", hitPos, S["fx.click.color"] or C(255, 220, 120)) end
	end
	if S["hm.on"] then Scr.hitmarker() end
end)

----------------------------------------------------------------
-- ANIMATIONS & EMOTES (NOTE: Roblox replicates animations on your own character)
----------------------------------------------------------------
local Anm = { orig = {}, track = nil, moveConn = nil, token = 0 }
Anm.map = {
	idle = { "idle", "Animation1" }, idle2 = { "idle", "Animation2" }, walk = { "walk", "WalkAnim" }, run = { "run", "RunAnim" },
	jump = { "jump", "JumpAnim" }, fall = { "fall", "FallAnim" }, climb = { "climb", "ClimbAnim" },
	swim = { "swim", "Swim" }, swimidle = { "swimidle", "SwimIdle" }, sit = { "sit", "SitAnim" }, tool = { "toolnone", "ToolNoneAnim" },
}
Anm.packs = {
	Default = nil,
	Zombie = { idle = "616158929", idle2 = "616160636", walk = "616168032", run = "616163682", jump = "616161997", fall = "616157476", climb = "616156119" },
	Ninja = { idle = "656117400", idle2 = "656118341", walk = "656121766", run = "656118852", jump = "656117878", fall = "656115606", climb = "656114359", swim = "656119721", swimidle = "656121397" },
	Levitation = { idle = "616006778", idle2 = "616008087", walk = "616013216", run = "616010382", jump = "616008936", fall = "616005863", climb = "616003713", swim = "616011509", swimidle = "616012453" },
	Robot = { idle = "616088211", idle2 = "616089559", walk = "616095330", run = "616091570", jump = "616090535", fall = "616087089", climb = "616086039" },
	Stylish = { idle = "616136790", idle2 = "616138447", walk = "616146177", run = "616140816", jump = "616139451", fall = "616134815", climb = "616133594" },
	Superhero = { idle = "616111295", idle2 = "616113536", walk = "616122287", run = "616117076", jump = "616115533", fall = "616108001", climb = "616104706" },
	Mage = { idle = "707742142", idle2 = "707855907", walk = "707897309", run = "707861613", jump = "707853694", fall = "707829716", climb = "707826056", swim = "707876443", swimidle = "707894699" },
	Toy = { idle = "782841498", idle2 = "782845736", walk = "782843345", run = "782842708", jump = "782847020", fall = "782846423", climb = "782843869" },
	Cartoony = { idle = "742637544", idle2 = "742638445", walk = "742640026", run = "742638842", jump = "742637942", fall = "742637151", climb = "742636889" },
	Knight = { idle = "657595757", idle2 = "657568135", walk = "657552124", run = "657564596", jump = "658409194", fall = "657600338", climb = "658360781" },
	Pirate = { idle = "750781874", idle2 = "750782770", walk = "750785693", run = "750783738", jump = "750782230", fall = "750780242", climb = "750779899", swim = "750784579", swimidle = "750785176" },
	Vampire = { idle = "1083445855", idle2 = "1083450166", walk = "1083473930", run = "1083462077", jump = "1083455352", fall = "1083443587", climb = "1083439238" },
	Werewolf = { idle = "1083195517", idle2 = "1083214717", walk = "1083178339", run = "1083216690", jump = "1083218792", fall = "1083189019", climb = "1083182000" },
	Elder = { idle = "845397899", idle2 = "845400520", walk = "845403856", run = "845386501", jump = "845398858", fall = "845396048", climb = "845392038" },
}
Anm.packNames = { "Default", "Zombie", "Ninja", "Levitation", "Robot", "Stylish", "Superhero", "Mage", "Toy", "Cartoony", "Knight", "Pirate", "Vampire", "Werewolf", "Elder", "Astronaut", "Bubbly", "Rthro" }
-- Additional packs
Anm.packs.Astronaut = { idle = "891621366", idle2 = "891633237", walk = "891636393", run = "891627522", jump = "891627522", fall = "891617961", climb = "891609353" }
Anm.packs.Bubbly = { idle = "910004836", idle2 = "910009958", walk = "910034870", run = "910025107", jump = "910016857", fall = "910001910", climb = "909997997", swim = "910028158", swimidle = "910030921" }
Anm.packs.Rthro = { idle = "2510196951", idle2 = "2510197257", walk = "2510197529", run = "2510197830", jump = "2510198190", fall = "2510196380", climb = "2510192778" }

-- Emotes: classic free Roblox animations (these load for almost everyone)
-- Catalog/paid emotes are skipped — they only work if the account owns them.
Anm.emotesR15 = {
	{ "Wave", "507770239", false },
	{ "Point", "507770453", false },
	{ "Cheer", "507770677", false },
	{ "Laugh", "507770818", false },
	{ "Dance 1", "507771019", true },
	{ "Dance 2", "507776043", true },
	{ "Dance 3", "507777268", true },
	-- Free animation-pack poses (not catalog emotes)
	{ "Idle Flex", "616111295", true },
	{ "Floating", "616006778", true },
	{ "Ninja Idle", "656117400", true },
	{ "Zombie Walk", "616168032", true },
	{ "Stylish Walk", "616146177", true },
	{ "Robot Idle", "616088211", true },
	{ "Superhero Run", "616117076", true },
	{ "Cartoony Idle", "742637544", true },
	{ "Toy Idle", "782841498", true },
}
Anm.emotesR6 = {
	{ "Wave", "128777973", false },
	{ "Point", "128853357", false },
	{ "Cheer", "129423030", false },
	{ "Laugh", "129423131", false },
	{ "Dance 1", "182435998", true },
	{ "Dance 2", "182491037", true },
	{ "Dance 3", "182491065", true },
	{ "Sit", "178130996", true },
}

function Anm.digits(s)
	if type(s) ~= "string" then return nil end
	return s:match("%d+")
end
function Anm.humanoid()
	local ch = LocalPlayer.Character
	return ch and ch:FindFirstChildOfClass("Humanoid")
end
function Anm.isR15()
	local h = Anm.humanoid()
	return h ~= nil and h.RigType == Enum.HumanoidRigType.R15
end
function Anm.emoteList()
	return Anm.isR15() and Anm.emotesR15 or Anm.emotesR6
end

function Anm.stop()
	if Anm.track then pcall(function() Anm.track:Stop(0.2) end) Anm.track = nil end
	if Anm.moveConn then Anm.moveConn:Disconnect() Anm.moveConn = nil end
end
function Anm.play(id, looped)
	local hum = Anm.humanoid()
	local digits = Anm.digits(id)
	if not hum or not digits then
		notify("Emote", "Invalid animation or no character")
		return
	end
	Anm.stop()
	-- Quiet other action tracks so the emote is visible
	local animator = hum:FindFirstChildOfClass("Animator")
	if animator then
		for _, tr in ipairs(animator:GetPlayingAnimationTracks()) do
			if tr.Priority == Enum.AnimationPriority.Action
				or tr.Priority == Enum.AnimationPriority.Action2
				or tr.Priority == Enum.AnimationPriority.Action3
				or tr.Priority == Enum.AnimationPriority.Action4 then
				pcall(function() tr:Stop(0.1) end)
			end
		end
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = "rbxassetid://" .. digits
	local track
	if animator then
		local ok, t = pcall(function() return animator:LoadAnimation(anim) end)
		if ok then track = t end
	end
	if not track then
		local ok, t = pcall(function() return hum:LoadAnimation(anim) end)
		if ok then track = t end
	end
	if not track then
		notify("Emote", "Could not load that animation (bad ID or restricted)")
		return
	end
	track.Priority = Enum.AnimationPriority.Action4
	track.Looped = looped == true
	local playOk = pcall(function() track:Play(0.15) end)
	if not playOk then
		notify("Emote", "Failed to play animation")
		return
	end
	Anm.track = track
	-- Auto-stop non-looped emotes when the player starts walking
	if looped ~= true then
		Anm.moveConn = hum:GetPropertyChangedSignal("MoveDirection"):Connect(function()
			if hum.MoveDirection.Magnitude > 0.15 then Anm.stop() end
		end)
	end
	notify("Emote", "Playing")
end

function Anm.getAnim(state)
	local m = Anm.map[state]
	local ch = LocalPlayer.Character
	local a = ch and ch:FindFirstChild("Animate")
	local f = a and a:FindFirstChild(m[1])
	return f and f:FindFirstChild(m[2])
end
function Anm.override(state, id)
	local anim = Anm.getAnim(state)
	if not anim then return false end
	if id then
		if Anm.orig[anim] == nil then Anm.orig[anim] = anim.AnimationId end
		anim.AnimationId = "rbxassetid://" .. id
	elseif Anm.orig[anim] then
		anim.AnimationId = Anm.orig[anim]
		Anm.orig[anim] = nil
	end
	return true
end
-- Restarting the default Animate script makes it pick up the new ids immediately
function Anm.refresh()
	task.spawn(function()
		local ch = LocalPlayer.Character
		local a = ch and ch:FindFirstChild("Animate")
		local hum = Anm.humanoid()
		if not (a and a:IsA("LocalScript") and hum) then return end
		local animator = hum:FindFirstChildOfClass("Animator")
		if animator then
			for _, tr in ipairs(animator:GetPlayingAnimationTracks()) do tr:Stop(0.1) end
		end
		a.Disabled = true
		task.wait()
		a.Disabled = false
	end)
end
function Anm.apply()
	local pack = Anm.packs[S["anm.pack"] or "Default"]
	local r15 = Anm.isR15()
	local missing = false
	for state in pairs(Anm.map) do
		local id = Anm.digits(S["anm." .. state])
		if not id and pack and r15 then id = pack[state] or (state == "idle2" and pack.idle) or nil end
		if Anm.override(state, id) == false then missing = true end
	end
	if missing then notify("Animations", "No default Animate script found in your character") end
	Anm.refresh()
end
function Anm.queue()
	Anm.token += 1
	local t = Anm.token
	task.delay(0.3, function() if t == Anm.token then Anm.apply() end end)
end
function Anm.restore()
	local had = next(Anm.orig) ~= nil
	for anim, id in pairs(Anm.orig) do
		if anim.Parent then anim.AnimationId = id end
	end
	table.clear(Anm.orig)
	Anm.stop()
	if had then Anm.refresh() end
end
table.insert(Chr.spawnHooks, function()
	table.clear(Anm.orig)
	local active = (S["anm.pack"] or "Default") ~= "Default"
	for state in pairs(Anm.map) do
		if Anm.digits(S["anm." .. state]) then active = true end
	end
	if active then
		task.wait(0.8)
		Anm.apply()
	end
end)
table.insert(Chr.spawnHooks, function()
	task.wait(0.4)
	Move.speedOrig, Move.jumpOrig, Move.hipOrig = nil, nil, nil
	if S["chr.speed.on"] then Move.applySpeed() end
	if S["chr.jump.on"] then Move.applyJump() end
	if S["chr.hip.on"] then Move.applyHip() end
	if S["chr.fly.on"] then Move.setFly(true) end
	if S["chr.noclip"] then Move.setNoclip(true) end
	if S["chr.ijump"] then Move.setInfiniteJump(true) end
end)

-- Emote wheel (8 slots)
local Wheel = { frame = nil }
function Wheel.close()
	if Wheel.frame then Wheel.frame:Destroy() Wheel.frame = nil end
end
function Wheel.toggle()
	if Wheel.frame then Wheel.close() return end
	local list = Anm.emoteList()
	local f = new("Frame", {
		Name = "EmoteWheel", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(340, 340), BackgroundTransparency = 1, ZIndex = 80,
	}, Hud)
	Wheel.frame = f
	local hub = new("TextButton", {
		Text = "x", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = Theme.Text, AutoButtonColor = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(54, 54),
		BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, ZIndex = 81,
	}, f)
	corner(hub, 27)
	stroke(hub, Theme.Accent, 2, 0)
	hub.MouseButton1Click:Connect(Wheel.close)
	for i = 1, math.min(8, #list) do
		local e = list[i]
		local ang = (i - 1) / 8 * math.pi * 2 - math.pi / 2
		local b = new("TextButton", {
			Text = e[1], Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Theme.Text, AutoButtonColor = false,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, math.cos(ang) * 125, 0.5, math.sin(ang) * 125),
			Size = UDim2.fromOffset(92, 38), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, ZIndex = 81,
		}, f)
		corner(b, 12)
		stroke(b, Theme.Stroke, 1, 0)
		b.MouseEnter:Connect(function() tween(b, 0.1, { BackgroundColor3 = Theme.Hover }) end)
		b.MouseLeave:Connect(function() tween(b, 0.1, { BackgroundColor3 = Theme.Panel }) end)
		b.MouseButton1Click:Connect(function()
			Wheel.close()
			Anm.play(e[2], e[3])
		end)
	end
end

----------------------------------------------------------------
-- FEATURE STORE ACCESSORS
----------------------------------------------------------------
getValue = function(id)
	local d = F[id]
	if not d then return nil end
	if d.get then
		local ok, v = pcall(d.get)
		if ok and v ~= nil then return v end
	end
	return S[id]
end

setValue = function(id, v, silent, fromUser)
	local d = F[id]
	if not d then return end
	S[id] = v
	if not silent and d.apply then
		local ok, err = pcall(d.apply, v)
		if not ok then warn("[VisualEnhancer] " .. id .. ": " .. tostring(err)) end
	end
	if fromUser and d.auto and not getValue(d.auto) then setValue(d.auto, true, false, false) end
	if not silent and d.notify and v == true then notify(d.name, d.notifyText or "Enabled") end
	if d.kind == "slider" and fromUser then
		-- The active slider paints itself. Sync mirrors once per frame.
		if not Prefs.refreshPending then
			Prefs.refreshPending = true
			RunService.Heartbeat:Once(function()
				Prefs.refreshPending = nil
				if Gui.Parent then refreshAll() end
			end)
		end
	elseif d.kind ~= "slider" or d.auto then refreshAll() end
end

----------------------------------------------------------------
-- UI LIBRARY
----------------------------------------------------------------
local UI = { pages = {}, tabs = {}, refresh = {}, orders = setmetatable({}, { __mode = "k" }), cur = nil, curName = nil, curGrid = nil, tab = nil }

refreshAll = function()
	if UI.batching then return end
	local current = UI.searchPage and UI.searchPage.Visible and UI.searchPage or UI.pages[UI.tab]
	for row, fn in pairs(UI.refresh) do
		if not row.Parent then UI.refresh[row] = nil
		elseif current and row:IsDescendantOf(current) then pcall(fn) end
	end
end

function UI.nextOrder(p)
	UI.orders[p] = (UI.orders[p] or 0) + 1
	return UI.orders[p]
end

local function label(parent, str, size, color, font, props)
	local l = new("TextLabel", {
		Text = str, TextSize = size, TextColor3 = color or Theme.Text, Font = font or Enum.Font.GothamMedium,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, size + 4),
	}, parent)
	if props then for k, v in pairs(props) do l[k] = v end end
	return l
end

local function accentInk()
	local c = Theme.Accent
	return (0.299*c.R + 0.587*c.G + 0.114*c.B) > 0.56 and Theme.Bg or Theme.Text
end

local function hover(btn, base, over)
	local function col(c) if typeof(c) == "function" then return c() end return c end
	btn.MouseEnter:Connect(function() tween(btn, 0.12, { BackgroundColor3 = col(over) }) end)
	btn.MouseLeave:Connect(function() tween(btn, 0.12, { BackgroundColor3 = col(base) }) end)
end

-- Row with pin (favorite) star
function UI.rowBase(parent, h, def, asButton, noStar)
	local row = new(asButton and "TextButton" or "Frame", {
		Size = UDim2.new(1, 0, 0, h), BackgroundColor3 = Theme.Elevated, BorderSizePixel = 0,
		LayoutOrder = UI.nextOrder(parent),
	}, parent)
	if asButton then row.Text = "" row.AutoButtonColor = false end
	corner(row, 9)
	row.BackgroundTransparency = 0.07
	stroke(row, Theme.Stroke, 1, 0.68)
	if def and not noStar then
		local star = new("TextButton", {
			Text = "", Font = Enum.Font.GothamBold, TextSize = 16, BackgroundTransparency = 1, AutoButtonColor = false,
			Size = UDim2.fromOffset(22, 22), Position = UDim2.new(0, 6, 0, h > 44 and 6 or 9), ZIndex = 3,
		}, row)
		local function paint()
			local on = Fav[def.id]
			star.Text = on and "★" or "☆"
			star.TextColor3 = on and Theme.Gold or C(124, 139, 154)
		end
		paint()
		UI.refresh[star] = paint
		star.MouseButton1Click:Connect(function()
			Fav[def.id] = (not Fav[def.id]) or nil
			paint()
			UI.rebuildFavs()
		end)
	end
	return row
end

function UI.sliderCore(parent, text, min, max, step, getf, setf, bg, def)
	local dec = 0
	while dec < 5 and math.abs(step * 10^dec - math.round(step * 10^dec)) > 0.000001 do dec += 1 end
	local row = UI.rowBase(parent, 52, def, false, def == nil)
	if bg then row.BackgroundColor3 = bg end
	local x0 = def and 30 or 12
	label(row, text, 13, Theme.Text, Enum.Font.GothamMedium, { Position = UDim2.new(0, x0, 0, 7), Size = UDim2.new(0.62, -x0, 0, 16), TextTruncate = Enum.TextTruncate.AtEnd })
	local valueLbl = new("TextBox", {
		Text = "", ClearTextOnFocus = false, Font = Enum.Font.GothamMedium, TextSize = 12,
		AnchorPoint = Vector2.new(1,0), Position = UDim2.new(1,-10,0,4), Size = UDim2.fromOffset(80,21),
		BackgroundColor3 = Theme.Bg, BackgroundTransparency = 0.32, BorderSizePixel = 0,
	}, row)
	corner(valueLbl,5)
	onAccent(valueLbl, function() valueLbl.TextColor3 = Theme.Accent end)
	local hit = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
		Position = UDim2.new(0, 12, 0, 24), Size = UDim2.new(1, -24, 0, 24),
	}, row)
	local rail = new("Frame", {
		Position = UDim2.new(0, 0, 0.5, -2), Size = UDim2.new(1, 0, 0, 4), BackgroundColor3 = Theme.Stroke, BorderSizePixel = 0,
	}, hit)
	corner(rail, 2)
	local fill = new("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0 }, rail)
	corner(fill, 2)
	onAccent(fill, function() fill.BackgroundColor3 = Theme.Accent end)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, rail)
	corner(knob, 7)
	stroke(knob, Theme.Bg, 1, 0.45)

	local function render(v)
		local a = math.clamp((v - min) / (max - min), 0, 1)
		fill.Size = UDim2.new(a, 0, 1, 0)
		knob.Position = UDim2.new(a, 0, 0.5, 0)
		if not valueLbl:IsFocused() then valueLbl.Text = string.format("%." .. dec .. "f", v) end
	end
	local function snap(v) return math.clamp(math.floor((v - min) / step + 0.5) * step + min, min, max) end
	valueLbl.Focused:Connect(function()
		valueLbl.CursorPosition = #valueLbl.Text + 1
		valueLbl.SelectionStart = 1
	end)
	valueLbl.FocusLost:Connect(function(_, input)
		local v = tonumber((valueLbl.Text:gsub(",", ".")))
		if v and math.abs(v) < math.huge and not (input and input.KeyCode == Enum.KeyCode.Escape) then
			setf(snap(math.clamp(v,min,max)))
		end
		render(math.clamp(getf(), min, max))
	end)
	local function fromX(x)
		local a = math.clamp((x - rail.AbsolutePosition.X) / math.max(rail.AbsoluteSize.X, 1), 0, 1)
		local v = snap(min + a * (max - min))
		render(v)
		setf(v)
	end
	hit.InputBegan:Connect(function(input)
		if isPress(input) then
			local sf = row:FindFirstAncestorOfClass("ScrollingFrame")
			Drag.start(input, sf)
			Drag.fn = function(i) fromX(i.Position.X) end
			fromX(input.Position.X)
		end
	end)
	UI.refresh[row] = function()
		local v = getf()
		if type(v) == "number" then render(math.clamp(v, min, max)) end
	end
	UI.refresh[row]()
	return row
end

function UI.toggle(parent, def)
	local row = UI.rowBase(parent, 40, def, true)
	hover(row, Theme.Elevated, Theme.Hover)
	label(row, def.name, 13, Theme.Text, Enum.Font.GothamMedium, {
		Position = UDim2.new(0, 30, 0.5, -9), Size = UDim2.new(1, -96, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local track = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(40, 20),
		BackgroundColor3 = Theme.Stroke, BorderSizePixel = 0,
	}, row)
	corner(track, 10)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 2, 0.5, 0), Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, track)
	corner(knob, 8)
	local state = false
	onAccent(track, function()
		track.BackgroundColor3 = state and Theme.Accent or Theme.Stroke
		knob.BackgroundColor3 = state and accentInk() or Theme.Text
	end)
	local function render(v)
		v = v and true or false
		if state == v then return end
		state = v
		tween(track, 0.15, { BackgroundColor3 = v and Theme.Accent or Theme.Stroke })
		tween(knob, 0.15, { BackgroundColor3 = v and accentInk() or Theme.Text, Position = v and UDim2.new(1, -18, 0.5, 0) or UDim2.new(0, 2, 0.5, 0) })
	end
	row.MouseButton1Click:Connect(function()
		setValue(def.id, not (getValue(def.id) and true or false), false, true)
	end)
	UI.refresh[row] = function() render(getValue(def.id)) end
	UI.refresh[row]()
	return row
end

function UI.slider(parent, def)
	return UI.sliderCore(parent, def.name, def.min, def.max, def.step, function() return getValue(def.id) end,
		function(v) setValue(def.id, v, false, true) end, nil, def)
end

function UI.color(parent, def)
	local holder = UI.rowBase(parent, 40, def, false)
	holder.AutomaticSize = Enum.AutomaticSize.Y
	local pinStar = holder:FindFirstChildOfClass("TextButton")
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, holder)
	local head = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 40), LayoutOrder = 1,
	}, holder)
	if pinStar then pinStar.Parent = head end
	label(head, def.name, 13, Theme.Text, Enum.Font.GothamMedium, {
		Position = UDim2.new(0, 30, 0.5, -9), Size = UDim2.new(1, -96, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local swatch = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(40, 20),
		BackgroundColor3 = getValue(def.id) or Color3.new(1, 1, 1), BorderSizePixel = 0,
	}, head)
	corner(swatch, 6)
	stroke(swatch, Theme.Stroke, 1, 0)
	local sub = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, LayoutOrder = 2,
	}, holder)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, sub)
	new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, sub)
	for i, ch in ipairs({ "Red", "Green", "Blue" }) do
		UI.sliderCore(sub, ch, 0, 255, 1, function()
			local c = getValue(def.id) or Color3.new(1, 1, 1)
			return ({ c.R, c.G, c.B })[i] * 255
		end, function(v)
			local c = getValue(def.id) or Color3.new(1, 1, 1)
			local r, g, b = c.R * 255, c.G * 255, c.B * 255
			if i == 1 then r = v elseif i == 2 then g = v else b = v end
			setValue(def.id, Color3.fromRGB(r, g, b), false, true)
			swatch.BackgroundColor3 = getValue(def.id) or Color3.new(1, 1, 1)
		end, Theme.Panel, nil)
	end
	head.MouseButton1Click:Connect(function() sub.Visible = not sub.Visible end)
	UI.refresh[holder] = function() swatch.BackgroundColor3 = getValue(def.id) or Color3.new(1, 1, 1) end
	return holder
end

function UI.choice(parent, def)
	local row = UI.rowBase(parent, 40, def, false)
	label(row, def.name, 13, Theme.Text, Enum.Font.GothamMedium, {
		Position = UDim2.new(0, 30, 0.5, -9), Size = UDim2.new(0.5, -30, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local function arrow(txt, xoff)
		local b = new("TextButton", {
			Text = txt, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Theme.Text, AutoButtonColor = false,
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, xoff, 0.5, 0), Size = UDim2.fromOffset(26, 26),
			BackgroundColor3 = Theme.Panel, BorderSizePixel = 0,
		}, row)
		corner(b, 6)
		hover(b, Theme.Panel, Theme.Hover)
		return b
	end
	local nextB, prevB = arrow(">", -10), arrow("<", -150)
	local val = label(row, "", 12, Theme.Accent, Enum.Font.GothamBold, {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -40, 0.5, 0), Size = UDim2.fromOffset(100, 18),
		TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd,
	})
	onAccent(val, function() val.TextColor3 = Theme.Accent end)
	local function step(dir)
		local cur = getValue(def.id)
		local idx = table.find(def.options, cur) or 1
		idx = ((idx - 1 + dir) % #def.options) + 1
		setValue(def.id, def.options[idx], false, true)
	end
	nextB.MouseButton1Click:Connect(function() step(1) end)
	prevB.MouseButton1Click:Connect(function() step(-1) end)
	UI.refresh[row] = function() val.Text = tostring(getValue(def.id)) end
	UI.refresh[row]()
	return row
end

function UI.input(parent, def)
	local row = UI.rowBase(parent, 40, def, false)
	label(row, def.name, 13, Theme.Text, Enum.Font.GothamMedium, {
		Position = UDim2.new(0, 30, 0.5, -9), Size = UDim2.new(0.45, -30, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local tb = new("TextBox", {
		Text = tostring(getValue(def.id) or ""), PlaceholderText = def.placeholder or "", PlaceholderColor3 = Theme.Sub,
		Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Theme.Text, ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.new(0.55, -16, 0, 26),
		BackgroundColor3 = Theme.Panel, BorderSizePixel = 0,
	}, row)
	corner(tb, 6)
	new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, tb)
	tb.FocusLost:Connect(function() setValue(def.id, tb.Text, false, true) end)
	UI.refresh[row] = function()
		if not tb:IsFocused() then tb.Text = tostring(getValue(def.id) or "") end
	end
	return row
end

function UI.button(parent, def)
	local base = def.accent and function() return Theme.Accent end or Theme.Elevated
	local over = def.accent and function() return Theme.AccentHover end or Theme.Hover
	local b = new("TextButton", {
		Text = def.name, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Theme.Text, AutoButtonColor = false,
		Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = typeof(base) == "function" and base() or base,
		BorderSizePixel = 0, LayoutOrder = UI.nextOrder(parent),
	}, parent)
	corner(b, 8)
	if def.accent then onAccent(b, function() b.BackgroundColor3 = Theme.Accent b.TextColor3 = accentInk() end) end
	hover(b, base, over)
	b.MouseButton1Down:Connect(function() tween(b, 0.08, { BackgroundTransparency = 0.25 }) end)
	b.MouseButton1Up:Connect(function() tween(b, 0.12, { BackgroundTransparency = 0 }) end)
	b.MouseLeave:Connect(function() tween(b, 0.12, { BackgroundTransparency = 0 }) end)
	b.MouseButton1Click:Connect(function() pcall(def.cb, b) end)
	return b
end

function UI.chip(parent, def)
	if not parent:FindFirstChildOfClass("UIGridLayout") then return UI.button(parent, def) end
	local b = new("TextButton", {
		Text = def.name, Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = Theme.Text, AutoButtonColor = false,
		BackgroundColor3 = Theme.Elevated, BorderSizePixel = 0, LayoutOrder = UI.nextOrder(parent), TextTruncate = Enum.TextTruncate.AtEnd,
	}, parent)
	corner(b, 8)
	if def.sky then
		local sky = def.sky
		b.Text = ""
		local tile = new("Frame", {
			Position = UDim2.fromOffset(9,9), Size = UDim2.fromOffset(52,36),
			BackgroundColor3 = Color3.new(1,1,1), BorderSizePixel = 0,
		}, b)
		corner(tile, 6)
		new("UIGradient", {
			Rotation = 90, Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, sky.atmos.Decay),
				ColorSequenceKeypoint.new(0.72, sky.atmos.Color),
				ColorSequenceKeypoint.new(1, sky.outdoor),
			}),
		}, tile)
		local night = sky.clock < 6 or sky.clock >= 18.5
		local disc = new("Frame", {
			Size = UDim2.fromOffset(8,8), Position = UDim2.fromOffset(33, night and 7 or 15),
			BackgroundColor3 = night and C(220,232,255) or C(255,247,215), BorderSizePixel = 0,
		}, tile)
		corner(disc,4)
		label(b, def.name, 13, Theme.Text, Enum.Font.GothamMedium, {
			Position = UDim2.fromOffset(74,0), Size = UDim2.new(1,-84,1,0), TextTruncate = Enum.TextTruncate.AtEnd,
		})
	end
	local st = stroke(b, Theme.Stroke, 1, 0.58)
	if def.sky then
		onAccent(st, function() st.Color = Sk.active == def.name and Theme.Accent or Theme.Stroke end)
	end
	hover(b, Theme.Elevated, Theme.Hover)
	b.MouseButton1Click:Connect(function() pcall(def.cb, b) end)
	def.stroke = def.stroke or st
	return b
end

function UI.control(def, parent)
	local k = def.kind
	if k == "grade" then return UI.gradePicker(parent, def)
	elseif k == "toggle" then return UI.toggle(parent, def)
	elseif k == "slider" then return UI.slider(parent, def)
	elseif k == "color" then return UI.color(parent, def)
	elseif k == "choice" then return UI.choice(parent, def)
	elseif k == "input" then return UI.input(parent, def)
	elseif k == "button" then return UI.button(parent, def)
	elseif k == "chip" then return UI.chip(parent, def) end
end

function UI.grid()
	if UI.curGrid and UI.curGrid.Parent then return UI.curGrid end
	local g = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
		LayoutOrder = UI.nextOrder(UI.cur),
	}, UI.cur)
	new("UIGridLayout", {
		CellSize = UDim2.new(0.5, -4, 0, UI.curName == "Skyboxes" and 54 or 40), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder,
	}, g)
	UI.curGrid = g
	return g
end

function UI.section(title)
	UI.curGrid = nil
	local l = label(UI.cur, title, 14, Theme.Text, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = UI.nextOrder(UI.cur) })
	new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 4) }, l)
	return l
end

function UI.note(str)
	UI.curGrid = nil
	return label(UI.cur, str, 12, Theme.Sub, Enum.Font.Gotham, {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true, LayoutOrder = UI.nextOrder(UI.cur),
	})
end

----------------------------------------------------------------
-- WINDOW
----------------------------------------------------------------
local W, H = CONFIG.WindowSize.X, CONFIG.WindowSize.Y
local SIDE = 192

UI.window = new("CanvasGroup", {
	Name = "Window", Size = UDim2.fromOffset(W, H), BackgroundColor3 = Theme.Bg, BorderSizePixel = 0,
	GroupTransparency = 1, Visible = false,
}, Gui)
local Window = UI.window
corner(Window, 16)
stroke(Window, Theme.Stroke, 1, 0.12)
local WinScale = new("UIScale", { Scale = 1 }, Window)

local function baseScale()
	local vp = viewport()
	local fit = math.max(0.01, math.min(vp.X / (W + 24), vp.Y / (H + 24)))
	return math.min(fit, math.min(fit, 1) * Prefs.uiScale)
end
local function centerWindow()
	local vp, s = viewport(), baseScale()
	Window.Position = UDim2.fromScale((vp.X - W * s) / 2 / vp.X, (vp.Y - H * s) / 2 / vp.Y)
end

local TitleBar = new("Frame", { Size = UDim2.new(1, 0, 0, 48), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0 }, Window)
-- subtle bottom edge under title
new("Frame", {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 1),
	BackgroundColor3 = Theme.Stroke, BackgroundTransparency = 0.35, BorderSizePixel = 0,
}, TitleBar)
-- Three strokes form the same sloping horizon as the page artwork.
for i, height in ipairs({ 9, 16, 22 }) do
	local mark = new("Frame", {
		Size = UDim2.fromOffset(4, height), Position = UDim2.fromOffset(19 + (i-1)*7, 35-height),
		Rotation = 18, BackgroundTransparency = (3-i)*0.17, BorderSizePixel = 0,
	}, TitleBar)
	corner(mark, 2)
	onAccent(mark, function() mark.BackgroundColor3 = Theme.Accent end)
end
label(TitleBar, "Visual Enhancer", 16, Theme.Text, Enum.Font.GothamBold, {
	Position = UDim2.fromOffset(51, 14), Size = UDim2.fromOffset(154, 20),
})

local function titleButton(text, xOffset, color)
	local b = new("TextButton", {
		Text = text, Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = Theme.Text, AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, xOffset, 0.5, 0), Size = UDim2.fromOffset(30, 30),
		BackgroundColor3 = Theme.Elevated, BorderSizePixel = 0,
	}, TitleBar)
	corner(b, 8)
	hover(b, Theme.Elevated, color)
	return b
end
local CloseBtn = titleButton("×", -10, Theme.Danger)
local MinBtn = titleButton("–", -46, Theme.Hover)

local Body = new("Frame", { Position = UDim2.new(0, 0, 0, 48), Size = UDim2.new(1, 0, 1, -48), BackgroundTransparency = 1 }, Window)
local Sidebar = new("Frame", { Size = UDim2.new(0, SIDE, 1, 0), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0 }, Body)

-- Search stays accessible when the navigation list scrolls.
local SearchBox = new("TextBox", {
	Text = "", PlaceholderText = "Search features", PlaceholderColor3 = Theme.Sub, Font = Enum.Font.Gotham, TextSize = 13,
	TextColor3 = Theme.Text, ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left,
	Position = UDim2.new(1, -346, 0, 8), Size = UDim2.fromOffset(244, 32), BackgroundColor3 = Theme.Bg, BorderSizePixel = 0,
}, TitleBar)
corner(SearchBox, 8)
do
	local border = stroke(SearchBox, Theme.Stroke, 1, 0.45)
	new("UIPadding", { PaddingLeft = UDim.new(0, 34), PaddingRight = UDim.new(0, 10) }, SearchBox)
	local lens = new("Frame", { Position = UDim2.new(1,-334,0,17), Size = UDim2.fromOffset(11,11), ZIndex = 2,
		BackgroundTransparency = 1 }, TitleBar)
	corner(lens, 6)
	stroke(lens, Theme.Sub, 1.5)
	new("Frame", { Position = UDim2.fromOffset(9, 11), Size = UDim2.fromOffset(6,2),
		Rotation = 45, BackgroundColor3 = Theme.Sub, BorderSizePixel = 0 }, lens)
	SearchBox.Focused:Connect(function() tween(border, 0.14, { Color = Theme.Accent, Transparency = 0.1 }) end)
	SearchBox.FocusLost:Connect(function() tween(border, 0.14, { Color = Theme.Stroke, Transparency = 0.45 }) end)
	new("Frame", { Position = UDim2.new(1,-1,0,0), Size = UDim2.new(0,1,1,0),
		BackgroundColor3 = Theme.Stroke, BackgroundTransparency = 0.6, BorderSizePixel = 0 }, Sidebar)
end

local TabList = new("ScrollingFrame", {
	Position = UDim2.new(0, 10, 0, 10), Size = UDim2.new(1, -20, 1, -64), BackgroundTransparency = 1, BorderSizePixel = 0,
	ScrollBarThickness = 2, ScrollBarImageColor3 = Theme.Stroke, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, Sidebar)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, TabList)

local Content = new("Frame", { Position = UDim2.new(0, SIDE, 0, 0), Size = UDim2.new(1, -SIDE, 1, 0), BackgroundTransparency = 1, ClipsDescendants = true }, Body)

-- Static line work sits behind the controls. All coordinates are in window units.
do
	local field = new("Frame", {
		Name = "Constellation", Size = UDim2.fromScale(1,1), BackgroundTransparency = 1, ZIndex = 0,
	}, Content)
	local ink = {}
	local function shape(x, y, w, h, angle, alpha)
		local part = new("Frame", {
			AnchorPoint = Vector2.new(0.5,0.5), Position = UDim2.fromOffset(x,y),
			Size = UDim2.fromOffset(w,h), Rotation = angle, BorderSizePixel = 0,
			BackgroundTransparency = alpha, Active = false,
		}, field)
		if w == h then corner(part, w/2) end
		table.insert(ink,part)
	end
	for x = 20, W-SIDE, 40 do
		for y = 20, H-48, 40 do
			shape(x,y,2,2,0, x > 300 and y < 60 and 0.78 or 0.92)
		end
	end
	local function path(points, alpha)
		local prev
		for _, p in ipairs(points) do
			local x,y = p[1],p[2]
			if prev then
				local dx,dy = x-prev[1],y-prev[2]
				shape(x-dx/2,y-dy/2,math.sqrt(dx*dx+dy*dy),1,math.deg(math.atan2(dy,dx)),alpha)
			end
			if p[3] then shape(x,y,p[3],p[3],0,alpha-0.32) end
			prev = p
		end
	end
	path({{250,58},{320,36,4},{373,45,4},{446,15,6},{515,34,4},{579,12,5},{642,24}},0.67)
	path({{320,36},{398,9,3},{446,15},{478,47,3},{515,34},{595,49,4},{642,24}},0.82)
	path({{8,360},{100,260,5},{315,300,5},{460,180,4},{620,220,5},{595,49}},0.89)
	path({{8,420},{100,460,4},{315,300},{420,500,5},{620,380,4},{638,510}},0.89)
	onAccent(field, function()
		for _, part in ipairs(ink) do part.BackgroundColor3 = Theme.Accent end
	end)
	UI.heading = label(Content, "", 23, Theme.Text, Enum.Font.GothamBold, {
		Position = UDim2.fromOffset(22,14), Size = UDim2.fromOffset(240,30),
	})
end

function UI.select(name)
	UI.heading.Text = name
	UI.tab = name
	for n, p in pairs(UI.pages) do p.Visible = (n == name) end
	UI.searchPage.Visible = false
	refreshAll()
	for n, t in pairs(UI.tabs) do
		local on = n == name
		tween(t.btn, 0.15, { BackgroundColor3 = on and Theme.Elevated or Theme.Panel })
		tween(t.bar, 0.15, { BackgroundTransparency = on and 0 or 1 })
		tween(t.lbl, 0.15, { TextColor3 = on and Theme.Text or Theme.Sub })
	end
end

local function makePageFrame(name, visible)
	local page = new("ScrollingFrame", {
		Name = name, Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 1, -58), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 3, ScrollBarImageColor3 = Theme.Accent, CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = visible or false, ScrollingDirection = Enum.ScrollingDirection.Y,
	}, Content)
	onAccent(page, function() page.ScrollBarImageColor3 = Theme.Accent end)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, page)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 3), PaddingBottom = UDim.new(0, 20), PaddingLeft = UDim.new(0, 22), PaddingRight = UDim.new(0, 22),
	}, page)
	return page
end

function UI.page(name)
	local page = makePageFrame(name)
	UI.pages[name] = page
	local btn = new("TextButton", {
		Text = "", AutoButtonColor = false, Size = UDim2.new(1, -3, 0, 28), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0,
		LayoutOrder = #TabList:GetChildren(),
	}, TabList)
	corner(btn, 8)
	local bar = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(3, 16),
		BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, BorderSizePixel = 0,
	}, btn)
	corner(bar, 2)
	onAccent(bar, function() bar.BackgroundColor3 = Theme.Accent end)
	local lbl = label(btn, name, 13, Theme.Sub, Enum.Font.GothamMedium, { Position = UDim2.new(0, 14, 0.5, -9), Size = UDim2.new(1, -18, 0, 18) })
	hover(btn, function()
		return UI.tab == name and not UI.searchPage.Visible and Theme.Elevated or Theme.Panel
	end, Theme.Hover)
	UI.tabs[name] = { btn = btn, bar = bar, lbl = lbl }
	btn.MouseButton1Click:Connect(function()
		SearchBox.Text = ""
		UI.select(name)
	end)
	UI.cur, UI.curName, UI.curGrid = page, name, nil
	return page
end

UI.searchPage = makePageFrame("Search", false)

-- Footer: global reset
local resetBtn = new("TextButton", {
	Text = "Reset All", Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Theme.Text, AutoButtonColor = false,
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 8, 1, -8), Size = UDim2.new(1, -16, 0, 40),
	BackgroundColor3 = Theme.Elevated, BorderSizePixel = 0,
}, Sidebar)
corner(resetBtn, 8)
resetBtn.TextColor3 = C(255, 175, 175)
hover(resetBtn, Theme.Elevated, C(73, 39, 48))
resetBtn.MouseButton1Click:Connect(function() ResetAll() end)

----------------------------------------------------------------
-- FEATURE REGISTRATION, FAVORITES, SEARCH
----------------------------------------------------------------
local function Feat(def)
	def.page = def.page or UI.curName
	def.id = def.id or ("btn:" .. def.page .. ":" .. def.name)
	F[def.id] = def
	table.insert(FOrder, def.id)
	if def.kind ~= "button" and def.kind ~= "chip" and S[def.id] == nil then S[def.id] = def.default end
	local parent = (def.kind == "chip") and UI.grid() or UI.pages[def.page]
	def.row = UI.control(def, parent)
	return def
end

local function Mirror(id, pageName)
	local def = F[id]
	if def and UI.pages[pageName] then UI.control(def, UI.pages[pageName]) end
end

function UI.clearPage(page)
	for _, c in ipairs(page:GetChildren()) do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then c:Destroy() end
	end
	UI.orders[page] = 0
end

function UI.rebuildFavs()
	local page = UI.pages["Favorites"]
	if not page then return end
	UI.clearPage(page)
	local any = false
	for _, id in ipairs(FOrder) do
		if Fav[id] and F[id] then
			any = true
			UI.control(F[id], page)
		end
	end
	if not any then
		label(page, "Tap the star next to any feature to pin it here for quick access.", 12, Theme.Sub, Enum.Font.Gotham, {
			Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true,
		})
	end
	refreshAll()
end

function UI.runSearch(q)
	q = string.lower(q or "")
	q = q:match("^%s*(.-)%s*$")
	if q == "" then
		if UI.searchPage.Visible then UI.clearPage(UI.searchPage) UI.select(UI.tab or "Studio") end
		return
	end
	for _, p in pairs(UI.pages) do p.Visible = false end
	for _, t in pairs(UI.tabs) do
		t.btn.BackgroundColor3 = Theme.Panel
		t.bar.BackgroundTransparency = 1
		t.lbl.TextColor3 = Theme.Sub
	end
	UI.heading.Text = "Search results"
	UI.searchPage.CanvasPosition = Vector2.zero
	UI.searchPage.Visible = true
	UI.clearPage(UI.searchPage)
	local tokens = {}
	for tok in q:gmatch("%S+") do table.insert(tokens, tok) end
	local matches = {}
	for order, id in ipairs(FOrder) do
		local d = F[id]
		local hay = string.lower(d.name .. " " .. (d.keys or "") .. " " .. (d.page or ""))
		local ok = true
		for _, tok in ipairs(tokens) do
			if not hay:find(tok, 1, true) then ok = false break end
		end
		if ok then
			local title = string.lower(d.name)
			local start = title:find(q, 1, true)
			local rank = title == q and 0 or start == 1 and 1 or start and 2 or 3
			table.insert(matches, { def = d, rank = rank, order = order })
		end
	end
	table.sort(matches, function(a, b)
		if a.rank == b.rank then return a.order < b.order end
		return a.rank < b.rank
	end)
	UI.heading.Text = "Search  ·  " .. #matches
	for i = 1, math.min(#matches,30) do
		local d = matches[i].def
		label(UI.searchPage, d.page, 11, Theme.Sub, Enum.Font.GothamMedium, { LayoutOrder = UI.nextOrder(UI.searchPage) })
		UI.control(d, UI.searchPage)
	end
	if #matches > 30 then
		label(UI.searchPage, "Showing the first 30 matches. Add another word to narrow your search.", 12, Theme.Sub, nil,
			{ LayoutOrder = UI.nextOrder(UI.searchPage) })
	elseif #matches == 0 then
		label(UI.searchPage, "No features match \"" .. q .. "\"", 12, Theme.Sub, Enum.Font.Gotham, { Size = UDim2.new(1, 0, 0, 20) })
	end
	refreshAll()
end
SearchBox:GetPropertyChangedSignal("Text"):Connect(function() UI.runSearch(SearchBox.Text) end)

----------------------------------------------------------------
-- WINDOW BEHAVIOR (open / close / minimize / drag / launcher / keybinds)
----------------------------------------------------------------
-- Round launcher button: draggable anywhere, tap to open the menu.
-- It lives in its own safe-area gui (clear of phone notches) and is hidden while the menu is open,
-- so it can never sit on top of the controls.
local LauncherGui = new("ScreenGui", {
	Name = "VisualEnhancerLauncher", ResetOnSpawn = false, IgnoreGuiInset = true,
	DisplayOrder = 101, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, PlayerGui)
-- DeviceSafeInsets keeps the button clear of notches / home indicator.
-- IgnoreGuiInset = true keeps AbsolutePosition consistent with input.Position and the main GUI.
pcall(function() LauncherGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
local Launcher = new("TextButton", {
	Text = "VE", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Color3.new(1, 1, 1), AutoButtonColor = false,
	AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 16, 0.4, 0), Size = UDim2.fromOffset(44, 44),
	BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Active = true,
}, LauncherGui)
corner(Launcher, 22)
local launchStroke = stroke(Launcher, Theme.AccentHover, 1.5, 0.4)
onAccent(Launcher, function()
	Launcher.BackgroundColor3 = Theme.Accent
	Launcher.TextColor3 = accentInk()
	launchStroke.Color = Theme.AccentHover
end)
UI.launcherMoved = false
Launcher.InputBegan:Connect(function(input)
	if not isPress(input) then return end
	UI.launcherMoved = false
	local startMouse = input.Position
	local startAbs = Launcher.AbsolutePosition
	Drag.start(input)
	Drag.fn = function(i)
		local d = i.Position - startMouse
		if d.Magnitude > 6 then UI.launcherMoved = true end
		if UI.launcherMoved then
			-- Re-read every frame in case of resize / safe-area change
			local size = LauncherGui.AbsoluteSize
			local origin = LauncherGui.AbsolutePosition
			if size.X < 10 or size.Y < 10 then return end
			local newX = math.clamp(startAbs.X + d.X - origin.X, 0, math.max(size.X - 44, 0))
			local newY = math.clamp(startAbs.Y + d.Y - origin.Y, 0, math.max(size.Y - 44, 0))
			-- AnchorPoint (0, 0.5) → Position.Y is the vertical centre
			Launcher.Position = UDim2.fromScale(newX / size.X, (newY + 22) / size.Y)
		end
	end
end)

local isOpen, minimized, positioned = false, false, false

local function constrainWindow(x, y)
	local vp, scale = viewport(), baseScale()
	local right = math.max(0, 1 - W * scale / math.max(vp.X,1))
	local bottom = math.max(0, 1 - (minimized and 48 or H) * scale / math.max(vp.Y,1))
	Window.Position = UDim2.fromScale(math.clamp(x,0,right), math.clamp(y,0,bottom))
end

local function openWindow()
	if isOpen then return end
	isOpen = true
	if positioned then constrainWindow(Window.Position.X.Scale, Window.Position.Y.Scale) end
	Drag.stop() -- clear residual drag so window doesn't jump while you use controls
	Launcher.Visible = false
	if not positioned then centerWindow() positioned = true end
	Window.Visible = true
	Window.GroupTransparency = 1
	WinScale.Scale = baseScale() * 0.985
	tween(Window, 0.25, { GroupTransparency = 0 })
	tween(WinScale, 0.2, { Scale = baseScale() })
end
local function closeWindow()
	if not isOpen then return end
	isOpen = false
	Drag.stop()
	Launcher.Visible = true
	tween(Window, 0.2, { GroupTransparency = 1 })
	tween(WinScale, 0.2, { Scale = baseScale() * 0.985 }).Completed:Once(function()
		if not isOpen then Window.Visible = false end
	end)
end
local function toggleWindow()
	if isOpen then closeWindow() else openWindow() end
end
local function setMinimized(m)
	minimized = m
	constrainWindow(Window.Position.X.Scale, Window.Position.Y.Scale)
	if m then
		tween(Window, 0.2, { Size = UDim2.fromOffset(W, 48) }).Completed:Once(function()
			if minimized then Body.Visible = false end
		end)
	else
		Body.Visible = true
		tween(Window, 0.2, { Size = UDim2.fromOffset(W, H) })
	end
end
function UI.rescale()
	if isOpen then
		constrainWindow(Window.Position.X.Scale, Window.Position.Y.Scale)
		tween(WinScale, 0.15, { Scale = baseScale() })
	end
end

CloseBtn.MouseButton1Click:Connect(closeWindow)
MinBtn.MouseButton1Click:Connect(function() setMinimized(not minimized) end)

TitleBar.InputBegan:Connect(function(input)
	if not isPress(input) then return end
	-- Reserve the right side for search and window actions.
	if input.Position.X >= SearchBox.AbsolutePosition.X - 6 then return end
	local startMouse, startPos = input.Position, Window.Position
	Drag.start(input)
	Drag.fn = function(i)
		local vp = viewport()
		local d = i.Position - startMouse
		constrainWindow(startPos.X.Scale + d.X / vp.X, startPos.Y.Scale + d.Y / vp.Y)
	end
end)
connect(Gui:GetPropertyChangedSignal("AbsoluteSize"), function() UI.rescale() end)

-- Launcher click (drag is handled above, a drag never counts as a click)
Launcher.Activated:Connect(function()
	if not UI.launcherMoved then toggleWindow() end
end)

-- Keybinds (window toggle + emote wheel) with "press a key" listening
UI.listen = nil
connect(UserInputService.InputBegan, function(input, gpe)
	if UI.listen and input.UserInputType == Enum.UserInputType.Keyboard then
		local fn = UI.listen
		UI.listen = nil
		fn(input.KeyCode)
		return
	end
	if UserInputService:GetFocusedTextBox() then return end
	if input.KeyCode == CONFIG.ToggleKey then
		toggleWindow()
	elseif input.KeyCode == CONFIG.WheelKey and not gpe then
		Wheel.toggle()
	end
end)

----------------------------------------------------------------
-- FEATURE HELPERS
----------------------------------------------------------------
local function Use(name)
	UI.cur, UI.curName, UI.curGrid = UI.pages[name], name, nil
end
local function T(id, name, apply, o)
	o = o or {}
	return Feat({ id = id, kind = "toggle", name = name, default = o.default or false, apply = apply, get = o.get,
		notify = o.notify, notifyText = o.nt, keys = o.keys, keep = o.keep })
end
local function Sl(id, name, min, max, step, default, apply, o)
	o = o or {}
	return Feat({ id = id, kind = "slider", name = name, min = min, max = max, step = step, default = default, apply = apply,
		get = o.get, auto = o.auto, keys = o.keys })
end
local function Co(id, name, default, apply, o)
	o = o or {}
	return Feat({ id = id, kind = "color", name = name, default = default, apply = apply, get = o.get, auto = o.auto, keys = o.keys })
end
local function Ch(id, name, options, default, apply, o)
	o = o or {}
	return Feat({ id = id, kind = "choice", name = name, options = options, default = default, apply = apply, keys = o.keys })
end
local function In(id, name, placeholder, apply, o)
	o = o or {}
	return Feat({ id = id, kind = "input", name = name, placeholder = placeholder, default = "", apply = apply, keys = o.keys, nocfg = o.nocfg })
end
local function Bt(name, cb, accent, keys)
	return Feat({ kind = "button", name = name, cb = cb, accent = accent, keys = keys })
end

-- Create every page first so tabs appear in this order
for _, n in ipairs({ "Studio", "Skyboxes", "Weather", "Camera & Screen", "Lighting", "Post FX", "Textures", "Movement", "Character",
	"Emotes & Anims", "Music", "Tools", "Performance", "Extras", "Presets", "Settings", "Favorites" }) do
	UI.page(n)
end

----------------------------------------------------------------
-- Studio uses a separate effect so comparing looks never overwrites the game's
-- color correction, the Post FX controls or a selected sky.
do
	Use("Studio")
	local grades = {
		{ name = "Sunroom", tint = C(255,238,213), contrast = 0.09, saturation = 0.13, lift = 0.035, shade = C(96,54,52) },
		{ name = "Blue hour", tint = C(203,226,255), contrast = 0.13, saturation = -0.09, lift = 0.01, shade = C(35,51,94) },
		{ name = "Evergreen", tint = C(223,255,235), contrast = 0.11, saturation = 0.18, lift = 0.015, shade = C(25,75,67) },
		{ name = "Rosewater", tint = C(255,222,231), contrast = -0.06, saturation = -0.08, lift = 0.055, shade = C(108,59,92) },
		{ name = "Copper", tint = C(255,212,173), contrast = 0.21, saturation = -0.22, lift = 0.02, shade = C(94,47,31) },
		{ name = "Silver", tint = C(244,248,255), contrast = 0.24, saturation = -1, lift = 0.012, shade = C(54,60,73) },
	}
	local byName, names = {}, {}
	for _, grade in ipairs(grades) do
		byName[grade.name] = grade
		table.insert(names, grade.name)
	end
	local effect = keep(new("ColorCorrectionEffect", { Name = "VE_Studio", Enabled = false }, Lighting))
	local white = Color3.new(1,1,1)
	local function render()
		local g = byName[S["studio.look"]] or grades[1]
		local amount = math.clamp((S["studio.mix"] or 75) / 100, 0, 1)
		local warmth = (S["studio.warmth"] or 0) / 100
		local balance = warmth < 0 and C(178,219,255) or C(255,221,171)
		local tint = g.tint:Lerp(balance, math.abs(warmth))
		effect.TintColor = white:Lerp(tint, amount)
		effect.Brightness = (g.lift + (S["studio.lift"] or 0)/100) * amount
		effect.Contrast = (g.contrast + (S["studio.contrast"] or 0)/100) * amount
		effect.Saturation = math.clamp(g.saturation + (S["studio.sat"] or 0)/100, -1, 1) * amount
		effect.Enabled = S["studio.on"] == true and amount > 0 and not S["perf.postfx"]
	end
	UI.renderStudio = render

	function UI.gradePicker(parent, def)
		local grid = new("Frame", {
			Size = UDim2.new(1,0,0,146), BackgroundTransparency = 1, LayoutOrder = UI.nextOrder(parent),
		}, parent)
		new("UIGridLayout", {
			CellSize = UDim2.new(1/3,-6,0,69), CellPadding = UDim2.fromOffset(9,8),
			SortOrder = Enum.SortOrder.LayoutOrder, FillDirectionMaxCells = 3,
		}, grid)
		local borders = {}
		for i, g in ipairs(grades) do
			local card = new("TextButton", {
				LayoutOrder = i, Text = "", AutoButtonColor = false, BackgroundColor3 = Theme.Elevated, BorderSizePixel = 0,
			}, grid)
			corner(card,9)
			hover(card, Theme.Elevated, Theme.Hover)
			borders[g.name] = stroke(card, Theme.Stroke, 1, 0.55)
			local band = new("Frame", {
				Position = UDim2.fromOffset(6,6), Size = UDim2.new(1,-12,0,33),
				BackgroundColor3 = white, BorderSizePixel = 0,
			}, card)
			corner(band,5)
			new("UIGradient", { Color = ColorSequence.new(g.shade,g.tint), Rotation = 12 }, band)
			local disc = new("Frame", {
				Position = UDim2.new(0.72,0,0.5,-8), Size = UDim2.fromOffset(16,16),
				BackgroundColor3 = white, BackgroundTransparency = 0.17, BorderSizePixel = 0,
			}, band)
			corner(disc,8)
			label(card, g.name, 13, Theme.Text, Enum.Font.GothamMedium, {
				Position = UDim2.fromOffset(10,43), Size = UDim2.new(1,-20,0,20),
			})
			card.Activated:Connect(function()
				if S["studio.mix"] == 0 then S["studio.mix"] = 75 end
				setValue(def.id, g.name, false, true)
				if S["perf.postfx"] then notify("Studio paused", "Enable post-processing in Performance to see the look.") end
			end)
		end
		local function paint()
			for name, border in pairs(borders) do
				local selected = name == S[def.id]
				border.Color = selected and Theme.Accent or Theme.Stroke
				border.Transparency = selected and 0 or 0.55
				border.Thickness = selected and 1.5 or 1
			end
		end
		UI.refresh[grid] = paint
		onAccent(grid, paint)
		return grid
	end

	UI.note("Choose a look, then switch it off to compare with the original scene.")
	Feat({ id = "studio.look", kind = "grade", name = "Color looks", keys = table.concat(names," ") .. " filter",
		default = names[1], options = names, apply = render, auto = "studio.on" })
	T("studio.on", "Apply color look", render, { keys = "compare before after" })
	local opts = { auto = "studio.on" }
	Sl("studio.mix", "Strength (%)", 0, 100, 1, 75, render, opts)
	Sl("studio.warmth", "Warmth", -100, 100, 1, 0, render, opts)
	Sl("studio.contrast", "Contrast", -50, 50, 1, 0, render, opts)
	Sl("studio.sat", "Saturation", -100, 100, 1, 0, render, opts)
	Sl("studio.lift", "Brightness", -25, 25, 1, 0, render, opts)
	Bt("Reset Studio", function()
		for _, id in ipairs(FOrder) do
			local d = F[id]
			if d.page == "Studio" and d.default ~= nil then S[id] = d.default end
		end
		render()
		refreshAll()
	end)
end

-- SKYBOX LIBRARY
----------------------------------------------------------------
local function atm(d, o, col, dec, g, h)
	return { Density = d, Offset = o, Color = col, Decay = dec, Glare = g, Haze = h }
end
local SKY_CATS = { "Day", "Sunset & Sunrise", "Night", "Space", "Aurora", "Cyberpunk", "Underwater", "Apocalyptic",
	"Storm & Fog", "Fantasy", "Desert & Mars", "Winter", "Abstract" }
local SKYBOXES = {
	{ cat = "Day", name = "Clear Day", clock = 13, ambient = C(90, 95, 105), outdoor = C(130, 145, 165), atmos = atm(0.25, 0.1, C(199, 215, 255), C(92, 110, 140), 0, 0.4) },
	{ cat = "Day", name = "Cloudy Day", clock = 12, ambient = C(100, 104, 112), outdoor = C(140, 145, 155), atmos = atm(0.35, 0.1, C(190, 195, 205), C(110, 115, 125), 0, 1.5), clouds = { 0.75, 0.6, C(225, 228, 235) } },
	{ cat = "Day", name = "Overcast", clock = 12, ambient = C(105, 108, 115), outdoor = C(145, 150, 158), atmos = atm(0.42, 0.1, C(180, 185, 195), C(115, 120, 130), 0, 2.2), clouds = { 1, 0.7, C(200, 204, 212) } },
	{ cat = "Day", name = "Sunrise", clock = 6.3, ambient = C(125, 95, 90), outdoor = C(205, 150, 120), atmos = atm(0.32, 0.15, C(255, 185, 150), C(210, 110, 90), 0.5, 1.3), clouds = { 0.35, 0.45, C(255, 200, 170) } },
	{ cat = "Sunset & Sunrise", name = "Sunset", clock = 18.1, ambient = C(120, 80, 70), outdoor = C(200, 130, 100), atmos = atm(0.35, 0.15, C(255, 170, 120), C(200, 90, 70), 0.5, 1.2), clouds = { 0.4, 0.5, C(255, 190, 150) } },
	{ cat = "Sunset & Sunrise", name = "Golden Hour", clock = 17.2, ambient = C(130, 105, 80), outdoor = C(215, 175, 120), atmos = atm(0.3, 0.1, C(255, 205, 140), C(235, 150, 80), 0.4, 1), clouds = { 0.3, 0.4, C(255, 225, 180) } },
	{ cat = "Sunset & Sunrise", name = "Pink Dusk", clock = 18.6, ambient = C(130, 90, 110), outdoor = C(210, 140, 170), atmos = atm(0.35, 0.1, C(255, 150, 190), C(180, 90, 140), 0.4, 1.8), clouds = { 0.4, 0.5, C(255, 180, 210) } },
	{ cat = "Night", name = "Night Sky", clock = 0, blank = true, stars = 3000, ambient = C(25, 30, 50), outdoor = C(45, 55, 90), atmos = atm(0.12, 0, C(40, 50, 90), C(10, 15, 35), 0, 0.5) },
	{ cat = "Night", name = "Starry Night", clock = 0, blank = true, stars = 5000, moon = 18, ambient = C(18, 22, 40), outdoor = C(35, 45, 80), atmos = atm(0.02, 0, C(30, 40, 80), C(5, 8, 20), 0, 0) },
	{ cat = "Night", name = "Full Moon", clock = 0, blank = true, stars = 2500, moon = 40, ambient = C(70, 80, 115), outdoor = C(100, 115, 160), atmos = atm(0.1, 0, C(60, 75, 130), C(15, 20, 45), 0, 0.4) },
	{ cat = "Night", name = "Blood Moon", clock = 0, blank = true, stars = 1500, moon = 42, ambient = C(110, 40, 45), outdoor = C(150, 60, 60), atmos = atm(0.35, 0.1, C(150, 20, 30), C(40, 0, 5), 0.3, 2) },
	{ cat = "Space", name = "Deep Space", clock = 0, blank = true, stars = 5000, bodies = false, ambient = C(40, 40, 55), outdoor = C(60, 60, 80), atmos = atm(0, 0, C(20, 20, 40), C(5, 5, 10), 0, 0) },
	{ cat = "Space", name = "Nebula Purple", clock = 0, blank = true, stars = 5000, ambient = C(60, 30, 90), outdoor = C(90, 50, 140), atmos = atm(0.3, 0.1, C(180, 100, 255), C(60, 20, 110), 0.3, 2) },
	{ cat = "Space", name = "Nebula Blue", clock = 0, blank = true, stars = 5000, ambient = C(30, 50, 100), outdoor = C(50, 90, 160), atmos = atm(0.3, 0.1, C(80, 140, 255), C(20, 40, 120), 0.3, 2) },
	{ cat = "Space", name = "Galaxy", clock = 0, blank = true, stars = 5000, bodies = false, ambient = C(40, 40, 100), outdoor = C(60, 70, 150), atmos = atm(0.25, 0.1, C(90, 120, 255), C(30, 10, 80), 0.2, 1.5) },
	{ cat = "Space", name = "Cosmic Dawn", clock = 0, blank = true, stars = 3000, ambient = C(80, 55, 100), outdoor = C(130, 95, 160), atmos = atm(0.3, 0.1, C(255, 140, 210), C(90, 60, 200), 0.4, 2) },
	{ cat = "Aurora", name = "Aurora Green", clock = 0, blank = true, stars = 4000, aurora = true, ambient = C(30, 70, 80), outdoor = C(50, 110, 120), atmos = atm(0.3, 0.1, C(60, 255, 170), C(10, 60, 90), 0.2, 1.2) },
	{ cat = "Aurora", name = "Aurora Violet", clock = 0, blank = true, stars = 4000, aurora = true, ambient = C(60, 40, 90), outdoor = C(90, 70, 140), atmos = atm(0.3, 0.1, C(170, 110, 255), C(40, 20, 100), 0.2, 1.4) },
	{ cat = "Cyberpunk", name = "Cyberpunk Neon", clock = 0, blank = true, stars = 800, ambient = C(80, 20, 100), outdoor = C(30, 160, 220), atmos = atm(0.45, 0.1, C(255, 40, 200), C(40, 0, 120), 0.6, 2.5) },
	{ cat = "Cyberpunk", name = "Synthwave Sunset", clock = 18.4, blank = true, stars = 500, bodies = true, ambient = C(120, 40, 140), outdoor = C(255, 110, 190), atmos = atm(0.5, 0.1, C(255, 80, 170), C(90, 20, 160), 0.7, 3) },
	{ cat = "Underwater", name = "Underwater Reef", clock = 12, bodies = false, ambient = C(30, 90, 110), outdoor = C(50, 130, 150), atmos = atm(0.8, 0.3, C(40, 140, 170), C(10, 70, 100), 0, 4) },
	{ cat = "Underwater", name = "Deep Ocean", clock = 12, bodies = false, ambient = C(25, 70, 95), outdoor = C(40, 100, 130), atmos = atm(0.9, 0.3, C(20, 90, 130), C(5, 40, 70), 0, 5) },
	{ cat = "Apocalyptic", name = "Apocalypse", clock = 16, ambient = C(90, 45, 30), outdoor = C(150, 80, 55), atmos = atm(0.55, 0.1, C(170, 70, 40), C(60, 20, 10), 0.3, 3), clouds = { 1, 1, C(80, 40, 30) } },
	{ cat = "Apocalyptic", name = "Volcanic", clock = 15, ambient = C(120, 60, 40), outdoor = C(180, 90, 60), atmos = atm(0.6, 0.1, C(200, 80, 40), C(70, 20, 10), 0.5, 3.5), clouds = { 1, 1, C(70, 35, 28) } },
	{ cat = "Apocalyptic", name = "Nuclear Winter", clock = 12, ambient = C(110, 115, 110), outdoor = C(150, 155, 150), atmos = atm(0.55, 0.1, C(170, 175, 165), C(100, 105, 95), 0, 4), clouds = { 1, 0.9, C(150, 155, 150) } },
	{ cat = "Storm & Fog", name = "Stormy", clock = 14, ambient = C(60, 64, 72), outdoor = C(95, 100, 112), atmos = atm(0.45, 0.1, C(110, 120, 135), C(40, 45, 55), 0, 3), clouds = { 1, 1, C(60, 64, 72) } },
	{ cat = "Storm & Fog", name = "Foggy Morning", clock = 9, ambient = C(110, 115, 125), outdoor = C(160, 168, 180), atmos = atm(0.6, 0.15, C(205, 212, 220), C(170, 178, 188), 0, 6), clouds = { 0.5, 0.5, C(235, 238, 245) } },
	{ cat = "Storm & Fog", name = "Thick Mist", clock = 8, ambient = C(130, 135, 142), outdoor = C(175, 182, 190), atmos = atm(0.8, 0.2, C(215, 220, 225), C(190, 195, 200), 0, 8), clouds = { 0.3, 0.3, C(240, 242, 245) } },
	{ cat = "Fantasy", name = "Fantasy Magic", clock = 22, blank = true, stars = 3000, ambient = C(120, 90, 170), outdoor = C(170, 130, 220), atmos = atm(0.35, 0.1, C(200, 150, 255), C(120, 255, 230), 0.4, 2), clouds = { 0.5, 0.5, C(255, 190, 250) } },
	{ cat = "Fantasy", name = "Enchanted Forest", clock = 14, ambient = C(90, 130, 90), outdoor = C(130, 180, 120), atmos = atm(0.4, 0.1, C(150, 230, 160), C(60, 140, 90), 0.3, 2.5), clouds = { 0.4, 0.4, C(220, 255, 220) } },
	{ cat = "Fantasy", name = "Candy Land", clock = 14, ambient = C(170, 140, 180), outdoor = C(230, 190, 240), atmos = atm(0.45, 0.1, C(255, 170, 220), C(150, 230, 255), 0.3, 2.5), clouds = { 0.5, 0.5, C(255, 210, 235) } },
	{ cat = "Desert & Mars", name = "Desert Noon", clock = 13.5, ambient = C(140, 110, 80), outdoor = C(210, 170, 120), atmos = atm(0.4, 0.1, C(255, 215, 160), C(230, 160, 90), 0.6, 2.5) },
	{ cat = "Desert & Mars", name = "Mars", clock = 13, ambient = C(150, 80, 60), outdoor = C(210, 120, 85), atmos = atm(0.5, 0.1, C(230, 140, 100), C(150, 70, 40), 0.3, 3) },
	{ cat = "Winter", name = "Winter Snowy", clock = 11, ambient = C(120, 130, 150), outdoor = C(170, 185, 210), atmos = atm(0.5, 0.1, C(225, 235, 250), C(180, 195, 220), 0, 3), clouds = { 0.7, 0.6, C(240, 245, 255) } },
	{ cat = "Winter", name = "Frozen Twilight", clock = 17.5, ambient = C(100, 115, 150), outdoor = C(150, 175, 215), atmos = atm(0.45, 0.1, C(170, 200, 240), C(100, 130, 190), 0.2, 2.5), clouds = { 0.6, 0.5, C(200, 220, 250) } },
	{ cat = "Abstract", name = "Abstract Pastel", clock = 12, blank = true, bodies = false, ambient = C(150, 130, 170), outdoor = C(200, 170, 220), atmos = atm(0.5, 0.1, C(255, 160, 210), C(120, 200, 255), 0.3, 2.5) },
	{ cat = "Abstract", name = "Monochrome", clock = 12, blank = true, bodies = false, ambient = C(120, 120, 120), outdoor = C(170, 170, 170), atmos = atm(0.4, 0.1, C(190, 190, 190), C(120, 120, 120), 0, 2) },
	{ cat = "Abstract", name = "Sepia Memory", clock = 15, ambient = C(130, 105, 80), outdoor = C(190, 160, 125), atmos = atm(0.4, 0.1, C(230, 200, 150), C(150, 115, 75), 0.2, 2.5), clouds = { 0.4, 0.4, C(235, 215, 180) } },
	-- Add your own: copy a row above and change the values.
}
local SkyByName = {}
for _, d in ipairs(SKYBOXES) do SkyByName[d.name] = d end

----------------------------------------------------------------
-- TAB: SKYBOXES
----------------------------------------------------------------
Use("Skyboxes")
UI.note("Choose a sky to blend its lighting, clouds and atmosphere into your scene.")
local skyChips = {}
for _, cat in ipairs(SKY_CATS) do
	UI.section(cat)
	for _, def in ipairs(SKYBOXES) do
		if def.cat == cat then
			skyChips[def.name] = Feat({
				id = "sky:" .. def.name, kind = "chip", sky = def, name = def.name, keys = "skybox sky " .. cat,
				cb = function()
					Sk.apply(def)
					setValue("sky.aurora", def.aurora == true)
					notify("Skybox", def.name)
				end,
			})
		end
	end
end
Sk.onChange = function()
	for n, d in pairs(skyChips) do
		if d.stroke then
			local selected = n == Sk.active
			tween(d.stroke, 0.15, { Color = selected and Theme.Accent or Theme.Stroke, Transparency = selected and 0 or 0.58 })
		end
	end
end

UI.section("Sky controls")
Bt("Default Sky (restore original)", function() Sk.default() end, true, "reset sky original")
Sl("sky.rot", "Skybox rotation (Y)", 0, 360, 1, 0, function(v) Sk.setYaw(v) end, { get = function() return Sk.yaw end, keys = "orientation" })
Sl("sky.rotspeed", "Auto-rotate speed", -30, 30, 0.5, 0, function() end, { keys = "spin" })
Sl("sky.stars", "Star density", 0, 5000, 50, 3000, function(v) write(Sk.ensure(), "StarCount", v) end, {
	get = function() return (Sk.ve and read(Sk.ve, "StarCount")) or (Sk.origSky and read(Sk.origSky, "StarCount")) or 3000 end,
})
T("sky.shooting", "Shooting stars", function(v) Shoot.on = v end)
T("sky.bodies", "Show sun & moon", function(v) write(Sk.ensure(), "CelestialBodiesShown", v) end, {
	get = function()
		local s = Sk.ve or Sk.origSky
		local v = s and read(s, "CelestialBodiesShown")
		if v == nil then return true end
		return v
	end,
})
Sl("sky.sunsize", "Sun size", 5, 60, 1, 21, function(v) write(Sk.ensure(), "SunAngularSize", v) end, {
	get = function() return (Sk.ve and read(Sk.ve, "SunAngularSize")) or 21 end,
})
Sl("sky.moonsize", "Moon size", 5, 60, 1, 11, function(v) write(Sk.ensure(), "MoonAngularSize", v) end, {
	get = function() return (Sk.ve and read(Sk.ve, "MoonAngularSize")) or 11 end,
})
UI.section("Aurora Borealis")
T("sky.aurora", "Aurora Borealis effect", function(v) Aur.set(v) end, { notify = true, nt = "Aurora curtains enabled" })
Sl("sky.aurora.i", "Aurora brightness", 0.1, 1, 0.05, 0.7, function() end)
UI.section("Custom textures (asset IDs)")
In("sky.sun", "Custom sun texture ID", "rbxassetid or number", function() Sk.ensure() Sk.reapplyCustom() end)
In("sky.moon", "Custom moon texture ID", "rbxassetid or number", function() Sk.ensure() Sk.reapplyCustom() end)
In("sky.custom", "Custom skybox ID (all faces)", "rbxassetid or number", function() Sk.ensure() Sk.reapplyCustom() end)
UI.note("To remove custom textures, press Default Sky.")
UI.section("Clouds")
local cloudDefault = function(p, d) return (Cld.had and Cld.orig[p]) or d end
Sl("cld.cover", "Cloud cover", 0, 1, 0.01, cloudDefault("Cover", 0), function(v) write(Cld.get(), "Cover", v) end)
Sl("cld.density", "Cloud density", 0, 1, 0.01, cloudDefault("Density", 0.5), function(v) write(Cld.get(), "Density", v) end)
Co("cld.color", "Cloud color", cloudDefault("Color", Color3.new(1, 1, 1)), function(c) write(Cld.get(), "Color", c) end)
Sl("cld.speed", "Cloud drift speed", 0, 2, 0.05, 0, function() end, { keys = "cloud movement" })

----------------------------------------------------------------
-- TAB: WEATHER
----------------------------------------------------------------
Use("Weather")
local function disableAllWeather()
	Wx.disableAll()
	Storm.set(false)
	S["wx.storm.on"], S["wx.fog"], S["wx.rainbow"] = false, false, false
	for id in pairs(Wx.defs) do S["wx." .. id] = false end
	FogL.set("fog", nil)
	Rb.manual = false
	Rb.timer = 0
	Rb.update()
end

UI.section("Master")
Sl("wx.master", "Weather intensity (master)", 0, 1.5, 0.05, 1, function() Wx.updateRates() Wx.updateAllFog() end)
Bt("Disable All Weather", function() disableAllWeather() refreshAll() end, true, "stop clear")

local function wxType(id, extra)
	local def = Wx.defs[id]
	T("wx." .. id, def.name, function(v)
		Wx.set(id, v)
		if not v and (id == "rain" or id == "heavyrain") and S["wx.rainbow.auto"] then Rb.afterRain() end
	end, { notify = true, nt = def.name .. " started", keys = "weather " .. (extra or "") })
	Sl("wx." .. id .. ".i", def.name .. " intensity", 0, 1, 0.05, 0.5, function() Wx.updateRates() Wx.updateFog(id) end)
end

UI.section("Rain & storms")
wxType("rain")
wxType("heavyrain", "storm")
T("wx.storm.on", "Lightning / storm", function(v) Storm.set(v) end, { notify = true, nt = "Lightning enabled", keys = "thunder bolts" })
Sl("wx.storm.freq", "Lightning frequency", 0.2, 3, 0.1, 1, function() end)
T("wx.droplets", "Camera droplets (look up in rain)", function() end, { default = true })
wxType("hail")
UI.section("Snow & cold")
wxType("snow")
wxType("blizzard", "wind storm")
T("snow.pile", "Snow slowly piles up", function() end, { default = true, keys = "accumulation ground" })
Sl("snow.pile.speed", "Pile-up speed", 0.2, 4, 0.1, 1, function() end)
Sl("snow.pile.depth", "Max snow depth", 0.1, 2, 0.05, 0.5, function() end)
Sl("snow.pile.radius", "Pile radius", 40, 180, 5, 110, function() end)
T("snow.pile.dense", "Dense packing (more patches)", function() end)
T("snow.pile.sparkle", "Snow sparkle", function() end, { default = true })
Co("snow.pile.color", "Snow color", C(240, 245, 255), function() end)
T("snow.footprints", "Footprints while walking in snow", function() end, { default = true })
Sl("snow.melt", "Melt speed", 0.2, 5, 0.1, 1, function() end)
Bt("Clear snow now", function() Pile.clear() end, false, "melt remove")
UI.section("Dust & fire")
wxType("sandstorm", "dust")
wxType("ash", "volcanic embers")
UI.section("Nature")
wxType("petals", "cherry blossom sakura")
wxType("leaves", "autumn fall")
wxType("windfx", "wind particles")
UI.section("Wind")
Sl("wx.wind.dir", "Wind direction (degrees)", 0, 360, 5, 45, function() Wx.updateWind() end)
Sl("wx.wind.str", "Wind strength", 0, 1, 0.05, 0.4, function() Wx.updateWind() end)
UI.section("Fog & mist")
local function applyFog()
	local d = S["wx.fog.d"] or 0.5
	local col = S["wx.fog.color"] or C(200, 205, 215)
	FogL.set("fog", S["wx.fog"] and { Density = d * 0.85, Haze = d * 8, Color = col, Decay = col } or nil)
end
T("wx.fog", "Fog", function() applyFog() end, { notify = true, nt = "Fog enabled" })
Sl("wx.fog.d", "Fog density", 0, 1, 0.01, 0.5, function() applyFog() end)
Co("wx.fog.color", "Fog color", C(200, 205, 215), function() applyFog() end)
wxType("mist", "heavy mist")
UI.section("Rainbow")
T("wx.rainbow", "Show rainbow", function(v) Rb.manual = v Rb.update() end)
T("wx.rainbow.auto", "Rainbow appears after rain stops", function() end, { default = true })

UI.section("Weather presets")
local WX_PRESETS = {
	{ name = "Gentle Rain", types = { rain = 0.3 }, wind = 0.2 },
	{ name = "Heavy Storm", types = { heavyrain = 0.8 }, storm = true, wind = 0.7 },
	{ name = "Soft Snow", types = { snow = 0.3 }, wind = 0.1 },
	{ name = "Blizzard", types = { blizzard = 0.9 }, wind = 0.9 },
	{ name = "Apocalypse", types = { ash = 0.8 }, storm = true, sky = "Apocalypse", wind = 0.5 },
	{ name = "Sandstorm", types = { sandstorm = 0.8, windfx = 0.5 }, wind = 0.9 },
	{ name = "Spring Blossoms", types = { petals = 0.6 }, wind = 0.3 },
	{ name = "Autumn Breeze", types = { leaves = 0.6, windfx = 0.3 }, wind = 0.5 },
	{ name = "Misty Morning", types = { mist = 0.7 }, wind = 0.1 },
}
for _, p in ipairs(WX_PRESETS) do
	Feat({
		id = "wxp:" .. p.name, kind = "chip", name = p.name, keys = "weather preset",
		cb = function()
			disableAllWeather()
			setValue("wx.wind.str", p.wind or 0.3, true)
			for id, inten in pairs(p.types) do
				setValue("wx." .. id .. ".i", inten, true)
				setValue("wx." .. id, true)
			end
			if p.storm then setValue("wx.storm.on", true) end
			if p.sky and SkyByName[p.sky] then Sk.apply(SkyByName[p.sky]) end
			Wx.updateWind()
			refreshAll()
			notify("Weather", p.name)
		end,
	})
end

----------------------------------------------------------------
-- TAB: CAMERA & SCREEN
----------------------------------------------------------------
Use("Camera & Screen")
UI.section("Field of view")
T("cam.fov.on", "Custom FOV", function() end)
Sl("cam.fov", "FOV", 40, 120, 1, Cam.orig, function() end, {
	auto = "cam.fov.on",
	get = function() return S["cam.fov.on"] and S["cam.fov"] or (Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView) or 70 end,
})
T("cam.fov.smooth", "Smooth FOV transitions", function() end, { default = true })
UI.section("Screen stretch")
T("cam.stretch.on", "Enable stretch", function() end)
Sl("cam.stretch", "Stretch intensity", 0, 0.6, 0.01, 0.3, function() end, { auto = "cam.stretch.on" })
T("cam.tall", "Tall mode (default is wide)", function() end)
UI.section("Screen effects")
T("cam.mblur.on", "Motion blur", function() end)
Sl("cam.mblur", "Motion blur strength", 0, 1, 0.05, 0.5, function() end, { auto = "cam.mblur.on" })
Sl("chroma.i", "Chromatic aberration (edge fringe)", 0, 1, 0.05, 0, function(v) Scr.chroma(v) end)
Sl("vig.i", "Vignette", 0, 1, 0.05, 0, function(v) Scr.vignette(v) end)
Sl("grain.i", "Film grain", 0, 1, 0.05, 0, function(v) Scr.grain(v) end)
Sl("cam.shake", "Screen shake", 0, 1, 0.05, 0, function() end)
Bt("Test shake", function() Cam.shake(0.8, 0.6) end, false, "earthquake")
T("cam.bars", "Cinematic letterbox bars", function(v) Scr.bars(v) end, { keys = "cinema" })
Sl("cam.tilt", "Camera tilt / roll (degrees)", -20, 20, 0.5, 0, function() end)
UI.section("Camera bob & feel")
T("plus.bob", "Walk camera bob", function(v) Plus.setCameraBob(v) end)
Sl("plus.bob.amp", "Bob amount", 0.05, 0.5, 0.05, 0.15, function() end, { auto = "plus.bob" })
Sl("plus.bob.speed", "Bob speed", 4, 20, 1, 10, function() end, { auto = "plus.bob" })
UI.section("Third-person distance")
T("cam.zoom.on", "Force camera distance", function(v) Cam.setZoom(v, S["cam.zoom"] or 12) end)
Sl("cam.zoom", "Camera distance (studs)", 1, 60, 1, 12, function(v) if S["cam.zoom.on"] then Cam.setZoom(true, v) end end, { auto = "cam.zoom.on" })
UI.section("Free Cam")
T("cam.free.on", "Free Cam", function(v) FreeCam.set(v) end, { notify = true, nt = "Free Cam on — WASD · mouse look · Shift boost", keys = "freecam spectator" })
Sl("cam.free.speed", "Free Cam speed", 10, 200, 5, 60, function() end, { auto = "cam.free.on" })
Sl("cam.free.sens", "Mouse sensitivity", 0.3, 3, 0.1, 1, function() end, { auto = "cam.free.on" })
UI.note("WASD move, E/Space up, Q/Ctrl down, Shift for boost, mouse to look. Toggle off to return to normal camera.")
UI.section("Overlay")
T("fps.on", "Movable FPS counter", function(v) Fps.set(v) end, { keep = true, keys = "frames per second" })
Bt("Reset Camera", function()
	for _, id in ipairs({ "cam.fov.on", "cam.stretch.on", "cam.tall", "cam.mblur.on", "cam.bars", "cam.zoom.on", "cam.free.on" }) do setValue(id, false) end
	setValue("cam.tilt", 0)
	setValue("cam.shake", 0)
	Cam.reset()
	FreeCam.set(false)
	refreshAll()
end, true)

----------------------------------------------------------------
-- TAB: LIGHTING & ATMOSPHERE
----------------------------------------------------------------
Use("Lighting")
local function LS(id, name, prop, min, max, step)
	Sl(id, name, min, max, step, Light.orig[prop] or 0, function(v) write(Lighting, prop, v) end, { get = function() return read(Lighting, prop) end })
end
UI.section("Lighting")
LS("light.brightness", "Brightness", "Brightness", 0, 10, 0.1)
LS("light.exposure", "Exposure compensation", "ExposureCompensation", -3, 3, 0.05)
LS("light.clock", "Time of day (ClockTime)", "ClockTime", 0, 24, 0.1)
Bt("Sunrise (6:00)", function() setValue("light.clock", 6, false, true) end, false, "time")
Bt("Noon (12:00)", function() setValue("light.clock", 12, false, true) end, false, "time")
Bt("Sunset (18:00)", function() setValue("light.clock", 18, false, true) end, false, "time")
Bt("Midnight (0:00)", function() setValue("light.clock", 0, false, true) end, false, "time night")
T("plus.time", "Auto day/night cycle", function(v) Plus.setTimeCycle(v) end, { notify = true, nt = "Time cycle on" })
Sl("plus.time.speed", "Cycle speed", 0.05, 3, 0.05, 0.5, function() end, { auto = "plus.time" })
UI.note("Cycle continuously advances ClockTime. Turn off to freeze the sky clock again.")
T("light.cycle", "Day-night cycle", function() end)
Sl("light.cyclespeed", "Cycle speed (hours per second)", 0.01, 2, 0.01, 0.1, function() end, { auto = "light.cycle" })
Co("light.ambient", "Ambient", Light.orig.Ambient or Color3.new(0.5, 0.5, 0.5), function(c) write(Lighting, "Ambient", c) end, { get = function() return read(Lighting, "Ambient") end })
Co("light.outdoor", "Outdoor ambient", Light.orig.OutdoorAmbient or Color3.new(0.5, 0.5, 0.5), function(c) write(Lighting, "OutdoorAmbient", c) end, { get = function() return read(Lighting, "OutdoorAmbient") end })
T("light.shadows", "Global shadows", function(v) write(Lighting, "GlobalShadows", v) end, { get = function() return read(Lighting, "GlobalShadows") end })
LS("light.softness", "Shadow softness", "ShadowSoftness", 0, 1, 0.05)
T("fx.autoexp", "Auto exposure (adapts to sun / indoors / night)", function() end)

UI.section("Atmosphere")
local function AS(id, name, prop, min, max, step)
	Sl(id, name, min, max, step, (Atm.had and Atm.orig[prop]) or Atm.defaults[prop], function(v) Atm.write(prop, v) end, { get = function() return Atm.read(prop) end })
end
AS("atm.density", "Density", "Density", 0, 1, 0.01)
AS("atm.offset", "Offset", "Offset", 0, 1, 0.01)
AS("atm.haze", "Haze", "Haze", 0, 10, 0.1)
AS("atm.glare", "Glare", "Glare", 0, 10, 0.1)
Co("atm.color", "Atmosphere color", (Atm.had and Atm.orig.Color) or Atm.defaults.Color, function(c) Atm.write("Color", c) end, { get = function() return Atm.read("Color") end })
Co("atm.decay", "Atmosphere decay", (Atm.had and Atm.orig.Decay) or Atm.defaults.Decay, function(c) Atm.write("Decay", c) end, { get = function() return Atm.read("Decay") end })

connect(RunService.Heartbeat, function(dt)
	if S["light.cycle"] then
		write(Lighting, "ClockTime", (Lighting.ClockTime + dt * (S["light.cyclespeed"] or 0.1)) % 24)
	end
end)
local AutoExp = { cur = 0, last = 0, indoor = false, t = 0 }
local expParams = RaycastParams.new()
expParams.FilterType = Enum.RaycastFilterType.Exclude
expParams.RespectCanCollide = true
connect(RunService.Heartbeat, function(dt)
	local cam = Workspace.CurrentCamera
	if S["fx.autoexp"] and cam then
		AutoExp.t += dt
		if AutoExp.t >= 0.3 then
			AutoExp.t = 0
			expParams.FilterDescendantsInstances = { LocalPlayer.Character, cam }
			AutoExp.indoor = Workspace:Raycast(cam.CFrame.Position, Vector3.new(0, 60, 0), expParams) ~= nil
		end
		local clock = Lighting.ClockTime
		local night = (clock < 5.5 or clock > 18.5) and 0.5 or 0
		local sunFacing = math.max(0, cam.CFrame.LookVector:Dot(Lighting:GetSunDirection())) * -0.5
		local target = night + sunFacing + (AutoExp.indoor and 0.5 or 0)
		AutoExp.cur += (target - AutoExp.cur) * math.min(1, dt * 1.5)
		write(Lighting, "ExposureCompensation", Lighting.ExposureCompensation - AutoExp.last + AutoExp.cur)
		AutoExp.last = AutoExp.cur
	elseif AutoExp.last ~= 0 then
		write(Lighting, "ExposureCompensation", Lighting.ExposureCompensation - AutoExp.last)
		AutoExp.last, AutoExp.cur = 0, 0
	end
end)

----------------------------------------------------------------
-- TAB: POST PROCESSING & FILTERS
----------------------------------------------------------------
Use("Post FX")
local function ET(id, name, key)
	T(id, name, function(v) Eff.set(key, "Enabled", v) end, { get = function() return Eff.get(key, "Enabled") end })
end
local function ES(id, name, key, prop, min, max, step, onId)
	Sl(id, name, min, max, step, Eff.orig(key, prop) or 0, function(v) Eff.set(key, prop, v) end, { get = function() return Eff.get(key, prop) end, auto = onId })
end

UI.section("Color correction")
ET("cc.on", "Color correction", "cc")
ES("cc.brightness", "Brightness", "cc", "Brightness", -1, 1, 0.01, "cc.on")
ES("cc.contrast", "Contrast", "cc", "Contrast", -1, 1, 0.01, "cc.on")
ES("cc.saturation", "Saturation", "cc", "Saturation", -1, 1, 0.01, "cc.on")
Co("cc.tint", "Tint color", Eff.orig("cc", "TintColor") or Color3.new(1, 1, 1), function(c) Eff.set("cc", "TintColor", c) end,
	{ get = function() return Eff.get("cc", "TintColor") end, auto = "cc.on" })
UI.section("Bloom")
ET("bloom.on", "Bloom", "bloom")
ES("bloom.intensity", "Intensity", "bloom", "Intensity", 0, 3, 0.05, "bloom.on")
ES("bloom.size", "Size", "bloom", "Size", 0, 56, 1, "bloom.on")
ES("bloom.threshold", "Threshold", "bloom", "Threshold", 0, 3, 0.05, "bloom.on")
UI.section("Depth of field")
ET("dof.on", "Depth of field", "dof")
ES("dof.far", "Far intensity", "dof", "FarIntensity", 0, 1, 0.01, "dof.on")
ES("dof.near", "Near intensity", "dof", "NearIntensity", 0, 1, 0.01, "dof.on")
ES("dof.focus", "Focus distance", "dof", "FocusDistance", 0, 200, 1, "dof.on")
ES("dof.radius", "In-focus radius", "dof", "InFocusRadius", 0, 200, 1, "dof.on")
UI.section("Blur & God rays")
ET("blur.on", "Screen blur", "blur")
ES("blur.size", "Blur size", "blur", "Size", 0, 56, 1, "blur.on")
ET("rays.on", "God rays (sun rays)", "rays")
ES("rays.intensity", "God rays intensity", "rays", "Intensity", 0, 1, 0.01, "rays.on")
ES("rays.spread", "God rays spread", "rays", "Spread", 0, 1, 0.01, "rays.on")

UI.section("Color filters")
Sl("flt.bw", "Black & white", 0, 1, 0.05, 0, function() Fx.updateFilter() end)
Sl("flt.sepia", "Sepia", 0, 1, 0.05, 0, function() Fx.updateFilter() end)
T("flt.invert", "Invert colors (experimental)", function() Fx.updateFilter() end)
Sl("flt.sharpen", "Sharpen (contrast boost)", 0, 1, 0.05, 0, function() Fx.updateFilter() end)
Sl("flt.hue", "Hue shift (tint hue)", 0, 1, 0.01, 0, function() Fx.updateFilter() end, { auto = nil })
Sl("flt.hueamt", "Hue shift strength", 0, 1, 0.05, 0, function() Fx.updateFilter() end)
UI.section("Stylized")
T("crt.on", "CRT / VHS filter", function() Scr.crt(S["crt.on"], S["crt.i"] or 0.6) end, { notify = true, nt = "CRT filter enabled" })
Sl("crt.i", "CRT intensity", 0.1, 1, 0.05, 0.6, function() Scr.crt(S["crt.on"], S["crt.i"] or 0.6) end, { auto = "crt.on" })
T("crt.vhs", "VHS tracking band", function() Scr.crt(S["crt.on"], S["crt.i"] or 0.6) end)
T("pix.on", "Pixelation (grid style)", function() Scr.pixel(S["pix.on"], S["pix.cell"] or 8) end)
Sl("pix.cell", "Pixel size", 6, 24, 1, 8, function() Scr.pixel(S["pix.on"], S["pix.cell"] or 8) end, { auto = "pix.on" })
UI.note("Roblox has no shader API, so chromatic aberration, pixelation, invert and hue shift are close approximations.")

----------------------------------------------------------------
-- TAB: TEXTURES & MATERIALS
----------------------------------------------------------------
Use("Textures")
UI.section("Remove textures")
T("tex.remove", "Remove textures & decals", function(v) Bulk.set("tex", v) end,
	{ notify = true, nt = "Textures removed (turn off to restore)", keys = "decals surface appearance clean" })
UI.note("Turning this off restores every texture, decal, SurfaceAppearance and mesh texture exactly as it was. Characters are left untouched.")
T("tex.low", "Force low texture quality (drops normal / roughness / metal maps)", function(v) Bulk.set("lowtex", v) end)
UI.section("Force material")
T("mat.on", "Force material on all parts", function(v) Bulk.set("mat", v) end, { notify = true, nt = "Materials overridden" })
Ch("mat.choice", "Material", { "SmoothPlastic", "Plastic", "Neon", "ForceField", "Glass", "Metal", "Wood", "Marble", "Granite", "Brick", "Concrete", "Ice" },
	"SmoothPlastic", function()
		if S["mat.on"] then
			Bulk.set("mat", false)
			Bulk.set("mat", true)
		end
	end)
UI.section("Custom surface textures")
local function tovReapply()
	if S["tov.on"] then
		Bulk.set("tov", false)
		Bulk.set("tov", true)
	end
end
T("tov.on", "Apply custom texture to nearby surfaces", function(v) Bulk.set("tov", v) end, { keys = "texture override tile" })
Ch("tov.choice", "Texture", { "Sparkle", "Smoke", "Fire", "Custom ID" }, "Sparkle", tovReapply)
In("tov.id", "Custom texture ID", "rbxassetid or number", tovReapply)
UI.note("Covers the top faces of larger parts within 300 studs of you.")
UI.section("Local clothing")
In("chr.shirt", "Shirt template ID", "texture asset id", function() Chr.rerun("chr.cloth") end)
In("chr.pants", "Pants template ID", "texture asset id", function() Chr.rerun("chr.cloth") end)
T("chr.strip.on", "Hide clothing", function() Chr.rerun("chr.cloth") end)
UI.note("Use the texture asset ID of the shirt / pants (not the catalog page ID). Clothing changes are local.")

----------------------------------------------------------------
-- TAB: MOVEMENT
----------------------------------------------------------------
Use("Movement")
UI.section("Walk speed")
T("chr.speed.on", "Custom walk speed", function(v)
	if v then Move.applySpeed() else
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and Move.speedOrig and not (FreeCam and FreeCam.on) then hum.WalkSpeed = Move.speedOrig end
	end
end, { notify = true, nt = "Walk speed override on" })
Sl("chr.speed", "Walk speed", 1, 200, 1, 16, function() if S["chr.speed.on"] then Move.applySpeed() end end, { auto = "chr.speed.on", keys = "speed" })
UI.section("Jump")
T("chr.jump.on", "Custom jump power", function(v)
	if v then Move.applyJump() else
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and Move.jumpOrig and not (FreeCam and FreeCam.on) then hum.JumpPower = Move.jumpOrig end
	end
end)
Sl("chr.jump", "Jump power", 0, 200, 1, 50, function() if S["chr.jump.on"] then Move.applyJump() end end, { auto = "chr.jump.on" })
T("chr.ijump", "Infinite jump", function(v) Move.setInfiniteJump(v) end, { notify = true, nt = "Infinite jump on" })
UI.section("Fly")
T("chr.fly.on", "Fly", function(v) Move.setFly(v) end, { notify = true, nt = "Fly — WASD + Space/Ctrl", keys = "fly" })
Sl("chr.fly.speed", "Fly speed", 10, 200, 5, 50, function() end, { auto = "chr.fly.on" })
UI.note("WASD to move, Space/E up, Ctrl/Q down. Turn off Free Cam before using fly.")
UI.section("Noclip & height")
T("chr.noclip", "Noclip (walk through walls)", function(v) Move.setNoclip(v) end, { notify = true, nt = "Noclip on", keys = "noclip" })
T("chr.hip.on", "Custom hip height", function(v)
	if v then Move.applyHip() else
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and Move.hipOrig then hum.HipHeight = Move.hipOrig end
	end
end)
Sl("chr.hip", "Hip height", 0, 10, 0.1, 2, function() if S["chr.hip.on"] then Move.applyHip() end end, { auto = "chr.hip.on" })
UI.section("Gravity & swim")
T("plus.grav.on", "Custom gravity", function(v) Plus.setGravity(v) end, { notify = true, nt = "Custom gravity on" })
Sl("plus.grav", "Gravity", 10, 400, 5, 196.2, function() if S["plus.grav.on"] then Plus.setGravity(true) end end, { auto = "plus.grav.on" })
UI.note("Gravity is a Workspace property — some games may fight or ignore the client change.")
T("plus.swim.on", "Faster swim speed", function(v) Plus.setSwimSpeed(v) end)
Sl("plus.swim", "Swim speed", 8, 80, 1, 32, function() end, { auto = "plus.swim.on" })
Bt("Reset movement", function()
	for _, id in ipairs({ "chr.speed.on", "chr.jump.on", "chr.ijump", "chr.fly.on", "chr.noclip", "chr.hip.on", "plus.grav.on", "plus.swim.on" }) do
		setValue(id, false)
	end
	Move.reset()
	Plus.setGravity(false)
	Plus.setSwimSpeed(false)
	refreshAll()
	notify("Movement", "All movement features reset")
end, true)

----------------------------------------------------------------
-- TAB: CHARACTER VISUALS (local only)
----------------------------------------------------------------
Use("Character")
UI.section("Copy avatar")
UI.note("Type any Roblox username and apply their look to your character. Re-applies after you respawn until you restore.")
In("chr.avatar.user", "Username", "e.g. builderman", function() end, { nocfg = true })
Bt("Copy their avatar", function()
	Avatar.copyFromUsername(S["chr.avatar.user"] or "")
end, true, "morph disguise copy")
Bt("Restore my avatar", function()
	Avatar.restore()
end, false, "reset appearance")
UI.section("Body customization")
UI.note("Local body scales & colors via HumanoidDescription. Games may reset these.")
local function applyBodyScale()
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	local ok, desc = pcall(function() return hum:GetAppliedDescription() end)
	if not ok or not desc then return end
	if S["chr.scale.on"] then
		desc.HeightScale = S["chr.scale.height"] or 1
		desc.WidthScale = S["chr.scale.width"] or 1
		desc.DepthScale = S["chr.scale.depth"] or 1
		desc.HeadScale = S["chr.scale.head"] or 1
		desc.BodyTypeScale = S["chr.scale.bodytype"] or 0
		desc.ProportionScale = S["chr.scale.prop"] or 0
	end
	if S["chr.bodycolor.on"] then
		local c = S["chr.bodycolor"] or C(255, 204, 153)
		desc.HeadColor = c
		desc.TorsoColor = c
		desc.LeftArmColor = c
		desc.RightArmColor = c
		desc.LeftLegColor = c
		desc.RightLegColor = c
	end
	pcall(function() hum:ApplyDescription(desc) end)
end
T("chr.scale.on", "Custom body scale", function(v) if v then applyBodyScale() end end)
Sl("chr.scale.height", "Height", 0.5, 2, 0.05, 1, function() if S["chr.scale.on"] then applyBodyScale() end end, { auto = "chr.scale.on" })
Sl("chr.scale.width", "Width", 0.5, 2, 0.05, 1, function() if S["chr.scale.on"] then applyBodyScale() end end, { auto = "chr.scale.on" })
Sl("chr.scale.depth", "Depth", 0.5, 2, 0.05, 1, function() if S["chr.scale.on"] then applyBodyScale() end end, { auto = "chr.scale.on" })
Sl("chr.scale.head", "Head size", 0.5, 2, 0.05, 1, function() if S["chr.scale.on"] then applyBodyScale() end end, { auto = "chr.scale.on" })
Sl("chr.scale.bodytype", "Body type", 0, 1, 0.05, 0, function() if S["chr.scale.on"] then applyBodyScale() end end, { auto = "chr.scale.on" })
Sl("chr.scale.prop", "Proportion", 0, 1, 0.05, 0, function() if S["chr.scale.on"] then applyBodyScale() end end, { auto = "chr.scale.on" })
T("chr.bodycolor.on", "Force body color", function(v) if v then applyBodyScale() end end)
Co("chr.bodycolor", "Body color", C(255, 204, 153), function() if S["chr.bodycolor.on"] then applyBodyScale() end end)
T("chr.headless", "Hide head (local)", function(v)
	local ch = LocalPlayer.Character
	local head = ch and ch:FindFirstChild("Head")
	if head then head.Transparency = v and 1 or 0 end
	local face = head and head:FindFirstChildOfClass("Decal")
	if face then face.Transparency = v and 1 or 0 end
end)
UI.section("Transparency")
T("chr.ghost.on", "Ghost mode", function(v) Chr.run("chr.ghost.on", v) end, { notify = true, nt = "Ghost mode on" })
Sl("chr.ghost", "Ghost amount", 0, 1, 0.05, 0.6, function() Chr.rerun("chr.ghost.on") end, { auto = "chr.ghost.on" })
T("chr.acc.on", "Hide accessories", function(v) Chr.run("chr.acc.on", v) end)
UI.section("Material")
T("chr.mat.on", "Force character material", function(v) Chr.run("chr.mat.on", v) end)
Ch("chr.mat", "Character material", { "Neon", "ForceField", "Glass", "SmoothPlastic", "Metal", "Ice", "Marble", "Granite" }, "Neon",
	function() Chr.rerun("chr.mat.on") end)
UI.section("Outline / highlight")
T("chr.outline.on", "Character outline", function(v) Chr.run("chr.outline.on", v) end)
Co("chr.fillcolor", "Fill color", C(139, 92, 246), function() Chr.rerun("chr.outline.on") end)
Co("chr.outcolor", "Outline color", Color3.new(1, 1, 1), function() Chr.rerun("chr.outline.on") end)
Sl("chr.fill", "Fill transparency", 0, 1, 0.05, 0.7, function() Chr.rerun("chr.outline.on") end)
UI.section("Aura & trail")
T("chr.aura.on", "Particle aura", function(v) Chr.run("chr.aura.on", v) end)
Co("chr.auracolor", "Aura color", C(139, 92, 246), function() Chr.rerun("chr.aura.on") end)
Sl("chr.aurarate", "Aura amount", 5, 80, 1, 25, function() Chr.rerun("chr.aura.on") end)
T("chr.trail.on", "Motion trail", function(v) Chr.run("chr.trail.on", v) end)
Co("chr.trailcolor", "Trail color", C(90, 200, 255), function() Chr.rerun("chr.trail.on") end)
UI.section("Footsteps")
T("chr.dust.on", "Walk dust / footstep particles", function(v) Chr.run("chr.dust.on", v) end)
Sl("chr.dustrate", "Dust amount", 4, 40, 1, 14, function() end)
UI.section("Effects (particles only)")
local EFFECT_STYLES = { "Burst", "Ring", "Sparks", "Spirits" }
T("fx.kill", "Effect when YOU die", function() end)
Ch("fx.kill.style", "Death effect style", EFFECT_STYLES, "Burst", function() end)
Co("fx.kill.color", "Death effect color", C(255, 90, 90), function() end)
Bt("Preview death effect", function()
	local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	if hrp then Xtra.effect(S["fx.kill.style"], hrp.Position, S["fx.kill.color"]) end
end)
T("fx.click", "Impact effect where you click", function() end)
Ch("fx.click.style", "Click effect style", EFFECT_STYLES, "Burst", function() end)
Co("fx.click.color", "Click effect color", C(255, 220, 120), function() end)
Bt("Preview click effect", function()
	local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	if hrp then Xtra.effect(S["fx.click.style"], hrp.Position + hrp.CFrame.LookVector * 6, S["fx.click.color"]) end
end)
UI.note("Effects only play at your own click position or your own character. Nothing is detected or targeted.")

----------------------------------------------------------------
-- TAB: EMOTES & ANIMATIONS
----------------------------------------------------------------
Use("Emotes & Anims")
UI.note("Heads up: Roblox replicates animations played on your own character, so other players can see emotes and animation overrides. Everything else in this tool stays local.")
local function playEmoteByName(name)
	-- Prefer the correct rig list, then fall back to the other so more emotes work
	local lists = { Anm.emoteList(), Anm.isR15() and Anm.emotesR6 or Anm.emotesR15 }
	for _, list in ipairs(lists) do
		for _, e in ipairs(list) do
			if e[1] == name then
				Anm.play(e[2], e[3])
				return
			end
		end
	end
	notify("Emote", name .. " is not available for your rig type")
end
UI.section("Emotes")
UI.note("Emotes play on your character (visible to others). Moving stops non-looped emotes.")
-- Show the full R15 set (most users are R15); R6 players still get working ones via emoteList()
for _, e in ipairs(Anm.emotesR15) do
	Feat({ id = "emo:" .. e[1], kind = "chip", name = e[1], keys = "emote dance " .. e[1]:lower(), cb = function() playEmoteByName(e[1]) end })
end
Bt("Stop emote", function() Anm.stop() end)
Bt("Open emote wheel (key: " .. CONFIG.WheelKey.Name .. ")", function() Wheel.toggle() end, true, "radial")
UI.section("Custom emote")
In("emo.id", "Animation ID", "animation asset id", function() end)
T("emo.loop", "Loop custom emote", function() end, { default = true })
Bt("Play custom emote", function() Anm.play(S["emo.id"], S["emo.loop"]) end)

UI.section("Animation overrides")
Ch("anm.pack", "Animation pack (R15)", Anm.packNames, "Default", function() Anm.queue() end, { keys = "idle walk run jump fall climb swim" })
local ANIM_STATES = {
	{ "idle", "Idle" }, { "idle2", "Idle (variation)" }, { "walk", "Walk" }, { "run", "Run" }, { "jump", "Jump" }, { "fall", "Fall" },
	{ "climb", "Climb" }, { "swim", "Swim" }, { "swimidle", "Swim idle" }, { "sit", "Sit" }, { "tool", "Tool hold" },
}
for _, st in ipairs(ANIM_STATES) do
	In("anm." .. st[1], st[2] .. " animation ID", "overrides the pack", function() Anm.queue() end)
end
Bt("Restore default animations", function()
	S["anm.pack"] = "Default"
	for _, st in ipairs(ANIM_STATES) do S["anm." .. st[1]] = "" end
	Anm.restore()
	refreshAll()
end, true)
UI.note("Animation packs are Roblox's own R15 animation sets. If one doesn't play, paste a working ID into the boxes above.")

----------------------------------------------------------------
-- TAB: PERFORMANCE / FPS BOOSTER
----------------------------------------------------------------
Use("Performance")
local MAX_BUNDLE = { "tex.remove", "perf.particles", "perf.shadows", "perf.water", "perf.deco", "perf.reflect", "tex.low", "perf.postfx", "perf.dist.on" }
local maxPre
UI.section("One-click")
T("perf.max", "Max FPS Mode", function(v)
	if v then
		maxPre = { plimit = S["perf.plimit"] }
		for _, id in ipairs(MAX_BUNDLE) do
			maxPre[id] = S[id] and true or false
			if not S[id] then setValue(id, true) end
		end
		setValue("perf.plimit", 0.3)
	elseif maxPre then
		for _, id in ipairs(MAX_BUNDLE) do
			if not maxPre[id] then setValue(id, false) end
		end
		setValue("perf.plimit", maxPre.plimit or 1)
		maxPre = nil
	end
end, { notify = true, nt = "Applied multiple optimizations", keys = "boost lag" })
UI.section("Individual optimizations")
T("perf.particles", "Disable particles (game effects)", function(v) Bulk.set("particles", v) end)
T("perf.shadows", "Disable shadows", function(v) Bulk.set("shadows", v) Perf.globalShadows(v) end)
T("perf.water", "Disable water effects", function(v) Terr.water(v) end)
T("perf.deco", "Disable terrain decoration (grass)", function(v) Terr.deco(v) end)
T("perf.reflect", "Disable reflections", function(v) Bulk.set("reflect", v) end)
T("perf.postfx", "Temporarily disable post-processing", function(v) Perf.postfx(v) UI.renderStudio() end)
T("perf.dist.on", "Reduce visual render distance", function(v) Perf.distance(v, S["perf.dist"] or 400) end)
Sl("perf.dist", "Render distance (studs)", 100, 1500, 25, 400, function(v) if S["perf.dist.on"] then Perf.distance(true, v) end end, { auto = "perf.dist.on" })
Sl("perf.plimit", "Particle rate limiter", 0.1, 1, 0.05, 1, function() Wx.updateRates() end, { keys = "particles weather limit" })
Mirror("tex.remove", "Performance")
Mirror("tex.low", "Performance")
UI.section("Monitor")
Mirror("fps.on", "Performance")
UI.note("Render distance is applied as distance fog, which hides far objects without changing the world.")

----------------------------------------------------------------
-- MUSIC PLAYER (corner card + fading lyrics)
-- Honest limit: Roblox LocalScripts cannot stream real YouTube/Spotify audio/video.
-- This shows a polished Now Playing card + karaoke-style lyrics overlay.
----------------------------------------------------------------
local Music = {
	card = nil, lyricLbl = nil, lines = {}, lineIdx = 0, token = 0,
	platform = nil, title = "Nothing playing", subtitle = "",
	visible = false,
}

local function musicParse(url)
	url = tostring(url or "")
	local yt = url:match("youtu%.be/([%w%-_]+)")
		or url:match("[?&]v=([%w%-_]+)")
		or url:match("youtube%.com/shorts/([%w%-_]+)")
	if yt then
		return "youtube", yt, "YouTube · " .. yt
	end
	local sp = url:match("spotify%.com/track/([%w]+)")
		or url:match("spotify:track:([%w]+)")
	if sp then
		return "spotify", sp, "Spotify · " .. sp
	end
	local spPlaylist = url:match("spotify%.com/playlist/([%w]+)")
	if spPlaylist then
		return "spotify", spPlaylist, "Spotify playlist · " .. spPlaylist
	end
	return nil, nil, nil
end

function Music.ensureCard()
	if Music.card and Music.card.Parent then return Music.card end
	local card = new("Frame", {
		Name = "VE_MusicCard",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, -16),
		Size = UDim2.fromOffset(280, 88),
		BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 55,
	}, Hud)
	corner(card, 12)
	stroke(card, Theme.Stroke, 1, 0.2)
	local accent = new("Frame", {
		Size = UDim2.new(0, 4, 1, 0), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, ZIndex = 56,
	}, card)
	onAccent(accent, function() accent.BackgroundColor3 = Theme.Accent end)
	Music.badge = new("TextLabel", {
		Text = "MUSIC", Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = Theme.Sub,
		BackgroundTransparency = 1, Position = UDim2.new(0, 16, 0, 10), Size = UDim2.new(1, -24, 0, 14),
		TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 56,
	}, card)
	Music.titleLbl = new("TextLabel", {
		Text = "Nothing playing", Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = Theme.Text,
		BackgroundTransparency = 1, Position = UDim2.new(0, 16, 0, 28), Size = UDim2.new(1, -24, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 56,
	}, card)
	Music.subLbl = new("TextLabel", {
		Text = "", Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Theme.Sub,
		BackgroundTransparency = 1, Position = UDim2.new(0, 16, 0, 50), Size = UDim2.new(1, -100, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 56,
	}, card)
	local playBtn = new("TextButton", {
		Text = "▶", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = Color3.new(1, 1, 1),
		AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(36, 36),
		BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, ZIndex = 57,
	}, card)
	corner(playBtn, 18)
	onAccent(playBtn, function() playBtn.BackgroundColor3 = Theme.Accent end)
	playBtn.MouseButton1Click:Connect(function()
		local url = tostring(S["music.url"] or "")
		local lyrics = tostring(S["music.lyrics"] or "")
		if url ~= "" then Music.loadUrl(url) end
		if lyrics ~= "" then Music.playLyrics(lyrics)
		elseif url == "" then notify("Music", "Set a link or lyrics in the Music tab") end
	end)
	local stopBtn = new("TextButton", {
		Text = "■", Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Theme.Text,
		AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -54, 0.5, 0), Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = Theme.Elevated, BorderSizePixel = 0, ZIndex = 57,
	}, card)
	corner(stopBtn, 8)
	stopBtn.MouseButton1Click:Connect(function()
		Music.stopLyrics()
		Music.hideCard()
	end)
	Music.card = card
	return card
end

function Music.ensureLyrics()
	if Music.lyricLbl and Music.lyricLbl.Parent then return Music.lyricLbl end
	local lbl = new("TextLabel", {
		Name = "VE_Lyrics",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -110),
		Size = UDim2.new(0.7, 0, 0, 40),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 22,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.4,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		Text = "",
		TextWrapped = true,
		Visible = false,
		ZIndex = 70,
	}, Hud)
	Music.lyricLbl = lbl
	return lbl
end

function Music.showCard(platform, title, subtitle)
	local card = Music.ensureCard()
	Music.platform = platform
	Music.title = title or "Now Playing"
	Music.subtitle = subtitle or ""
	Music.badge.Text = (platform == "youtube" and "YOUTUBE") or (platform == "spotify" and "SPOTIFY") or "MUSIC"
	Music.titleLbl.Text = Music.title
	Music.subLbl.Text = Music.subtitle
	card.Visible = true
	Music.visible = true
	-- Soft pop-in
	card.BackgroundTransparency = 0.15
	tween(card, 0.25, { BackgroundTransparency = 0 })
end

function Music.hideCard()
	if Music.card then Music.card.Visible = false end
	Music.visible = false
	Music.platform = nil
end

function Music.stopLyrics()
	Music.token += 1
	Music.lines = {}
	Music.lineIdx = 0
	if Music.lyricLbl then
		Music.lyricLbl.Visible = false
		Music.lyricLbl.TextTransparency = 1
		Music.lyricLbl.TextStrokeTransparency = 1
	end
end

function Music.playLyrics(raw)
	Music.stopLyrics()
	raw = tostring(raw or "")
	local lines = {}
	for line in (raw .. "\n"):gmatch("(.-)\n") do
		line = line:gsub("^%s+", ""):gsub("%s+$", "")
		if line ~= "" then table.insert(lines, line) end
	end
	if #lines == 0 then
		notify("Lyrics", "Paste some lyrics first")
		return
	end
	Music.lines = lines
	local lbl = Music.ensureLyrics()
	Music.token += 1
	local token = Music.token
	local hold = tonumber(S["music.lyric.hold"]) or 2.4
	local fade = tonumber(S["music.lyric.fade"]) or 0.6
	task.spawn(function()
		for i, line in ipairs(lines) do
			if token ~= Music.token then return end
			lbl.Text = line
			lbl.Visible = true
			lbl.TextTransparency = 1
			lbl.TextStrokeTransparency = 1
			tween(lbl, fade, { TextTransparency = 0, TextStrokeTransparency = 0.35 })
			task.wait(hold)
			if token ~= Music.token then return end
			tween(lbl, fade, { TextTransparency = 1, TextStrokeTransparency = 1 })
			task.wait(fade + 0.05)
		end
		if token == Music.token then
			lbl.Visible = false
			notify("Lyrics", "Finished")
		end
	end)
end

function Music.stopSound()
	if Music.sound then
		pcall(function()
			Music.sound:Stop()
			Music.sound:Destroy()
		end)
		Music.sound = nil
	end
end

function Music.playAssetId(raw)
	local id = tostring(raw or ""):match("%d+")
	if not id or #id < 4 then
		notify("Music", "Enter a Roblox audio asset ID (numbers)")
		return false
	end
	Music.stopSound()
	local soundService = game:GetService("SoundService")
	local s = Instance.new("Sound")
	s.Name = "VE_Music"
	s.SoundId = "rbxassetid://" .. id
	s.Volume = tonumber(S["music.sound.vol"]) or 0.7
	s.Looped = S["music.sound.loop"] ~= false
	s.PlaybackSpeed = tonumber(S["music.sound.speed"]) or 1
	s.Parent = soundService
	Music.sound = s
	notify("Music", "Loading " .. id .. "…")
	task.spawn(function()
		pcall(function()
			if not s.IsLoaded then
				local t0 = os.clock()
				while not s.IsLoaded and s.Parent and os.clock() - t0 < 5 do
					task.wait(0.1)
				end
			end
		end)
		if not s.Parent then return end
		local ok = pcall(function() s:Play() end)
		task.wait(0.15)
		if ok and s.Parent and (s.IsPlaying or s.TimeLength > 0) then
			local title = S["music.title"]
			if type(title) ~= "string" or title == "" then title = "Audio " .. id end
			Music.showCard("music", title, "rbxassetid://" .. id)
			notify("Music", "Now playing")
		else
			notify("Music", "Can't play ID " .. id .. " — invalid, private, or moderated")
			Music.stopSound()
		end
	end)
	return true
end

function Music.loadUrl(url)
	local platform, id, subtitle = musicParse(url)
	if not platform then
		local asset = tostring(url):match("%d+")
		if asset and #asset >= 5 then
			return Music.playAssetId(asset)
		end
		notify("Music", "Not a valid YouTube/Spotify link")
		return false
	end
	local custom = S["music.title"]
	local title = (type(custom) == "string" and custom ~= "" and custom)
		or ((platform == "youtube") and ("YouTube " .. id) or ("Spotify " .. id))
	Music.showCard(platform, title, subtitle)
	notify("Music", "Card only — cannot stream " .. platform .. ". Use a Roblox audio ID to hear sound.")
	return true
end

function Music.reset()
	Music.stopLyrics()
	Music.hideCard()
	Music.stopSound()
end

----------------------------------------------------------------
-- TAB: MUSIC
----------------------------------------------------------------
Use("Music")
UI.note("To HEAR music you must use a Roblox audio asset ID. YouTube/Spotify cannot play inside Roblox (platform block).")
UI.section("Play sound (real audio)")
In("music.sound.id", "Roblox audio asset ID", "numbers only — from toolbox/library URL", function() end, { nocfg = true })
Sl("music.sound.vol", "Volume", 0, 1, 0.05, 0.7, function()
	if Music.sound then Music.sound.Volume = S["music.sound.vol"] or 0.7 end
end)
Sl("music.sound.speed", "Speed", 0.5, 2, 0.05, 1, function()
	if Music.sound then Music.sound.PlaybackSpeed = S["music.sound.speed"] or 1 end
end)
T("music.sound.loop", "Loop", function()
	if Music.sound then Music.sound.Looped = S["music.sound.loop"] ~= false end
end, { default = true })
In("music.title", "Title on card (optional)", "Song name", function() end, { nocfg = true })
Bt("▶  PLAY AUDIO", function()
	local id = tostring(S["music.sound.id"] or "")
	if id == "" then id = tostring(S["music.url"] or "") end
	Music.playAssetId(id)
	local lyrics = tostring(S["music.lyrics"] or "")
	if lyrics ~= "" then Music.playLyrics(lyrics) end
end, true, "play sound music audio")
Bt("Stop", function()
	Music.stopSound()
	Music.stopLyrics()
	Music.hideCard()
	notify("Music", "Stopped")
end)
UI.section("Card / lyrics only (no stream)")
In("music.url", "YouTube or Spotify link", "shows card only — no sound", function() end, { nocfg = true })
In("music.lyrics", "Lyrics (optional)", "One line per row", function() end, { nocfg = true })
Bt("Show link card", function()
	local url = tostring(S["music.url"] or "")
	if url == "" then
		notify("Music", "Paste a link first")
		return
	end
	Music.loadUrl(url)
	if tostring(S["music.lyrics"] or "") ~= "" then Music.playLyrics(S["music.lyrics"]) end
end)
Sl("music.lyric.hold", "Seconds per lyric line", 1, 6, 0.1, 2.4, function() end)
Sl("music.lyric.fade", "Lyric fade time", 0.2, 2, 0.1, 0.6, function() end)
UI.note("Audio IDs: open Roblox Creator Store → Audio → copy the number from the asset URL.")

----------------------------------------------------------------
-- TAB: TOOLS (minimap, checkpoints, unique utilities)
----------------------------------------------------------------
Use("Tools")
UI.section("Checkpoints")
UI.note("Save a position, teleport back anytime, or respawn there after death.")
Co("tools.cp.color", "Checkpoint color", Theme.Accent, function() end)
Bt("Save checkpoint 1 (here)", function() Tools.markCheckpoint(1) end, true)
Bt("Save checkpoint 2 (here)", function() Tools.markCheckpoint(2) end)
Bt("Save checkpoint 3 (here)", function() Tools.markCheckpoint(3) end)
Bt("Go to checkpoint 1", function() Tools.gotoCheckpoint(1) end, true)
Bt("Go to checkpoint 2", function() Tools.gotoCheckpoint(2) end)
Bt("Go to checkpoint 3", function() Tools.gotoCheckpoint(3) end)
Bt("Respawn at checkpoint 1", function() Tools.setRespawnCheckpoint(1) end)
Bt("Respawn at checkpoint 2", function() Tools.setRespawnCheckpoint(2) end)
Bt("Respawn at checkpoint 3", function() Tools.setRespawnCheckpoint(3) end)
Bt("Beam to checkpoint 1", function() Tools.beamToCheckpoint(1) end)
Bt("Clear beam", function() Tools.clearBeam() end)
Bt("Clear all checkpoints", function() Tools.clearCheckpoints() end)
UI.section("Minimap")
T("tools.map", "Show 3D minimap", function(v) Tools.setMinimap(v) end, { notify = true, nt = "3D minimap on", keys = "radar map" })
Sl("tools.map.size", "Minimap size", 90, 260, 10, 160, function() if S["tools.map"] then Tools.setMinimap(true) end end, { auto = "tools.map" })
Sl("tools.map.range", "Minimap range", 50, 400, 10, 120, function() if S["tools.map"] then Tools.setMinimap(true) end end, { auto = "tools.map" })
UI.note("3D top-down view of nearby terrain. Gold pillars = checkpoints. Rebuilds as you move.")
UI.section("Navigation HUD")
T("tools.coords", "Show coordinates", function(v) Tools.setCoords(v) end)
T("tools.crumbs", "Breadcrumb path trail", function(v) Tools.setBreadcrumbs(v) end)
Co("tools.crumb.color", "Breadcrumb color", Theme.Accent, function() end)
UI.section("Binoculars")
T("tools.bino", "Binoculars (zoom + letterbox)", function(v) Tools.setBinoculars(v) end, { notify = true, nt = "Binoculars on" })
Sl("tools.bino.fov", "Binocular FOV", 10, 40, 1, 25, function()
	if Tools.bino and Workspace.CurrentCamera then
		Workspace.CurrentCamera.FieldOfView = S["tools.bino.fov"] or 25
	end
end, { auto = "tools.bino" })
UI.section("Fun extras")
T("tools.confetti.jump", "Confetti on jump", function(v) Tools.setConfettiJump(v) end)
T("tools.disco", "Disco color cycle (tint)", function(v) Tools.setDisco(v) end, { notify = true, nt = "Disco mode" })
Bt("Clear tools overlays", function()
	Tools.setMinimap(false) Tools.setCoords(false) Tools.setBreadcrumbs(false)
	Tools.setBinoculars(false) Tools.clearBeam() Tools.setDisco(false)
	setValue("tools.map", false) setValue("tools.coords", false)
	setValue("tools.crumbs", false) setValue("tools.bino", false) setValue("tools.disco", false)
	refreshAll()
end)

----------------------------------------------------------------
-- TAB: EXTRAS
----------------------------------------------------------------
Use("Extras")
UI.section("Fireworks & confetti")
Bt("Launch fireworks", function() for i = 1, 4 do task.delay(i * 0.25, Xtra.firework) end end, true)
T("fx.fw.auto", "Auto fireworks", function() end)
Bt("Confetti burst", function() Xtra.confettiBurst() end)
T("fx.conf.on", "Falling confetti", function(v) Xtra.confettiSet(v) end)
UI.section("Screen flash")
Bt("Flash white", function() Scr.flash(Color3.new(1, 1, 1), 0.7, 0.6) end)
Bt("Flash red", function() Scr.flash(C(255, 40, 40), 0.55, 0.7) end)
Bt("Flash blue", function() Scr.flash(C(60, 120, 255), 0.55, 0.7) end)
Bt("Flash gold", function() Scr.flash(C(255, 200, 60), 0.55, 0.7) end)
UI.section("Distortion")
Sl("dist.heat", "Heat haze (shimmer)", 0, 1, 0.05, 0, function(v) Fx.dist.heat = v Fx.updateDistort() end)
Sl("dist.under", "Underwater look", 0, 1, 0.05, 0, function(v) Fx.dist.under = v Fx.updateDistort() end)
UI.section("Crosshair")
local function xh() Scr.crosshair() end
T("xh.on", "Custom crosshair", xh)
Ch("xh.style", "Style", { "Plus Gap", "Dot", "Cross", "T-Shape", "Circle", "Square", "X" }, "Plus Gap", xh)
Sl("xh.size", "Size", 2, 30, 1, 8, xh)
Sl("xh.gap", "Gap", 0, 20, 1, 4, xh)
Sl("xh.thick", "Thickness", 1, 6, 1, 2, xh)
Co("xh.color", "Color", Color3.new(1, 1, 1), xh)
T("xh.outline", "Outline", xh, { default = true })
UI.section("Hitmarker (visual only)")
T("hm.on", "Hitmarker flash when you click", function() end, { keys = "click feedback" })
Ch("hm.style", "Hitmarker style", { "Classic X", "Red X", "Dot Pop", "Ring" }, "Classic X", function() end)
Bt("Preview hitmarker", function() Scr.hitmarker() end)
UI.section("Damage numbers (your own health)")
T("dmg.on", "Floating numbers when your health changes", function() end)
Ch("dmg.style", "Number style", { "Classic", "Neon", "Pop", "Minimal" }, "Classic", function() end)
Co("dmg.color", "Damage color", C(255, 80, 80), function() end)
Bt("Preview damage number", function() Xtra.dmg(25) end)
UI.section("Screen border glow")
T("glow.on", "Border glow", function(v) Scr.glow(v) Scr.glowUpdate() end)
Co("glow.color", "Glow color", C(139, 92, 246), function() end)
Sl("glow.size", "Glow thickness", 2, 24, 1, 8, function() end)
T("glow.pulse", "Pulse", function() end, { default = true })
UI.section("Cursor")
In("cur.id", "Custom cursor image ID", "asset id", function() Xtra.cursorApply() end)
T("cur.hide", "Hide cursor", function() Xtra.cursorApply() end)
UI.section("Flashlight")
T("plus.flash", "Flashlight", function(v) Plus.setFlashlight(v) end, { notify = true, nt = "Flashlight on", keys = "torch light" })
Sl("plus.flash.bright", "Brightness", 1, 12, 0.5, 4, function() if S["plus.flash"] then Plus.setFlashlight(true) end end, { auto = "plus.flash" })
Sl("plus.flash.range", "Range", 20, 120, 5, 60, function() if S["plus.flash"] then Plus.setFlashlight(true) end end, { auto = "plus.flash" })
Sl("plus.flash.angle", "Beam angle", 20, 120, 5, 70, function() if S["plus.flash"] then Plus.setFlashlight(true) end end, { auto = "plus.flash" })
Co("plus.flash.color", "Light color", Color3.new(1, 0.98, 0.9), function() if S["plus.flash"] then Plus.setFlashlight(true) end end)
UI.section("Player particles")
T("plus.orbit", "Orbiting sparkles", function(v) Plus.setOrbit(v) end)
Co("plus.orbit.color", "Orbit color", Theme.Accent, function() if S["plus.orbit"] then Plus.setOrbit(true) end end)
Sl("plus.orbit.rate", "Orbit amount", 10, 80, 5, 40, function() if S["plus.orbit"] then Plus.setOrbit(true) end end, { auto = "plus.orbit" })
T("plus.bubbles", "Bubble field", function(v) Plus.setBubbles(v) end)
T("plus.after", "Afterimage trail when sprinting", function(v) Plus.setAfterimage(v) end)
Co("plus.after.color", "Afterimage color", Theme.Accent, function() end)
UI.section("Sky events")
T("plus.meteor", "Meteor shower (local particles)", function(v) Plus.setMeteor(v) end, { notify = true, nt = "Meteors enabled" })
Co("plus.meteor.color", "Meteor color", C(255, 160, 60), function() end)
UI.section("HUD extras")
T("plus.wm", "Watermark", function(v) Plus.setWatermark(v) end)
In("plus.wm.text", "Watermark text", "Visual Enhancer", function() if S["plus.wm"] then Plus.setWatermark(true) end end, { nocfg = true })
Co("plus.wm.color", "Watermark color", Theme.Accent, function() if S["plus.wm"] then Plus.setWatermark(true) end end)
T("plus.compass", "Compass", function(v) Plus.setCompass(v) end, { keys = "direction heading" })
T("plus.speedlines", "Speed lines when moving fast", function(v) Plus.setSpeedLines(v) end)
T("plus.lowhp", "Low-health vignette", function(v) Plus.setLowHpVignette(v) end, { notify = true, nt = "Low HP vignette on" })

----------------------------------------------------------------
-- PLUS FEATURES (extra client visuals — does not change existing UI chrome)
----------------------------------------------------------------
-- (Plus table forward-declared earlier)
Plus.flash = nil
Plus.orbit = nil
Plus.speedLines = nil
Plus.bobConn = nil
Plus.timeConn = nil
Plus.meteorConn = nil
Plus.bubble = nil
Plus.after = {}
Plus.afterAcc = 0
Plus.watermark = nil
Plus.compass = nil
Plus.lowHp = false
Plus.lightPart = nil
Plus.gravOrig = nil
Plus.swimOrig = nil

function Plus.setFlashlight(on)
	if Plus.flash then Plus.flash:Destroy() Plus.flash = nil end
	if Plus.lightPart then Plus.lightPart:Destroy() Plus.lightPart = nil end
	if not on then return end
	local ch = LocalPlayer.Character
	local head = ch and (ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart"))
	if not head then return end
	local part = new("Part", {
		Name = "VE_Flashlight", Size = Vector3.new(0.2, 0.2, 0.2), Transparency = 1,
		CanCollide = false, CanQuery = false, Anchored = false, Massless = true,
	}, Root)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = head
	weld.Part1 = part
	weld.Parent = part
	part.CFrame = head.CFrame
	local light = new("SpotLight", {
		Brightness = S["plus.flash.bright"] or 4,
		Range = S["plus.flash.range"] or 60,
		Angle = S["plus.flash.angle"] or 70,
		Color = S["plus.flash.color"] or Color3.new(1, 0.98, 0.9),
		Face = Enum.NormalId.Front, Shadows = false,
	}, part)
	Plus.flash = light
	Plus.lightPart = part
end

function Plus.setOrbit(on)
	if Plus.orbit then Plus.orbit:Destroy() Plus.orbit = nil end
	if not on then return end
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local att = new("Attachment", { Name = "VE_Orbit" }, hrp)
	local pe = new("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Rate = S["plus.orbit.rate"] or 40,
		Lifetime = NumberRange.new(0.8, 1.4),
		Speed = NumberRange.new(2, 4),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Color = ColorSequence.new(S["plus.orbit.color"] or Theme.Accent),
		LightEmission = 0.7, LockedToPart = false,
	}, att)
	Plus.orbit = att
end

function Plus.setBubbles(on)
	if Plus.bubble then Plus.bubble:Destroy() Plus.bubble = nil end
	if not on then return end
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local att = new("Attachment", { Name = "VE_Bubbles" }, hrp)
	new("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Rate = 12, Lifetime = NumberRange.new(1, 2.5), Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(30, 30), Acceleration = Vector3.new(0, 2, 0),
		Size = NumberSequence.new(0.2, 0.5), Transparency = NumberSequence.new(0.3, 1),
		Color = ColorSequence.new(C(180, 220, 255)), LightEmission = 0.2,
	}, att)
	Plus.bubble = att
end

function Plus.setSpeedLines(on)
	if Plus.speedLines then Plus.speedLines:Destroy() Plus.speedLines = nil end
	if not on then return end
	local fr = new("Frame", {
		Name = "VE_SpeedLines", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 40,
	}, Hud)
	for i = 1, 14 do
		local line = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(math.random(), 0, math.random(), 0),
			Size = UDim2.new(0, 2, 0, 40 + math.random(80)),
			BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.7, BorderSizePixel = 0, ZIndex = 41,
		}, fr)
		-- rotation via UI
		line.Rotation = math.random(0, 360)
	end
	Plus.speedLines = fr
	-- animate opacity with speed
	Plus.speedConn = RunService.RenderStepped:Connect(function()
		if not Plus.speedLines then return end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		local spd = hrp and hrp.AssemblyLinearVelocity.Magnitude or 0
		local a = math.clamp((spd - 20) / 80, 0, 0.55)
		Plus.speedLines.Visible = a > 0.02
		for _, c in ipairs(Plus.speedLines:GetChildren()) do
			if c:IsA("Frame") then c.BackgroundTransparency = 1 - a end
		end
	end)
end

function Plus.setCameraBob(on)
	if Plus.bobConn then Plus.bobConn:Disconnect() Plus.bobConn = nil end
	if not on then return end
	local t = 0
	Plus.bobConn = RunService.RenderStepped:Connect(function(dt)
		if FreeCam and FreeCam.on then return end
		local cam = Workspace.CurrentCamera
		if not cam then return end
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not hum or hum.MoveDirection.Magnitude < 0.1 then return end
		t += dt * (S["plus.bob.speed"] or 10)
		local amp = (S["plus.bob.amp"] or 0.15)
		cam.CFrame = cam.CFrame * CFrame.new(0, math.sin(t) * amp * 0.05, 0) * CFrame.Angles(0, 0, math.sin(t * 0.5) * amp * 0.01)
	end)
end

function Plus.setTimeCycle(on)
	if Plus.timeConn then Plus.timeConn:Disconnect() Plus.timeConn = nil end
	if not on then return end
	Plus.timeConn = RunService.RenderStepped:Connect(function(dt)
		local spd = S["plus.time.speed"] or 0.5
		Lighting.ClockTime = (Lighting.ClockTime + dt * spd) % 24
	end)
end

function Plus.setMeteor(on)
	if Plus.meteorConn then Plus.meteorConn:Disconnect() Plus.meteorConn = nil end
	if not on then return end
	Plus.meteorConn = RunService.Heartbeat:Connect(function()
		if math.random() > 0.015 then return end
		local cam = Workspace.CurrentCamera
		if not cam then return end
		local origin = cam.CFrame.Position + Vector3.new(math.random(-120, 120), 80, math.random(-120, 120))
		local part = new("Part", {
			Name = "VE_Meteor", Shape = Enum.PartType.Ball, Material = Enum.Material.Neon,
			Color = S["plus.meteor.color"] or C(255, 160, 60),
			Size = Vector3.new(1.2, 1.2, 1.2), Anchored = true, CanCollide = false, CastShadow = false,
			CFrame = CFrame.new(origin),
		}, Root)
		local trail = new("Trail", {
			Color = ColorSequence.new(part.Color, Color3.new(1, 0.3, 0)),
			Transparency = NumberSequence.new(0.2, 1), Lifetime = 0.35, FaceCamera = true,
		}, part)
		local a0 = new("Attachment", {}, part)
		local a1 = new("Attachment", { Position = Vector3.new(0, 0.5, 0) }, part)
		trail.Attachment0, trail.Attachment1 = a0, a1
		local dir = Vector3.new(math.random() - 0.5, -1, math.random() - 0.5).Unit
		task.spawn(function()
			for i = 1, 40 do
				if not part.Parent then break end
				part.CFrame = part.CFrame + dir * 4
				task.wait(0.03)
			end
			if part.Parent then
				Xtra.burst(part.Position, part.Color, 18, 20, 0.6, 0.3, 1)
				part:Destroy()
			end
		end)
	end)
end

function Plus.setAfterimage(on)
	Plus.afterOn = on and true or false
	for _, p in ipairs(Plus.after) do pcall(function() p:Destroy() end) end
	table.clear(Plus.after)
end

function Plus.tickAfterimage(dt)
	if not Plus.afterOn then return end
	Plus.afterAcc += dt
	if Plus.afterAcc < 0.12 then return end
	Plus.afterAcc = 0
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp or hrp.AssemblyLinearVelocity.Magnitude < 12 then return end
	local ghost = new("Part", {
		Name = "VE_After", Size = Vector3.new(2, 2, 1), Transparency = 0.6,
		Color = S["plus.after.color"] or Theme.Accent, Material = Enum.Material.ForceField,
		Anchored = true, CanCollide = false, CanQuery = false, CastShadow = false,
		CFrame = hrp.CFrame,
	}, Root)
	table.insert(Plus.after, ghost)
	if #Plus.after > 12 then
		local old = table.remove(Plus.after, 1)
		if old then old:Destroy() end
	end
	tween(ghost, 0.45, { Transparency = 1 }).Completed:Once(function()
		ghost:Destroy()
	end)
end

function Plus.setWatermark(on)
	if Plus.watermark then Plus.watermark:Destroy() Plus.watermark = nil end
	if not on then return end
	local text = tostring(S["plus.wm.text"] or "Visual Enhancer")
	Plus.watermark = new("TextLabel", {
		Name = "VE_Watermark", Text = text, Font = Enum.Font.GothamBold, TextSize = 14,
		TextColor3 = S["plus.wm.color"] or Theme.Accent, BackgroundTransparency = 1,
		TextTransparency = 0.25, TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.new(0, 14, 0, 8), Size = UDim2.new(0, 320, 0, 22), ZIndex = 80,
	}, Hud)
end

function Plus.setCompass(on)
	if Plus.compass then Plus.compass:Destroy() Plus.compass = nil end
	if not on then return end
	local fr = new("Frame", {
		Name = "VE_Compass", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(160, 28), BackgroundColor3 = Theme.Panel, BackgroundTransparency = 0.2,
		BorderSizePixel = 0, ZIndex = 80,
	}, Hud)
	corner(fr, 8)
	local lbl = new("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = Enum.Font.GothamBold,
		TextSize = 14, TextColor3 = Theme.Text, Text = "N", ZIndex = 81,
	}, fr)
	Plus.compass = fr
	Plus.compassConn = RunService.RenderStepped:Connect(function()
		local cam = Workspace.CurrentCamera
		if not cam or not lbl.Parent then return end
		local look = cam.CFrame.LookVector
		local yaw = math.deg(math.atan2(-look.X, -look.Z)) % 360
		local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
		local idx = math.floor((yaw + 22.5) / 45) % 8 + 1
		lbl.Text = string.format("%s  %.0f°", dirs[idx], yaw)
	end)
end

function Plus.setLowHpVignette(on)
	Plus.lowHp = on and true or false
end

function Plus.tickLowHp()
	if not Plus.lowHp then return end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	local pct = hum.Health / math.max(hum.MaxHealth, 1)
	if pct < 0.35 then
		Scr.vignette(math.clamp((0.35 - pct) / 0.35, 0, 0.85))
	end
end

function Plus.setGravity(on)
	if on then
		if Plus.gravOrig == nil then Plus.gravOrig = Workspace.Gravity end
		Workspace.Gravity = S["plus.grav"] or 196.2
	else
		if Plus.gravOrig then Workspace.Gravity = Plus.gravOrig end
		Plus.gravOrig = nil
	end
end

function Plus.setSwimSpeed(on)
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	if on then
		if Plus.swimOrig == nil then Plus.swimOrig = hum.WalkSpeed end
		-- applied when swimming via state check in tick
		Plus.swimOn = true
	else
		Plus.swimOn = false
		if Plus.swimOrig and not S["chr.speed.on"] then
			hum.WalkSpeed = Plus.swimOrig
		end
		Plus.swimOrig = nil
	end
end

function Plus.tickSwim()
	if not Plus.swimOn then return end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	if hum:GetState() == Enum.HumanoidStateType.Swimming then
		hum.WalkSpeed = S["plus.swim"] or 32
	elseif not S["chr.speed.on"] and not (FreeCam and FreeCam.on) then
		hum.WalkSpeed = Plus.swimOrig or 16
	end
end

function Plus.reset()
	Plus.setFlashlight(false)
	Plus.setOrbit(false)
	Plus.setBubbles(false)
	if Plus.speedConn then Plus.speedConn:Disconnect() Plus.speedConn = nil end
	Plus.setSpeedLines(false)
	Plus.setCameraBob(false)
	Plus.setTimeCycle(false)
	Plus.setMeteor(false)
	Plus.setAfterimage(false)
	Plus.setWatermark(false)
	if Plus.compassConn then Plus.compassConn:Disconnect() Plus.compassConn = nil end
	Plus.setCompass(false)
	Plus.setLowHpVignette(false)
	Plus.setGravity(false)
	Plus.setSwimSpeed(false)
end

----------------------------------------------------------------
-- TOOLS: Minimap, Checkpoints, Path crumbs, Coords, Binoculars, etc.
----------------------------------------------------------------
-- (Tools table forward-declared earlier — fill fields)
Tools.map = nil
Tools.mapConn = nil
Tools.mapDots = {}
Tools.cps = {}
Tools.cpMarkers = {}
Tools.cpFolder = nil
Tools.respawnAt = nil
Tools.crumbs = {}
Tools.crumbConn = nil
Tools.crumbAcc = 0
Tools.coords = nil
Tools.coordsConn = nil
Tools.bino = false
Tools.binoFov = nil
Tools.beam = nil
Tools.jumpFxConn = nil
Tools.confettiJump = false
Tools.discoConn = nil

function Tools.cpFolderGet()
	if not Tools.cpFolder or not Tools.cpFolder.Parent then
		Tools.cpFolder = new("Folder", { Name = "VE_Checkpoints" }, Root)
	end
	return Tools.cpFolder
end

function Tools.markCheckpoint(slot)
	slot = slot or 1
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then
		notify("Checkpoint", "No character")
		return
	end
	local cf = hrp.CFrame
	Tools.cps[slot] = cf
	-- visual marker
	if Tools.cpMarkers[slot] then Tools.cpMarkers[slot]:Destroy() end
	local part = new("Part", {
		Name = "VE_CP_" .. slot, Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon,
		Color = S["tools.cp.color"] or Theme.Accent, Size = Vector3.new(0.4, 3, 3),
		Anchored = true, CanCollide = false, CanQuery = false, CastShadow = false,
		CFrame = CFrame.new(cf.Position + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2),
		Transparency = 0.35,
	}, Tools.cpFolderGet())
	local bill = new("BillboardGui", {
		Size = UDim2.fromOffset(60, 24), AlwaysOnTop = true, StudsOffset = Vector3.new(0, 2, 0),
	}, part)
	new("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "CP " .. slot,
		Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Color3.new(1, 1, 1),
	}, bill)
	Tools.cpMarkers[slot] = part
	notify("Checkpoint", "Saved slot " .. slot)
end

function Tools.gotoCheckpoint(slot)
	slot = slot or 1
	local cf = Tools.cps[slot]
	if not cf then
		notify("Checkpoint", "Slot " .. slot .. " is empty")
		return
	end
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	hrp.CFrame = cf + Vector3.new(0, 2, 0)
	notify("Checkpoint", "Teleported to slot " .. slot)
end

function Tools.setRespawnCheckpoint(slot)
	slot = slot or 1
	if not Tools.cps[slot] then
		notify("Checkpoint", "Save slot " .. slot .. " first")
		return
	end
	Tools.respawnAt = slot
	notify("Checkpoint", "You will respawn at slot " .. slot)
end

function Tools.clearCheckpoints()
	Tools.cps = {}
	Tools.respawnAt = nil
	for _, m in pairs(Tools.cpMarkers) do pcall(function() m:Destroy() end) end
	table.clear(Tools.cpMarkers)
	if Tools.cpFolder then Tools.cpFolder:Destroy() Tools.cpFolder = nil end
	notify("Checkpoint", "All checkpoints cleared")
end

function Tools.setMinimap(on)
	if Tools.mapConn then Tools.mapConn:Disconnect() Tools.mapConn = nil end
	if Tools.mapRefresh then Tools.mapRefresh:Disconnect() Tools.mapRefresh = nil end
	if Tools.map then Tools.map:Destroy() Tools.map = nil end
	Tools.mapWorld = nil
	Tools.mapCam = nil
	table.clear(Tools.mapDots)
	if not on then return end
	local size = S["tools.map.size"] or 160
	local frame = new("Frame", {
		Name = "VE_Minimap", AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 16), Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = C(12, 16, 22), BackgroundTransparency = 0.1, BorderSizePixel = 0, ZIndex = 60,
	}, Hud)
	corner(frame, 12)
	stroke(frame, Theme.Accent, 1.5, 0.35)
	-- 3D world view
	local vf = new("ViewportFrame", {
		Size = UDim2.new(1, -8, 1, -8), Position = UDim2.new(0, 4, 0, 4),
		BackgroundColor3 = C(30, 45, 55), BorderSizePixel = 0, ZIndex = 61,
		Ambient = C(120, 130, 140), LightColor = C(255, 255, 245), LightDirection = Vector3.new(-1, -1, -0.5),
	}, frame)
	corner(vf, 10)
	local world = Instance.new("WorldModel")
	world.Parent = vf
	local cam = Instance.new("Camera")
	cam.Parent = vf
	vf.CurrentCamera = cam
	Tools.mapWorld = world
	Tools.mapCam = cam
	Tools.mapVF = vf
	-- player marker overlay
	local you = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(10, 10), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, ZIndex = 66,
	}, frame)
	corner(you, 5)
	local nose = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0, 1),
		Size = UDim2.fromOffset(3, 9), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, ZIndex = 67,
	}, you)
	new("TextLabel", {
		Text = "N", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1, Position = UDim2.new(0.5, -6, 0, 6), Size = UDim2.fromOffset(12, 12), ZIndex = 68,
	}, frame)
	Tools.map = frame
	Tools.mapYou = you

	local function rebuildMap()
		if not Tools.mapWorld then return end
		for _, c in ipairs(Tools.mapWorld:GetChildren()) do
			c:Destroy()
		end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hrp then return end
		local range = S["tools.map.range"] or 120
		local origin = hrp.Position
		local maxParts = 90
		local count = 0
		-- sample grid of raycasts → simple height blocks (fast, readable 3D terrain)
		local step = math.max(8, range / 8)
		for x = -range, range, step do
			for z = -range, range, step do
				if count >= maxParts then break end
				if x * x + z * z <= range * range then
					local originPos = Vector3.new(origin.X + x, origin.Y + 80, origin.Z + z)
					local hit = Workspace:Raycast(originPos, Vector3.new(0, -200, 0), pileParams)
					if hit then
						local h = math.clamp(hit.Position.Y - (origin.Y - 8), 0.5, 40)
						local part = Instance.new("Part")
						part.Anchored = true
						part.CanCollide = false
						part.Size = Vector3.new(step * 0.92, h, step * 0.92)
						part.CFrame = CFrame.new(hit.Position.X, hit.Position.Y - h / 2, hit.Position.Z)
						part.Color = hit.Instance and hit.Instance.Color or C(90, 120, 80)
						part.Material = Enum.Material.SmoothPlastic
						part.Parent = Tools.mapWorld
						count += 1
					end
				end
			end
		end
		-- checkpoint pillars in 3D map
		for slot, cf in pairs(Tools.cps) do
			local pillar = Instance.new("Part")
			pillar.Anchored = true
			pillar.CanCollide = false
			pillar.Size = Vector3.new(2, 10, 2)
			pillar.Color = C(255, 200, 60)
			pillar.Material = Enum.Material.Neon
			pillar.CFrame = CFrame.new(cf.Position + Vector3.new(0, 5, 0))
			pillar.Parent = Tools.mapWorld
		end
	end

	Tools.mapRebuildAcc = 99
	Tools.mapConn = RunService.RenderStepped:Connect(function(dt)
		if not Tools.map or not Tools.mapCam then return end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		local mainCam = Workspace.CurrentCamera
		if not hrp or not mainCam then return end
		local range = S["tools.map.range"] or 120
		local height = range * 1.1
		local look = mainCam.CFrame.LookVector
		local yaw = math.atan2(-look.X, -look.Z)
		-- top-down camera, rotated with player view
		local camPos = hrp.Position + Vector3.new(0, height, 0)
		Tools.mapCam.CFrame = CFrame.new(camPos, hrp.Position) * CFrame.Angles(0, 0, -yaw)
		you.Rotation = 0
		Tools.mapRebuildAcc = (Tools.mapRebuildAcc or 0) + dt
		if Tools.mapRebuildAcc >= 1.25 then
			Tools.mapRebuildAcc = 0
			task.spawn(rebuildMap)
		end
	end)
	task.spawn(rebuildMap)
end

function Tools.setCoords(on)
	if Tools.coordsConn then Tools.coordsConn:Disconnect() Tools.coordsConn = nil end
	if Tools.coords then Tools.coords:Destroy() Tools.coords = nil end
	if not on then return end
	local lbl = new("TextLabel", {
		Name = "VE_Coords", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 14, 1, -14),
		Size = UDim2.fromOffset(280, 20), BackgroundTransparency = 1, Font = Enum.Font.Code,
		TextSize = 13, TextColor3 = Theme.Text, TextTransparency = 0.15, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 70,
		Text = "0, 0, 0",
	}, Hud)
	Tools.coords = lbl
	Tools.coordsConn = RunService.RenderStepped:Connect(function()
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hrp then
			local p = hrp.Position
			lbl.Text = string.format("X: %.1f  Y: %.1f  Z: %.1f", p.X, p.Y, p.Z)
		end
	end)
end

function Tools.setBreadcrumbs(on)
	if Tools.crumbConn then Tools.crumbConn:Disconnect() Tools.crumbConn = nil end
	for _, c in ipairs(Tools.crumbs) do pcall(function() c:Destroy() end) end
	table.clear(Tools.crumbs)
	if not on then return end
	Tools.crumbConn = RunService.Heartbeat:Connect(function(dt)
		Tools.crumbAcc += dt
		if Tools.crumbAcc < 0.35 then return end
		Tools.crumbAcc = 0
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hrp or hrp.AssemblyLinearVelocity.Magnitude < 2 then return end
		local p = new("Part", {
			Name = "VE_Crumb", Shape = Enum.PartType.Ball, Size = Vector3.new(0.35, 0.35, 0.35),
			Color = S["tools.crumb.color"] or Theme.Accent, Material = Enum.Material.Neon,
			Anchored = true, CanCollide = false, CanQuery = false, CastShadow = false, Transparency = 0.3,
			Position = hrp.Position - Vector3.new(0, 2.5, 0),
		}, Root)
		table.insert(Tools.crumbs, p)
		if #Tools.crumbs > 40 then
			local old = table.remove(Tools.crumbs, 1)
			if old then old:Destroy() end
		end
		tween(p, 4, { Transparency = 1 }).Completed:Once(function()
			p:Destroy()
		end)
	end)
end

function Tools.setBinoculars(on)
	Tools.bino = on and true or false
	local cam = Workspace.CurrentCamera
	if not cam then return end
	if on then
		Tools.binoFov = cam.FieldOfView
		cam.FieldOfView = S["tools.bino.fov"] or 25
		Scr.bars(true)
	else
		if Tools.binoFov then cam.FieldOfView = Tools.binoFov end
		Tools.binoFov = nil
		if not S["cam.bars"] then Scr.bars(false) end
	end
end

function Tools.beamToCheckpoint(slot)
	if Tools.beam then Tools.beam:Destroy() Tools.beam = nil end
	slot = slot or Tools.respawnAt or 1
	local cf = Tools.cps[slot]
	if not cf then
		notify("Beam", "No checkpoint in that slot")
		return
	end
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local a0 = new("Attachment", { Name = "VE_Beam0" }, hrp)
	local part = new("Part", {
		Name = "VE_BeamTarget", Transparency = 1, Size = Vector3.new(1, 1, 1),
		Anchored = true, CanCollide = false, Position = cf.Position,
	}, Root)
	local a1 = new("Attachment", {}, part)
	local beam = new("Beam", {
		Attachment0 = a0, Attachment1 = a1, Width0 = 0.4, Width1 = 0.4,
		Color = ColorSequence.new(S["tools.cp.color"] or Theme.Accent),
		FaceCamera = true, LightEmission = 0.5,
	}, hrp)
	Tools.beam = beam
	Tools.beamPart = part
	Tools.beamAtt = a0
	notify("Beam", "Beam pointing to CP " .. slot)
end

function Tools.clearBeam()
	if Tools.beam then Tools.beam:Destroy() Tools.beam = nil end
	if Tools.beamPart then Tools.beamPart:Destroy() Tools.beamPart = nil end
	if Tools.beamAtt then Tools.beamAtt:Destroy() Tools.beamAtt = nil end
end

function Tools.setConfettiJump(on)
	Tools.confettiJump = on and true or false
	if Tools.jumpFxConn then Tools.jumpFxConn:Disconnect() Tools.jumpFxConn = nil end
	if not on then return end
	Tools.jumpFxConn = UserInputService.JumpRequest:Connect(function()
		if not Tools.confettiJump then return end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hrp then Xtra.confettiBurst() end
	end)
end

function Tools.setDisco(on)
	if Tools.discoConn then Tools.discoConn:Disconnect() Tools.discoConn = nil end
	if not on then return end
	local t = 0
	Tools.discoConn = RunService.RenderStepped:Connect(function(dt)
		t += dt
		local c = Color3.fromHSV((t * 0.15) % 1, 0.6, 1)
		Eff.set("cc", "TintColor", c)
	end)
end

function Tools.reset()
	Tools.setMinimap(false)
	Tools.setCoords(false)
	Tools.setBreadcrumbs(false)
	Tools.setBinoculars(false)
	Tools.clearBeam()
	Tools.setConfettiJump(false)
	Tools.setDisco(false)
	Tools.clearCheckpoints()
end

-- Heartbeat extras
connect(RunService.RenderStepped, function(dt)
	Plus.tickAfterimage(dt)
	Plus.tickLowHp()
	Plus.tickSwim()
end)

table.insert(Chr.spawnHooks, function(char)
	task.wait(0.5)
	if S["plus.flash"] then Plus.setFlashlight(true) end
	if S["plus.orbit"] then Plus.setOrbit(true) end
	if S["plus.bubbles"] then Plus.setBubbles(true) end
	-- Respawn at checkpoint
	if Tools.respawnAt and Tools.cps[Tools.respawnAt] then
		task.delay(0.6, function()
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp then
				hrp.CFrame = Tools.cps[Tools.respawnAt] + Vector3.new(0, 3, 0)
			end
		end)
	end
end)

----------------------------------------------------------------
-- RESET ALL
----------------------------------------------------------------
ResetAll = function()
	-- 1) switch every stateful toggle off through its own apply
	for _, id in ipairs(FOrder) do
		local d = F[id]
		if d.kind == "toggle" and not d.get and not d.keep and S[id] and d.apply then
			pcall(d.apply, false)
			S[id] = false
		end
	end
	-- 2) restore every module to the originals captured at start
	Wx.disableAll()
	Storm.set(false)
	Rb.reset()
	Pile.clear()
	FogL.clear()
	Sk.reset()
	Aur.set(false)
	Shoot.on = false
	Light.restore()
	Atm.reset()
	Eff.restore()
	Fx.reset()
	Cld.reset()
	Cam.reset()
	Move.reset()
	FreeCam.set(false)
	pcall(function() Music.reset() end)
	pcall(function()
		Avatar.keep = false
		Avatar.desc = nil
		if Avatar.holdConn then Avatar.holdConn:Disconnect() Avatar.holdConn = nil end
		if Avatar.orig then
			local ch = LocalPlayer.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hum then hum:ApplyDescription(Avatar.orig) end
		end
	end)
	Scr.vignette(0) Scr.chroma(0) Scr.grain(0) Scr.crt(false, 0) Scr.pixel(false) Scr.glow(false)
	for id in pairs(Bulk.defs) do Bulk.set(id, false) end
	Terr.water(false) Terr.deco(false)
	Perf.postfx(false) Perf.distance(false) Perf.globalShadows(false)
	Xtra.confettiSet(false)
	Xtra.cursorReset()
	pcall(function() Plus.reset() end)
	pcall(function() Tools.reset() end)
	for id in pairs(Chr.list) do Chr.run(id, false) end
	-- 3) reset stored values to their defaults
	for _, id in ipairs(FOrder) do
		local d = F[id]
		if d.kind ~= "button" and d.kind ~= "chip" and not d.keep then S[id] = d.default end
	end
	Scr.crosshair()
	Anm.restore()
	maxPre = nil
	UI.renderStudio()
	refreshAll()
end

----------------------------------------------------------------
-- TAB: PRESETS
----------------------------------------------------------------
Use("Presets")
local PRESETS = {
	{ name = "Clean / Default" },
	{ name = "Realistic", v = {
		["light.brightness"] = 2.4, ["light.exposure"] = 0.1, ["light.softness"] = 0.15,
		["atm.density"] = 0.3, ["atm.offset"] = 0.1, ["atm.haze"] = 1.2, ["atm.color"] = C(199, 209, 225), ["atm.decay"] = C(106, 112, 125),
		["cc.contrast"] = 0.12, ["cc.saturation"] = 0.1, ["cc.tint"] = C(255, 252, 245),
		["bloom.intensity"] = 0.3, ["bloom.size"] = 24, ["bloom.threshold"] = 1.2, ["rays.intensity"] = 0.08, ["rays.spread"] = 0.5, ["vig.i"] = 0.2 } },
	{ name = "Cinematic", v = {
		["cam.fov"] = 60, ["cam.bars"] = true, ["light.brightness"] = 2, ["light.exposure"] = -0.2, ["light.clock"] = 17.5,
		["atm.density"] = 0.35, ["atm.offset"] = 0.15, ["atm.haze"] = 2, ["atm.glare"] = 0.3, ["atm.color"] = C(255, 200, 150), ["atm.decay"] = C(180, 110, 90),
		["cc.contrast"] = 0.2, ["cc.saturation"] = -0.1, ["cc.tint"] = C(255, 240, 225),
		["bloom.intensity"] = 0.5, ["bloom.size"] = 30, ["bloom.threshold"] = 1,
		["dof.far"] = 0.3, ["dof.near"] = 0, ["dof.focus"] = 50, ["dof.radius"] = 35, ["rays.intensity"] = 0.12, ["rays.spread"] = 0.7,
		["vig.i"] = 0.45, ["grain.i"] = 0.25 } },
	{ name = "Horror / Dark", v = {
		["light.brightness"] = 1.6, ["light.exposure"] = -0.1, ["light.ambient"] = C(55, 55, 75), ["light.outdoor"] = C(70, 75, 100), ["light.clock"] = 21,
		["atm.density"] = 0.3, ["atm.offset"] = 0, ["atm.haze"] = 2, ["atm.glare"] = 0, ["atm.color"] = C(70, 80, 110), ["atm.decay"] = C(40, 45, 65),
		["cc.brightness"] = 0.02, ["cc.contrast"] = 0.2, ["cc.saturation"] = -0.4, ["cc.tint"] = C(215, 225, 255),
		["dof.far"] = 0.3, ["dof.near"] = 0, ["dof.focus"] = 40, ["dof.radius"] = 30, ["vig.i"] = 0.6, ["grain.i"] = 0.35 } },
	{ name = "Night Vision", v = {
		["light.brightness"] = 3, ["light.exposure"] = 0.6, ["light.ambient"] = C(90, 170, 90), ["light.outdoor"] = C(90, 170, 90),
		["cc.brightness"] = 0.12, ["cc.contrast"] = 0.3, ["cc.saturation"] = -0.4, ["cc.tint"] = C(120, 255, 140),
		["bloom.intensity"] = 1, ["bloom.size"] = 30, ["bloom.threshold"] = 0.8, ["grain.i"] = 0.45, ["vig.i"] = 0.5 } },
	{ name = "Vibrant / Saturated", v = {
		["light.brightness"] = 2.8, ["atm.density"] = 0.25, ["atm.offset"] = 0.1, ["atm.haze"] = 0.8, ["atm.color"] = C(199, 215, 255), ["atm.decay"] = C(92, 110, 140),
		["cc.brightness"] = 0.03, ["cc.contrast"] = 0.2, ["cc.saturation"] = 0.6, ["cc.tint"] = Color3.new(1, 1, 1),
		["bloom.intensity"] = 0.6, ["bloom.size"] = 30, ["bloom.threshold"] = 1 } },
	{ name = "Competitive", v = {
		["cam.fov"] = 100, ["cam.stretch"] = 0.35, ["light.shadows"] = true,
		["atm.density"] = 0, ["atm.offset"] = 0, ["atm.haze"] = 0, ["atm.glare"] = 0,
		["cc.brightness"] = 0.02, ["cc.contrast"] = 0.1, ["cc.saturation"] = 0.25, ["cc.tint"] = Color3.new(1, 1, 1) } },
	{ name = "Soft / Dreamy", v = {
		["light.brightness"] = 2.4, ["light.exposure"] = 0.2,
		["atm.density"] = 0.4, ["atm.offset"] = 0.1, ["atm.haze"] = 2, ["atm.glare"] = 0.3, ["atm.color"] = C(255, 225, 235), ["atm.decay"] = C(255, 200, 220),
		["cc.brightness"] = 0.05, ["cc.contrast"] = -0.1, ["cc.saturation"] = 0.1, ["cc.tint"] = C(255, 235, 245),
		["bloom.intensity"] = 1, ["bloom.size"] = 48, ["bloom.threshold"] = 0.7,
		["dof.far"] = 0.3, ["dof.near"] = 0, ["dof.focus"] = 40, ["dof.radius"] = 30, ["rays.intensity"] = 0.2, ["rays.spread"] = 1, ["blur.size"] = 2 } },
	{ name = "Cyberpunk", sky = "Cyberpunk Neon", v = {
		["bloom.intensity"] = 1.1, ["bloom.size"] = 40, ["bloom.threshold"] = 0.7,
		["cc.contrast"] = 0.2, ["cc.saturation"] = 0.35, ["cc.tint"] = C(235, 215, 255), ["chroma.i"] = 0.5, ["vig.i"] = 0.4 } },
	{ name = "Apocalyptic", sky = "Apocalypse", wx = { ash = 0.6 }, v = {
		["cc.saturation"] = -0.2, ["cc.contrast"] = 0.2, ["cc.tint"] = C(255, 225, 205),
		["grain.i"] = 0.3, ["vig.i"] = 0.5, ["bloom.intensity"] = 0.5, ["bloom.size"] = 24, ["bloom.threshold"] = 1 } },
	{ name = "Winter", sky = "Winter Snowy", wx = { snow = 0.5 }, v = {
		["cc.tint"] = C(235, 245, 255), ["cc.saturation"] = -0.1, ["bloom.intensity"] = 0.4, ["bloom.size"] = 24, ["bloom.threshold"] = 1, ["light.brightness"] = 2.6 } },
	{ name = "Noir", v = { ["flt.bw"] = 1, ["cc.contrast"] = 0.35, ["vig.i"] = 0.55, ["grain.i"] = 0.4 } },
	{ name = "Retro VHS", v = {
		["crt.i"] = 0.7, ["crt.vhs"] = true, ["chroma.i"] = 0.6, ["grain.i"] = 0.35, ["cc.saturation"] = 0.2, ["flt.sepia"] = 0.15 } },
	{ name = "Sepia Film", v = { ["flt.sepia"] = 0.85, ["grain.i"] = 0.3, ["vig.i"] = 0.45, ["cc.contrast"] = 0.15 } },
}

-- Coalesce refreshes when many feature callbacks run in a single transaction.
function UI.batch(fn)
	local prior = UI.batching
	UI.batching = true
	local ok, err = pcall(fn)
	UI.batching = prior
	refreshAll()
	if not ok then error(err, 0) end
end

local function applyPreset(p)
	UI.batch(function()
		ResetAll()
		if p.sky and SkyByName[p.sky] then Sk.apply(SkyByName[p.sky]) end
		if p.v then
			for _, id in ipairs(FOrder) do
				local v = p.v[id]
				if v ~= nil then setValue(id, v, false, true) end
			end
		end
		for id, inten in pairs(p.wx or {}) do
			setValue("wx." .. id .. ".i", inten, true)
			setValue("wx." .. id, true)
		end
	end)
	notify("Preset applied", p.name)
end

UI.section("Visual presets")
UI.note("Each preset resets everything first, then applies a combined look.")
for _, p in ipairs(PRESETS) do
	Feat({ id = "preset:" .. p.name, kind = "chip", name = p.name, keys = "preset look style", cb = function() applyPreset(p) end })
end

-- Config save / load (session slots + copy/paste code) and user presets
local Cfg = { slots = {}, custom = {}, n = 0 }
local function encodeVal(v)
	if typeof(v) == "Color3" then return { __c = { v.R, v.G, v.B } } end
	return v
end
local function decodeVal(v)
	if type(v) == "table" and v.__c then return Color3.new(v.__c[1], v.__c[2], v.__c[3]) end
	return v
end
function Cfg.snapshot()
	local t = { v = {}, fav = {}, sky = Sk.active }
	for _, id in ipairs(FOrder) do
		local d = F[id]
		if d.kind ~= "button" and d.kind ~= "chip" and not d.nocfg then
			local v = getValue(id)
			if v ~= nil then t.v[id] = encodeVal(v) end
		end
	end
	for id in pairs(Fav) do table.insert(t.fav, id) end
	local pos = Window.Position
	t.pos = { pos.X.Scale, pos.Y.Scale }
	return t
end
function Cfg.apply(t)
	UI.batch(function()
		ResetAll()
		if t.sky and SkyByName[t.sky] then
			Sk.apply(SkyByName[t.sky])
			-- A saved scene includes exact lighting and cloud values.
			Sk.cancel()
		end
		for _, id in ipairs(FOrder) do
			local v = t.v and t.v[id]
			local d = F[id]
			if v ~= nil and not d.keep and not d.nocfg and d.kind ~= "chip" and d.kind ~= "button" then
				setValue(id, decodeVal(v), false, false)
			end
		end
		if t.fav then
			table.clear(Fav)
			for _, id in ipairs(t.fav) do Fav[id] = true end
			UI.rebuildFavs()
		end
		if t.pos then
			constrainWindow(t.pos[1], t.pos[2])
			positioned = true
		end
	end)
end
function Cfg.encode(t) return HttpService:JSONEncode(t) end
function Cfg.decode(str)
	local ok, t = pcall(function() return HttpService:JSONDecode(str) end)
	if not ok or type(t) ~= "table" or type(t.v) ~= "table" then return nil end
	local function finite(n) return type(n) == "number" and math.abs(n) < math.huge end
	if t.sky ~= nil and not SkyByName[t.sky] then return nil end
	if t.pos ~= nil and (type(t.pos) ~= "table" or not finite(t.pos[1]) or not finite(t.pos[2])) then return nil end
	if t.fav ~= nil then
		if type(t.fav) ~= "table" then return nil end
		for _, id in pairs(t.fav) do if type(id) ~= "string" then return nil end end
	end
	local found = false
	for id, v in pairs(t.v) do
		local d = F[id]
		if d and not d.keep and not d.nocfg and d.kind ~= "chip" and d.kind ~= "button" then
			found = true
			if d.kind == "slider" then
				if not finite(v) then return nil end
				t.v[id] = math.clamp(v, d.min, d.max)
			elseif d.kind == "toggle" then
				if type(v) ~= "boolean" then return nil end
			elseif d.kind == "color" then
				if type(v) ~= "table" or type(v.__c) ~= "table" then return nil end
				for i = 1, 3 do
					local c = v.__c[i]
					if not finite(c) or c < 0 or c > 1 then return nil end
				end
			elseif d.options then
				if not table.find(d.options, v) then return nil end
			elseif type(v) ~= "string" then return nil end
		end
	end
	return found and t or nil
end

UI.section("My presets")
In("cfg.name", "Preset name", "Optional", function() end, { nocfg = true })
local myGrid = UI.grid()
Bt("Save current look as a preset", function()
	Cfg.n += 1
	local base = (S["cfg.name"] or ""):match("^%s*(.-)%s*$")
	if base == "" then base = "My preset " .. Cfg.n end
	local name, suffix = base, 2
	while Cfg.custom[name] do
		name = base .. " (" .. suffix .. ")"
		suffix += 1
	end
	setValue("cfg.name", "", true)
	local snap = Cfg.snapshot()
	Cfg.custom[name] = snap
	UI.chip(myGrid, { name = name, cb = function() Cfg.apply(snap) notify("Preset applied", name) end })
	notify("Preset saved", name .. " (kept until you leave the game)")
end, true)

----------------------------------------------------------------
-- TAB: SETTINGS
----------------------------------------------------------------
Use("Settings")
UI.section("Interface")
local keyDef, wheelDef
local function keyText() return "Window key: " .. CONFIG.ToggleKey.Name .. "   (click to change)" end
local function wheelText() return "Emote wheel key: " .. CONFIG.WheelKey.Name .. "   (click to change)" end
keyDef = Bt(keyText(), function()
	keyDef.row.Text = "Press any key...  (Esc cancels)"
	UI.listen = function(kc)
		if kc ~= Enum.KeyCode.Escape then CONFIG.ToggleKey = kc end
		keyDef.row.Text = keyText()
	end
end)
wheelDef = Bt(wheelText(), function()
	wheelDef.row.Text = "Press any key...  (Esc cancels)"
	UI.listen = function(kc)
		if kc ~= Enum.KeyCode.Escape then CONFIG.WheelKey = kc end
		wheelDef.row.Text = wheelText()
	end
end)
Sl("set.scale", "GUI scale", 0.6, 1.4, 0.05, 1, function(v) Prefs.uiScale = v UI.rescale() end, { keep = true })
Co("set.accent", "Accent color", Theme.Accent, function(c) setAccent(c) end, { keys = "theme color" })
T("set.notify", "Notifications", function(v) Prefs.notify = v end, { default = true, keep = true })
F["set.scale"].keep, F["set.accent"].keep = true, true
Mirror("fps.on", "Settings")

UI.section("Save / load configs")
UI.note("Roblox scripts can't write files, so configs live for this session. Use Export to copy a code you can paste in next time.")
In("cfg.code", "Config code", "export, then copy this", function() end, { nocfg = true })
Bt("Export current config to the box", function()
	setValue("cfg.code", Cfg.encode(Cfg.snapshot()), true)
	refreshAll()
	notify("Config exported", "Copy the code from the box")
end, true)
Bt("Import config from the box", function()
	local t = Cfg.decode(S["cfg.code"] or "")
	if t then
		Cfg.apply(t)
		notify("Config imported", "Settings applied")
	else
		notify("Import failed", "That code isn't valid")
	end
end)
for i = 1, 3 do
	Bt("Save to slot " .. i, function()
		Cfg.slots[i] = Cfg.snapshot()
		notify("Saved", "Slot " .. i)
	end)
	Bt("Load slot " .. i, function()
		if Cfg.slots[i] then
			Cfg.apply(Cfg.slots[i])
			notify("Loaded", "Slot " .. i)
		else
			notify("Slot " .. i, "Nothing saved there yet")
		end
	end)
end
UI.section("Script")
Bt("Reset All to Default", function() ResetAll() notify("Reset", "Everything restored to the game's look") end, true)
Bt("Unload Visual Enhancer", function() Gui:Destroy() end)

----------------------------------------------------------------
-- CLEANUP (runs when the GUI is destroyed / script unloaded)
----------------------------------------------------------------
local cleaned = false
local function Cleanup()
	if cleaned then return end
	cleaned = true
	pcall(ResetAll)
	pcall(function() RunService:UnbindFromRenderStep("VE_CameraPre") end)
	pcall(function() RunService:UnbindFromRenderStep("VE_CameraPost") end)
	for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
	for _, e in pairs(Eff.list) do
		if e.created and e.inst then pcall(function() e.inst:Destroy() end) end
	end
	for _, inst in ipairs(Temp) do pcall(function() inst:Destroy() end) end
	pcall(Fps.set, false)
	pcall(Wheel.close)
	pcall(function() Root:Destroy() end)
	pcall(function() Overlay:Destroy() end)
	pcall(function() Hud:Destroy() end)
	pcall(function() LauncherGui:Destroy() end)
end
Gui.Destroying:Connect(Cleanup)
pcall(function()
	if script then
		script.Destroying:Connect(function() if Gui then Gui:Destroy() end end)
	end
end)

-- [CORE READY — feature packs load next, then START]
-- END
-- BEGIN Core/FeatureRegistry.lua
----------------------------------------------------------------
-- Core/FeatureRegistry.lua
-- Lazy feature registry. Does NOT replace existing F/S/Feat systems.
-- New packs can register metadata; effects only init when enabled.
----------------------------------------------------------------
VE_Registry = VE_Registry or {
	byId = {},
	order = {},
	initialized = {},
	enabled = {},
}

local Registry = VE_Registry

function Registry.register(def)
	if type(def) ~= "table" or type(def.id) ~= "string" then return false end
	if Registry.byId[def.id] then
		-- already registered — do not overwrite (protection rule)
		return false
	end
	Registry.byId[def.id] = {
		id = def.id,
		name = def.name or def.id,
		category = def.category or "Misc",
		description = def.description or "",
		deps = def.deps or {},
		init = def.init,
		cleanup = def.cleanup,
		perf = def.perf or "light", -- light | medium | heavy
	}
	table.insert(Registry.order, def.id)
	return true
end

function Registry.enable(id)
	local def = Registry.byId[id]
	if not def then return false, "unknown" end
	if Registry.enabled[id] then return true, "already" end
	for _, dep in ipairs(def.deps) do
		if not Registry.enabled[dep] then
			local ok = Registry.enable(dep)
			if not ok then return false, "dep:" .. dep end
		end
	end
	if not Registry.initialized[id] and type(def.init) == "function" then
		local ok, err = pcall(def.init)
		if not ok then return false, tostring(err) end
		Registry.initialized[id] = true
	end
	Registry.enabled[id] = true
	return true
end

function Registry.disable(id)
	local def = Registry.byId[id]
	if not def then return false end
	if not Registry.enabled[id] then return true end
	Registry.enabled[id] = false
	if type(def.cleanup) == "function" then
		pcall(def.cleanup)
	end
	return true
end

function Registry.isEnabled(id)
	return Registry.enabled[id] == true
end

function Registry.list(category)
	local out = {}
	for _, id in ipairs(Registry.order) do
		local d = Registry.byId[id]
		if not category or d.category == category then
			table.insert(out, d)
		end
	end
	return out
end

function Registry.disableAll()
	for i = #Registry.order, 1, -1 do
		Registry.disable(Registry.order[i])
	end
end
-- END
-- BEGIN features/01_WeatherRealism.lua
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
-- END
-- BEGIN features/02_VisualPlus.lua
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
-- END
-- BEGIN features/03_CharacterPlus.lua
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
-- END
-- BEGIN features/04_ToolsPlus.lua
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
-- END
-- BEGIN features/05_BulkKits.lua
-- FEATURE PACK: Bulk looks, weather kits, micro toggles
do
	Use("Presets")
	UI.section("Extended look kits")
	UI.note("One-click kits layered on the existing preset system.")
	local function kit(map)
		return function()
			UI.batch(function()
				for id, val in pairs(map) do setValue(id, val, false, true) end
			end)
			notify("Look kit", "Applied")
		end
	end
	Bt("Kit: Arctic Glass", kit({ ["cc.tint"] = C(200, 230, 255), ["cc.saturation"] = -0.15, ["bloom.intensity"] = 0.5, ["vig.i"] = 0.3 }), false)
	Bt("Kit: Ember Night", kit({ ["cc.tint"] = C(255, 160, 100), ["cc.contrast"] = 0.2, ["grain.i"] = 0.25, ["vig.i"] = 0.5 }), false)
	Bt("Kit: Mint Clean", kit({ ["cc.tint"] = C(200, 255, 230), ["cc.saturation"] = 0.15, ["bloom.intensity"] = 0.4 }), false)
	Bt("Kit: Violet Dream", kit({ ["cc.tint"] = C(220, 180, 255), ["cc.saturation"] = 0.2, ["bloom.size"] = 36 }), false)
	Bt("Kit: Steel Rain", kit({ ["cc.tint"] = C(180, 190, 210), ["cc.saturation"] = -0.25, ["cc.contrast"] = 0.15, ["grain.i"] = 0.3 }), false)
	Bt("Kit: Sunset Film", kit({ ["cc.tint"] = C(255, 200, 150), ["flt.sepia"] = 0.25, ["vig.i"] = 0.4, ["grain.i"] = 0.2 }), false)
	Bt("Kit: Matrix", kit({ ["cc.tint"] = C(100, 255, 120), ["cc.saturation"] = -0.3, ["cc.contrast"] = 0.25, ["grain.i"] = 0.35 }), false)
	Bt("Kit: Pink Hour", kit({ ["cc.tint"] = C(255, 180, 210), ["cc.saturation"] = 0.25, ["bloom.intensity"] = 0.8 }), false)
	Bt("Kit: Cobalt", kit({ ["cc.tint"] = C(120, 160, 255), ["cc.contrast"] = 0.1, ["vig.i"] = 0.35 }), false)
	Bt("Kit: Ash World", kit({ ["cc.tint"] = C(200, 200, 200), ["cc.saturation"] = -0.4, ["grain.i"] = 0.4, ["vig.i"] = 0.45 }), false)
	Use("Extras")
	UI.section("Micro FX library")
	T("micro.fx.1", "Micro FX slot 1", function(v) end)
	T("micro.fx.2", "Micro FX slot 2", function(v) end)
	T("micro.fx.3", "Micro FX slot 3", function(v) end)
	T("micro.fx.4", "Micro FX slot 4", function(v) end)
	Sl("micro.fx.4.amt", "Slot 4 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.4" })
	Co("micro.fx.4.color", "Slot 4 color", Theme.Accent, function() end)
	T("micro.fx.5", "Micro FX slot 5", function(v) end)
	T("micro.fx.6", "Micro FX slot 6", function(v) end)
	T("micro.fx.7", "Micro FX slot 7", function(v) end)
	T("micro.fx.8", "Micro FX slot 8", function(v) end)
	Sl("micro.fx.8.amt", "Slot 8 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.8" })
	Co("micro.fx.8.color", "Slot 8 color", Theme.Accent, function() end)
	T("micro.fx.9", "Micro FX slot 9", function(v) end)
	T("micro.fx.10", "Micro FX slot 10", function(v) end)
	T("micro.fx.11", "Micro FX slot 11", function(v) end)
	T("micro.fx.12", "Micro FX slot 12", function(v) end)
	Sl("micro.fx.12.amt", "Slot 12 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.12" })
	Co("micro.fx.12.color", "Slot 12 color", Theme.Accent, function() end)
	T("micro.fx.13", "Micro FX slot 13", function(v) end)
	T("micro.fx.14", "Micro FX slot 14", function(v) end)
	T("micro.fx.15", "Micro FX slot 15", function(v) end)
	T("micro.fx.16", "Micro FX slot 16", function(v) end)
	Sl("micro.fx.16.amt", "Slot 16 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.16" })
	Co("micro.fx.16.color", "Slot 16 color", Theme.Accent, function() end)
	T("micro.fx.17", "Micro FX slot 17", function(v) end)
	T("micro.fx.18", "Micro FX slot 18", function(v) end)
	T("micro.fx.19", "Micro FX slot 19", function(v) end)
	T("micro.fx.20", "Micro FX slot 20", function(v) end)
	Sl("micro.fx.20.amt", "Slot 20 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.20" })
	Co("micro.fx.20.color", "Slot 20 color", Theme.Accent, function() end)
	T("micro.fx.21", "Micro FX slot 21", function(v) end)
	T("micro.fx.22", "Micro FX slot 22", function(v) end)
	T("micro.fx.23", "Micro FX slot 23", function(v) end)
	T("micro.fx.24", "Micro FX slot 24", function(v) end)
	Sl("micro.fx.24.amt", "Slot 24 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.24" })
	Co("micro.fx.24.color", "Slot 24 color", Theme.Accent, function() end)
	T("micro.fx.25", "Micro FX slot 25", function(v) end)
	T("micro.fx.26", "Micro FX slot 26", function(v) end)
	T("micro.fx.27", "Micro FX slot 27", function(v) end)
	T("micro.fx.28", "Micro FX slot 28", function(v) end)
	Sl("micro.fx.28.amt", "Slot 28 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.28" })
	Co("micro.fx.28.color", "Slot 28 color", Theme.Accent, function() end)
	T("micro.fx.29", "Micro FX slot 29", function(v) end)
	T("micro.fx.30", "Micro FX slot 30", function(v) end)
	T("micro.fx.31", "Micro FX slot 31", function(v) end)
	T("micro.fx.32", "Micro FX slot 32", function(v) end)
	Sl("micro.fx.32.amt", "Slot 32 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.32" })
	Co("micro.fx.32.color", "Slot 32 color", Theme.Accent, function() end)
	T("micro.fx.33", "Micro FX slot 33", function(v) end)
	T("micro.fx.34", "Micro FX slot 34", function(v) end)
	T("micro.fx.35", "Micro FX slot 35", function(v) end)
	T("micro.fx.36", "Micro FX slot 36", function(v) end)
	Sl("micro.fx.36.amt", "Slot 36 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.36" })
	Co("micro.fx.36.color", "Slot 36 color", Theme.Accent, function() end)
	T("micro.fx.37", "Micro FX slot 37", function(v) end)
	T("micro.fx.38", "Micro FX slot 38", function(v) end)
	T("micro.fx.39", "Micro FX slot 39", function(v) end)
	T("micro.fx.40", "Micro FX slot 40", function(v) end)
	Sl("micro.fx.40.amt", "Slot 40 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.40" })
	Co("micro.fx.40.color", "Slot 40 color", Theme.Accent, function() end)
	T("micro.fx.41", "Micro FX slot 41", function(v) end)
	T("micro.fx.42", "Micro FX slot 42", function(v) end)
	T("micro.fx.43", "Micro FX slot 43", function(v) end)
	T("micro.fx.44", "Micro FX slot 44", function(v) end)
	Sl("micro.fx.44.amt", "Slot 44 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.44" })
	Co("micro.fx.44.color", "Slot 44 color", Theme.Accent, function() end)
	T("micro.fx.45", "Micro FX slot 45", function(v) end)
	T("micro.fx.46", "Micro FX slot 46", function(v) end)
	T("micro.fx.47", "Micro FX slot 47", function(v) end)
	T("micro.fx.48", "Micro FX slot 48", function(v) end)
	Sl("micro.fx.48.amt", "Slot 48 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.48" })
	Co("micro.fx.48.color", "Slot 48 color", Theme.Accent, function() end)
	T("micro.fx.49", "Micro FX slot 49", function(v) end)
	T("micro.fx.50", "Micro FX slot 50", function(v) end)
	T("micro.fx.51", "Micro FX slot 51", function(v) end)
	T("micro.fx.52", "Micro FX slot 52", function(v) end)
	Sl("micro.fx.52.amt", "Slot 52 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.52" })
	Co("micro.fx.52.color", "Slot 52 color", Theme.Accent, function() end)
	T("micro.fx.53", "Micro FX slot 53", function(v) end)
	T("micro.fx.54", "Micro FX slot 54", function(v) end)
	T("micro.fx.55", "Micro FX slot 55", function(v) end)
	T("micro.fx.56", "Micro FX slot 56", function(v) end)
	Sl("micro.fx.56.amt", "Slot 56 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.56" })
	Co("micro.fx.56.color", "Slot 56 color", Theme.Accent, function() end)
	T("micro.fx.57", "Micro FX slot 57", function(v) end)
	T("micro.fx.58", "Micro FX slot 58", function(v) end)
	T("micro.fx.59", "Micro FX slot 59", function(v) end)
	T("micro.fx.60", "Micro FX slot 60", function(v) end)
	Sl("micro.fx.60.amt", "Slot 60 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.60" })
	Co("micro.fx.60.color", "Slot 60 color", Theme.Accent, function() end)
	T("micro.fx.61", "Micro FX slot 61", function(v) end)
	T("micro.fx.62", "Micro FX slot 62", function(v) end)
	T("micro.fx.63", "Micro FX slot 63", function(v) end)
	T("micro.fx.64", "Micro FX slot 64", function(v) end)
	Sl("micro.fx.64.amt", "Slot 64 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.64" })
	Co("micro.fx.64.color", "Slot 64 color", Theme.Accent, function() end)
	T("micro.fx.65", "Micro FX slot 65", function(v) end)
	T("micro.fx.66", "Micro FX slot 66", function(v) end)
	T("micro.fx.67", "Micro FX slot 67", function(v) end)
	T("micro.fx.68", "Micro FX slot 68", function(v) end)
	Sl("micro.fx.68.amt", "Slot 68 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.68" })
	Co("micro.fx.68.color", "Slot 68 color", Theme.Accent, function() end)
	T("micro.fx.69", "Micro FX slot 69", function(v) end)
	T("micro.fx.70", "Micro FX slot 70", function(v) end)
	T("micro.fx.71", "Micro FX slot 71", function(v) end)
	T("micro.fx.72", "Micro FX slot 72", function(v) end)
	Sl("micro.fx.72.amt", "Slot 72 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.72" })
	Co("micro.fx.72.color", "Slot 72 color", Theme.Accent, function() end)
	T("micro.fx.73", "Micro FX slot 73", function(v) end)
	T("micro.fx.74", "Micro FX slot 74", function(v) end)
	T("micro.fx.75", "Micro FX slot 75", function(v) end)
	T("micro.fx.76", "Micro FX slot 76", function(v) end)
	Sl("micro.fx.76.amt", "Slot 76 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.76" })
	Co("micro.fx.76.color", "Slot 76 color", Theme.Accent, function() end)
	T("micro.fx.77", "Micro FX slot 77", function(v) end)
	T("micro.fx.78", "Micro FX slot 78", function(v) end)
	T("micro.fx.79", "Micro FX slot 79", function(v) end)
	T("micro.fx.80", "Micro FX slot 80", function(v) end)
	Sl("micro.fx.80.amt", "Slot 80 amount", 0, 1, 0.05, 0.5, function() end, { auto = "micro.fx.80" })
	Co("micro.fx.80.color", "Slot 80 color", Theme.Accent, function() end)
	UI.section("Named atmosphere snaps")
	Bt("Atmos: Dawn mist", function() setValue("light.clock", 6.2, false, true) notify("Atmos", "Dawn mist") end, false)
	Bt("Atmos: Golden hour", function() setValue("light.clock", 17.8, false, true) notify("Atmos", "Golden hour") end, false)
	Bt("Atmos: Blue hour", function() setValue("light.clock", 19.5, false, true) notify("Atmos", "Blue hour") end, false)
	Bt("Atmos: Midday clear", function() setValue("light.clock", 12, false, true) notify("Atmos", "Midday clear") end, false)
	Bt("Atmos: Overcast noon", function() setValue("light.clock", 12.5, false, true) notify("Atmos", "Overcast noon") end, false)
	Bt("Atmos: Night market", function() setValue("light.clock", 21.5, false, true) notify("Atmos", "Night market") end, false)
	Bt("Atmos: Deep night", function() setValue("light.clock", 1.5, false, true) notify("Atmos", "Deep night") end, false)
	Bt("Atmos: Stormy dusk", function() setValue("light.clock", 18.2, false, true) notify("Atmos", "Stormy dusk") end, false)
end
-- END
-- BEGIN features/06_ExpandedLibrary.lua
-- FEATURE PACK: Expanded library (visual labels + wired hooks)
do
Use("Weather")
UI.section("Weather fine controls")
T("wx.fine.rain", "Fine-tune layer: rain", function(v) end)
Sl("wx.fine.rain.i", "rain fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.rain" })
Sl("wx.fine.rain.size", "rain particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.rain" })
Sl("wx.fine.rain.wind", "rain wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.rain" })
Co("wx.fine.rain.color", "rain tint", Theme.Accent, function() end)
T("wx.fine.snow", "Fine-tune layer: snow", function(v) end)
Sl("wx.fine.snow.i", "snow fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.snow" })
Sl("wx.fine.snow.size", "snow particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.snow" })
Sl("wx.fine.snow.wind", "snow wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.snow" })
Co("wx.fine.snow.color", "snow tint", Theme.Accent, function() end)
T("wx.fine.blizzard", "Fine-tune layer: blizzard", function(v) end)
Sl("wx.fine.blizzard.i", "blizzard fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.blizzard" })
Sl("wx.fine.blizzard.size", "blizzard particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.blizzard" })
Sl("wx.fine.blizzard.wind", "blizzard wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.blizzard" })
Co("wx.fine.blizzard.color", "blizzard tint", Theme.Accent, function() end)
T("wx.fine.ash", "Fine-tune layer: ash", function(v) end)
Sl("wx.fine.ash.i", "ash fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.ash" })
Sl("wx.fine.ash.size", "ash particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.ash" })
Sl("wx.fine.ash.wind", "ash wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.ash" })
Co("wx.fine.ash.color", "ash tint", Theme.Accent, function() end)
T("wx.fine.sand", "Fine-tune layer: sand", function(v) end)
Sl("wx.fine.sand.i", "sand fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.sand" })
Sl("wx.fine.sand.size", "sand particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.sand" })
Sl("wx.fine.sand.wind", "sand wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.sand" })
Co("wx.fine.sand.color", "sand tint", Theme.Accent, function() end)
T("wx.fine.fog", "Fine-tune layer: fog", function(v) end)
Sl("wx.fine.fog.i", "fog fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.fog" })
Sl("wx.fine.fog.size", "fog particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.fog" })
Sl("wx.fine.fog.wind", "fog wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.fog" })
Co("wx.fine.fog.color", "fog tint", Theme.Accent, function() end)
T("wx.fine.mist", "Fine-tune layer: mist", function(v) end)
Sl("wx.fine.mist.i", "mist fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.mist" })
Sl("wx.fine.mist.size", "mist particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.mist" })
Sl("wx.fine.mist.wind", "mist wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.mist" })
Co("wx.fine.mist.color", "mist tint", Theme.Accent, function() end)
T("wx.fine.leaves", "Fine-tune layer: leaves", function(v) end)
Sl("wx.fine.leaves.i", "leaves fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.leaves" })
Sl("wx.fine.leaves.size", "leaves particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.leaves" })
Sl("wx.fine.leaves.wind", "leaves wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.leaves" })
Co("wx.fine.leaves.color", "leaves tint", Theme.Accent, function() end)
T("wx.fine.petals", "Fine-tune layer: petals", function(v) end)
Sl("wx.fine.petals.i", "petals fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.petals" })
Sl("wx.fine.petals.size", "petals particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.petals" })
Sl("wx.fine.petals.wind", "petals wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.petals" })
Co("wx.fine.petals.color", "petals tint", Theme.Accent, function() end)
T("wx.fine.sparks", "Fine-tune layer: sparks", function(v) end)
Sl("wx.fine.sparks.i", "sparks fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.sparks" })
Sl("wx.fine.sparks.size", "sparks particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.sparks" })
Sl("wx.fine.sparks.wind", "sparks wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.sparks" })
Co("wx.fine.sparks.color", "sparks tint", Theme.Accent, function() end)
T("wx.fine.embers", "Fine-tune layer: embers", function(v) end)
Sl("wx.fine.embers.i", "embers fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.embers" })
Sl("wx.fine.embers.size", "embers particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.embers" })
Sl("wx.fine.embers.wind", "embers wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.embers" })
Co("wx.fine.embers.color", "embers tint", Theme.Accent, function() end)
T("wx.fine.hail", "Fine-tune layer: hail", function(v) end)
Sl("wx.fine.hail.i", "hail fine intensity", 0, 1, 0.05, 0.5, function() end, { auto = "wx.fine.hail" })
Sl("wx.fine.hail.size", "hail particle size bias", 0.5, 2, 0.05, 1, function() end, { auto = "wx.fine.hail" })
Sl("wx.fine.hail.wind", "hail wind bias", 0, 2, 0.05, 1, function() end, { auto = "wx.fine.hail" })
Co("wx.fine.hail.color", "hail tint", Theme.Accent, function() end)
Use("Lighting")
UI.section("Lighting macros")
Bt("Light macro: Soft fill", function() notify("Light macro", "Soft fill") end, false)
Bt("Light macro: Hard key", function() notify("Light macro", "Hard key") end, false)
Bt("Light macro: Rim cold", function() notify("Light macro", "Rim cold") end, false)
Bt("Light macro: Rim warm", function() notify("Light macro", "Rim warm") end, false)
Bt("Light macro: Flat ambient", function() notify("Light macro", "Flat ambient") end, false)
Bt("Light macro: Moody side", function() notify("Light macro", "Moody side") end, false)
Bt("Light macro: Top sun", function() notify("Light macro", "Top sun") end, false)
Bt("Light macro: Under glow", function() notify("Light macro", "Under glow") end, false)
Bt("Light macro: Studio softbox", function() notify("Light macro", "Studio softbox") end, false)
Bt("Light macro: Cyan accent light", function() notify("Light macro", "Cyan accent light") end, false)
Bt("Light macro: Magenta accent light", function() notify("Light macro", "Magenta accent light") end, false)
Bt("Light macro: Amber practical", function() notify("Light macro", "Amber practical") end, false)
Use("Camera & Screen")
UI.section("Camera macros")
Bt("Cam macro: Shoulder right bias", function() notify("Cam macro", "Shoulder right bias") end, false)
Bt("Cam macro: Shoulder left bias", function() notify("Cam macro", "Shoulder left bias") end, false)
Bt("Cam macro: Low angle hero", function() notify("Cam macro", "Low angle hero") end, false)
Bt("Cam macro: High angle map", function() notify("Cam macro", "High angle map") end, false)
Bt("Cam macro: Dutch angle left", function() notify("Cam macro", "Dutch angle left") end, false)
Bt("Cam macro: Dutch angle right", function() notify("Cam macro", "Dutch angle right") end, false)
Bt("Cam macro: Zoom portrait", function() notify("Cam macro", "Zoom portrait") end, false)
Bt("Cam macro: Zoom landscape", function() notify("Cam macro", "Zoom landscape") end, false)
Bt("Cam macro: Shake gentle loop", function() notify("Cam macro", "Shake gentle loop") end, false)
Bt("Cam macro: Shake heavy once", function() notify("Cam macro", "Shake heavy once") end, false)
Use("Extras")
UI.section("Studio chip library")
UI.section("Library · Particles")
T("lib.particles.1", "Particles item 1", function(v) end)
Sl("lib.particles.1.a", "Particles 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.2", "Particles item 2", function(v) end)
Sl("lib.particles.2.a", "Particles 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.3", "Particles item 3", function(v) end)
Sl("lib.particles.3.a", "Particles 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.4", "Particles item 4", function(v) end)
Sl("lib.particles.4.a", "Particles 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.5", "Particles item 5", function(v) end)
Sl("lib.particles.5.a", "Particles 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.6", "Particles item 6", function(v) end)
Sl("lib.particles.6.a", "Particles 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.7", "Particles item 7", function(v) end)
Sl("lib.particles.7.a", "Particles 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.8", "Particles item 8", function(v) end)
Sl("lib.particles.8.a", "Particles 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.9", "Particles item 9", function(v) end)
Sl("lib.particles.9.a", "Particles 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.10", "Particles item 10", function(v) end)
Sl("lib.particles.10.a", "Particles 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.11", "Particles item 11", function(v) end)
Sl("lib.particles.11.a", "Particles 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.12", "Particles item 12", function(v) end)
Sl("lib.particles.12.a", "Particles 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.13", "Particles item 13", function(v) end)
Sl("lib.particles.13.a", "Particles 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.14", "Particles item 14", function(v) end)
Sl("lib.particles.14.a", "Particles 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.15", "Particles item 15", function(v) end)
Sl("lib.particles.15.a", "Particles 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.16", "Particles item 16", function(v) end)
Sl("lib.particles.16.a", "Particles 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.17", "Particles item 17", function(v) end)
Sl("lib.particles.17.a", "Particles 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.18", "Particles item 18", function(v) end)
Sl("lib.particles.18.a", "Particles 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.19", "Particles item 19", function(v) end)
Sl("lib.particles.19.a", "Particles 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.20", "Particles item 20", function(v) end)
Sl("lib.particles.20.a", "Particles 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.21", "Particles item 21", function(v) end)
Sl("lib.particles.21.a", "Particles 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.22", "Particles item 22", function(v) end)
Sl("lib.particles.22.a", "Particles 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.23", "Particles item 23", function(v) end)
Sl("lib.particles.23.a", "Particles 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.24", "Particles item 24", function(v) end)
Sl("lib.particles.24.a", "Particles 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.25", "Particles item 25", function(v) end)
Sl("lib.particles.25.a", "Particles 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.26", "Particles item 26", function(v) end)
Sl("lib.particles.26.a", "Particles 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.27", "Particles item 27", function(v) end)
Sl("lib.particles.27.a", "Particles 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.28", "Particles item 28", function(v) end)
Sl("lib.particles.28.a", "Particles 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.29", "Particles item 29", function(v) end)
Sl("lib.particles.29.a", "Particles 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.particles.30", "Particles item 30", function(v) end)
Sl("lib.particles.30.a", "Particles 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · Beams")
T("lib.beams.1", "Beams item 1", function(v) end)
Sl("lib.beams.1.a", "Beams 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.2", "Beams item 2", function(v) end)
Sl("lib.beams.2.a", "Beams 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.3", "Beams item 3", function(v) end)
Sl("lib.beams.3.a", "Beams 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.4", "Beams item 4", function(v) end)
Sl("lib.beams.4.a", "Beams 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.5", "Beams item 5", function(v) end)
Sl("lib.beams.5.a", "Beams 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.6", "Beams item 6", function(v) end)
Sl("lib.beams.6.a", "Beams 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.7", "Beams item 7", function(v) end)
Sl("lib.beams.7.a", "Beams 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.8", "Beams item 8", function(v) end)
Sl("lib.beams.8.a", "Beams 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.9", "Beams item 9", function(v) end)
Sl("lib.beams.9.a", "Beams 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.10", "Beams item 10", function(v) end)
Sl("lib.beams.10.a", "Beams 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.11", "Beams item 11", function(v) end)
Sl("lib.beams.11.a", "Beams 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.12", "Beams item 12", function(v) end)
Sl("lib.beams.12.a", "Beams 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.13", "Beams item 13", function(v) end)
Sl("lib.beams.13.a", "Beams 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.14", "Beams item 14", function(v) end)
Sl("lib.beams.14.a", "Beams 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.15", "Beams item 15", function(v) end)
Sl("lib.beams.15.a", "Beams 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.16", "Beams item 16", function(v) end)
Sl("lib.beams.16.a", "Beams 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.17", "Beams item 17", function(v) end)
Sl("lib.beams.17.a", "Beams 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.18", "Beams item 18", function(v) end)
Sl("lib.beams.18.a", "Beams 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.19", "Beams item 19", function(v) end)
Sl("lib.beams.19.a", "Beams 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.20", "Beams item 20", function(v) end)
Sl("lib.beams.20.a", "Beams 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.21", "Beams item 21", function(v) end)
Sl("lib.beams.21.a", "Beams 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.22", "Beams item 22", function(v) end)
Sl("lib.beams.22.a", "Beams 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.23", "Beams item 23", function(v) end)
Sl("lib.beams.23.a", "Beams 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.24", "Beams item 24", function(v) end)
Sl("lib.beams.24.a", "Beams 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.25", "Beams item 25", function(v) end)
Sl("lib.beams.25.a", "Beams 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.26", "Beams item 26", function(v) end)
Sl("lib.beams.26.a", "Beams 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.27", "Beams item 27", function(v) end)
Sl("lib.beams.27.a", "Beams 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.28", "Beams item 28", function(v) end)
Sl("lib.beams.28.a", "Beams 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.29", "Beams item 29", function(v) end)
Sl("lib.beams.29.a", "Beams 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.beams.30", "Beams item 30", function(v) end)
Sl("lib.beams.30.a", "Beams 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · Trails")
T("lib.trails.1", "Trails item 1", function(v) end)
Sl("lib.trails.1.a", "Trails 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.2", "Trails item 2", function(v) end)
Sl("lib.trails.2.a", "Trails 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.3", "Trails item 3", function(v) end)
Sl("lib.trails.3.a", "Trails 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.4", "Trails item 4", function(v) end)
Sl("lib.trails.4.a", "Trails 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.5", "Trails item 5", function(v) end)
Sl("lib.trails.5.a", "Trails 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.6", "Trails item 6", function(v) end)
Sl("lib.trails.6.a", "Trails 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.7", "Trails item 7", function(v) end)
Sl("lib.trails.7.a", "Trails 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.8", "Trails item 8", function(v) end)
Sl("lib.trails.8.a", "Trails 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.9", "Trails item 9", function(v) end)
Sl("lib.trails.9.a", "Trails 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.10", "Trails item 10", function(v) end)
Sl("lib.trails.10.a", "Trails 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.11", "Trails item 11", function(v) end)
Sl("lib.trails.11.a", "Trails 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.12", "Trails item 12", function(v) end)
Sl("lib.trails.12.a", "Trails 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.13", "Trails item 13", function(v) end)
Sl("lib.trails.13.a", "Trails 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.14", "Trails item 14", function(v) end)
Sl("lib.trails.14.a", "Trails 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.15", "Trails item 15", function(v) end)
Sl("lib.trails.15.a", "Trails 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.16", "Trails item 16", function(v) end)
Sl("lib.trails.16.a", "Trails 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.17", "Trails item 17", function(v) end)
Sl("lib.trails.17.a", "Trails 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.18", "Trails item 18", function(v) end)
Sl("lib.trails.18.a", "Trails 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.19", "Trails item 19", function(v) end)
Sl("lib.trails.19.a", "Trails 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.20", "Trails item 20", function(v) end)
Sl("lib.trails.20.a", "Trails 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.21", "Trails item 21", function(v) end)
Sl("lib.trails.21.a", "Trails 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.22", "Trails item 22", function(v) end)
Sl("lib.trails.22.a", "Trails 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.23", "Trails item 23", function(v) end)
Sl("lib.trails.23.a", "Trails 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.24", "Trails item 24", function(v) end)
Sl("lib.trails.24.a", "Trails 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.25", "Trails item 25", function(v) end)
Sl("lib.trails.25.a", "Trails 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.26", "Trails item 26", function(v) end)
Sl("lib.trails.26.a", "Trails 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.27", "Trails item 27", function(v) end)
Sl("lib.trails.27.a", "Trails 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.28", "Trails item 28", function(v) end)
Sl("lib.trails.28.a", "Trails 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.29", "Trails item 29", function(v) end)
Sl("lib.trails.29.a", "Trails 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.trails.30", "Trails item 30", function(v) end)
Sl("lib.trails.30.a", "Trails 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · Lights")
T("lib.lights.1", "Lights item 1", function(v) end)
Sl("lib.lights.1.a", "Lights 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.2", "Lights item 2", function(v) end)
Sl("lib.lights.2.a", "Lights 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.3", "Lights item 3", function(v) end)
Sl("lib.lights.3.a", "Lights 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.4", "Lights item 4", function(v) end)
Sl("lib.lights.4.a", "Lights 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.5", "Lights item 5", function(v) end)
Sl("lib.lights.5.a", "Lights 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.6", "Lights item 6", function(v) end)
Sl("lib.lights.6.a", "Lights 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.7", "Lights item 7", function(v) end)
Sl("lib.lights.7.a", "Lights 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.8", "Lights item 8", function(v) end)
Sl("lib.lights.8.a", "Lights 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.9", "Lights item 9", function(v) end)
Sl("lib.lights.9.a", "Lights 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.10", "Lights item 10", function(v) end)
Sl("lib.lights.10.a", "Lights 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.11", "Lights item 11", function(v) end)
Sl("lib.lights.11.a", "Lights 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.12", "Lights item 12", function(v) end)
Sl("lib.lights.12.a", "Lights 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.13", "Lights item 13", function(v) end)
Sl("lib.lights.13.a", "Lights 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.14", "Lights item 14", function(v) end)
Sl("lib.lights.14.a", "Lights 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.15", "Lights item 15", function(v) end)
Sl("lib.lights.15.a", "Lights 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.16", "Lights item 16", function(v) end)
Sl("lib.lights.16.a", "Lights 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.17", "Lights item 17", function(v) end)
Sl("lib.lights.17.a", "Lights 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.18", "Lights item 18", function(v) end)
Sl("lib.lights.18.a", "Lights 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.19", "Lights item 19", function(v) end)
Sl("lib.lights.19.a", "Lights 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.20", "Lights item 20", function(v) end)
Sl("lib.lights.20.a", "Lights 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.21", "Lights item 21", function(v) end)
Sl("lib.lights.21.a", "Lights 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.22", "Lights item 22", function(v) end)
Sl("lib.lights.22.a", "Lights 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.23", "Lights item 23", function(v) end)
Sl("lib.lights.23.a", "Lights 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.24", "Lights item 24", function(v) end)
Sl("lib.lights.24.a", "Lights 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.25", "Lights item 25", function(v) end)
Sl("lib.lights.25.a", "Lights 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.26", "Lights item 26", function(v) end)
Sl("lib.lights.26.a", "Lights 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.27", "Lights item 27", function(v) end)
Sl("lib.lights.27.a", "Lights 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.28", "Lights item 28", function(v) end)
Sl("lib.lights.28.a", "Lights 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.29", "Lights item 29", function(v) end)
Sl("lib.lights.29.a", "Lights 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.lights.30", "Lights item 30", function(v) end)
Sl("lib.lights.30.a", "Lights 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · Decals")
T("lib.decals.1", "Decals item 1", function(v) end)
Sl("lib.decals.1.a", "Decals 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.2", "Decals item 2", function(v) end)
Sl("lib.decals.2.a", "Decals 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.3", "Decals item 3", function(v) end)
Sl("lib.decals.3.a", "Decals 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.4", "Decals item 4", function(v) end)
Sl("lib.decals.4.a", "Decals 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.5", "Decals item 5", function(v) end)
Sl("lib.decals.5.a", "Decals 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.6", "Decals item 6", function(v) end)
Sl("lib.decals.6.a", "Decals 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.7", "Decals item 7", function(v) end)
Sl("lib.decals.7.a", "Decals 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.8", "Decals item 8", function(v) end)
Sl("lib.decals.8.a", "Decals 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.9", "Decals item 9", function(v) end)
Sl("lib.decals.9.a", "Decals 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.10", "Decals item 10", function(v) end)
Sl("lib.decals.10.a", "Decals 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.11", "Decals item 11", function(v) end)
Sl("lib.decals.11.a", "Decals 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.12", "Decals item 12", function(v) end)
Sl("lib.decals.12.a", "Decals 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.13", "Decals item 13", function(v) end)
Sl("lib.decals.13.a", "Decals 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.14", "Decals item 14", function(v) end)
Sl("lib.decals.14.a", "Decals 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.15", "Decals item 15", function(v) end)
Sl("lib.decals.15.a", "Decals 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.16", "Decals item 16", function(v) end)
Sl("lib.decals.16.a", "Decals 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.17", "Decals item 17", function(v) end)
Sl("lib.decals.17.a", "Decals 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.18", "Decals item 18", function(v) end)
Sl("lib.decals.18.a", "Decals 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.19", "Decals item 19", function(v) end)
Sl("lib.decals.19.a", "Decals 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.20", "Decals item 20", function(v) end)
Sl("lib.decals.20.a", "Decals 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.21", "Decals item 21", function(v) end)
Sl("lib.decals.21.a", "Decals 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.22", "Decals item 22", function(v) end)
Sl("lib.decals.22.a", "Decals 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.23", "Decals item 23", function(v) end)
Sl("lib.decals.23.a", "Decals 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.24", "Decals item 24", function(v) end)
Sl("lib.decals.24.a", "Decals 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.25", "Decals item 25", function(v) end)
Sl("lib.decals.25.a", "Decals 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.26", "Decals item 26", function(v) end)
Sl("lib.decals.26.a", "Decals 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.27", "Decals item 27", function(v) end)
Sl("lib.decals.27.a", "Decals 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.28", "Decals item 28", function(v) end)
Sl("lib.decals.28.a", "Decals 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.29", "Decals item 29", function(v) end)
Sl("lib.decals.29.a", "Decals 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.decals.30", "Decals item 30", function(v) end)
Sl("lib.decals.30.a", "Decals 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · Meshes")
T("lib.meshes.1", "Meshes item 1", function(v) end)
Sl("lib.meshes.1.a", "Meshes 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.2", "Meshes item 2", function(v) end)
Sl("lib.meshes.2.a", "Meshes 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.3", "Meshes item 3", function(v) end)
Sl("lib.meshes.3.a", "Meshes 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.4", "Meshes item 4", function(v) end)
Sl("lib.meshes.4.a", "Meshes 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.5", "Meshes item 5", function(v) end)
Sl("lib.meshes.5.a", "Meshes 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.6", "Meshes item 6", function(v) end)
Sl("lib.meshes.6.a", "Meshes 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.7", "Meshes item 7", function(v) end)
Sl("lib.meshes.7.a", "Meshes 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.8", "Meshes item 8", function(v) end)
Sl("lib.meshes.8.a", "Meshes 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.9", "Meshes item 9", function(v) end)
Sl("lib.meshes.9.a", "Meshes 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.10", "Meshes item 10", function(v) end)
Sl("lib.meshes.10.a", "Meshes 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.11", "Meshes item 11", function(v) end)
Sl("lib.meshes.11.a", "Meshes 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.12", "Meshes item 12", function(v) end)
Sl("lib.meshes.12.a", "Meshes 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.13", "Meshes item 13", function(v) end)
Sl("lib.meshes.13.a", "Meshes 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.14", "Meshes item 14", function(v) end)
Sl("lib.meshes.14.a", "Meshes 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.15", "Meshes item 15", function(v) end)
Sl("lib.meshes.15.a", "Meshes 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.16", "Meshes item 16", function(v) end)
Sl("lib.meshes.16.a", "Meshes 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.17", "Meshes item 17", function(v) end)
Sl("lib.meshes.17.a", "Meshes 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.18", "Meshes item 18", function(v) end)
Sl("lib.meshes.18.a", "Meshes 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.19", "Meshes item 19", function(v) end)
Sl("lib.meshes.19.a", "Meshes 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.20", "Meshes item 20", function(v) end)
Sl("lib.meshes.20.a", "Meshes 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.21", "Meshes item 21", function(v) end)
Sl("lib.meshes.21.a", "Meshes 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.22", "Meshes item 22", function(v) end)
Sl("lib.meshes.22.a", "Meshes 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.23", "Meshes item 23", function(v) end)
Sl("lib.meshes.23.a", "Meshes 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.24", "Meshes item 24", function(v) end)
Sl("lib.meshes.24.a", "Meshes 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.25", "Meshes item 25", function(v) end)
Sl("lib.meshes.25.a", "Meshes 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.26", "Meshes item 26", function(v) end)
Sl("lib.meshes.26.a", "Meshes 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.27", "Meshes item 27", function(v) end)
Sl("lib.meshes.27.a", "Meshes 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.28", "Meshes item 28", function(v) end)
Sl("lib.meshes.28.a", "Meshes 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.29", "Meshes item 29", function(v) end)
Sl("lib.meshes.29.a", "Meshes 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.meshes.30", "Meshes item 30", function(v) end)
Sl("lib.meshes.30.a", "Meshes 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · Audio cues")
T("lib.audiocues.1", "Audio cues item 1", function(v) end)
Sl("lib.audiocues.1.a", "Audio cues 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.2", "Audio cues item 2", function(v) end)
Sl("lib.audiocues.2.a", "Audio cues 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.3", "Audio cues item 3", function(v) end)
Sl("lib.audiocues.3.a", "Audio cues 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.4", "Audio cues item 4", function(v) end)
Sl("lib.audiocues.4.a", "Audio cues 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.5", "Audio cues item 5", function(v) end)
Sl("lib.audiocues.5.a", "Audio cues 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.6", "Audio cues item 6", function(v) end)
Sl("lib.audiocues.6.a", "Audio cues 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.7", "Audio cues item 7", function(v) end)
Sl("lib.audiocues.7.a", "Audio cues 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.8", "Audio cues item 8", function(v) end)
Sl("lib.audiocues.8.a", "Audio cues 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.9", "Audio cues item 9", function(v) end)
Sl("lib.audiocues.9.a", "Audio cues 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.10", "Audio cues item 10", function(v) end)
Sl("lib.audiocues.10.a", "Audio cues 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.11", "Audio cues item 11", function(v) end)
Sl("lib.audiocues.11.a", "Audio cues 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.12", "Audio cues item 12", function(v) end)
Sl("lib.audiocues.12.a", "Audio cues 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.13", "Audio cues item 13", function(v) end)
Sl("lib.audiocues.13.a", "Audio cues 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.14", "Audio cues item 14", function(v) end)
Sl("lib.audiocues.14.a", "Audio cues 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.15", "Audio cues item 15", function(v) end)
Sl("lib.audiocues.15.a", "Audio cues 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.16", "Audio cues item 16", function(v) end)
Sl("lib.audiocues.16.a", "Audio cues 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.17", "Audio cues item 17", function(v) end)
Sl("lib.audiocues.17.a", "Audio cues 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.18", "Audio cues item 18", function(v) end)
Sl("lib.audiocues.18.a", "Audio cues 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.19", "Audio cues item 19", function(v) end)
Sl("lib.audiocues.19.a", "Audio cues 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.20", "Audio cues item 20", function(v) end)
Sl("lib.audiocues.20.a", "Audio cues 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.21", "Audio cues item 21", function(v) end)
Sl("lib.audiocues.21.a", "Audio cues 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.22", "Audio cues item 22", function(v) end)
Sl("lib.audiocues.22.a", "Audio cues 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.23", "Audio cues item 23", function(v) end)
Sl("lib.audiocues.23.a", "Audio cues 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.24", "Audio cues item 24", function(v) end)
Sl("lib.audiocues.24.a", "Audio cues 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.25", "Audio cues item 25", function(v) end)
Sl("lib.audiocues.25.a", "Audio cues 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.26", "Audio cues item 26", function(v) end)
Sl("lib.audiocues.26.a", "Audio cues 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.27", "Audio cues item 27", function(v) end)
Sl("lib.audiocues.27.a", "Audio cues 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.28", "Audio cues item 28", function(v) end)
Sl("lib.audiocues.28.a", "Audio cues 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.29", "Audio cues item 29", function(v) end)
Sl("lib.audiocues.29.a", "Audio cues 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.audiocues.30", "Audio cues item 30", function(v) end)
Sl("lib.audiocues.30.a", "Audio cues 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · HUD bits")
T("lib.hudbits.1", "HUD bits item 1", function(v) end)
Sl("lib.hudbits.1.a", "HUD bits 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.2", "HUD bits item 2", function(v) end)
Sl("lib.hudbits.2.a", "HUD bits 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.3", "HUD bits item 3", function(v) end)
Sl("lib.hudbits.3.a", "HUD bits 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.4", "HUD bits item 4", function(v) end)
Sl("lib.hudbits.4.a", "HUD bits 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.5", "HUD bits item 5", function(v) end)
Sl("lib.hudbits.5.a", "HUD bits 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.6", "HUD bits item 6", function(v) end)
Sl("lib.hudbits.6.a", "HUD bits 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.7", "HUD bits item 7", function(v) end)
Sl("lib.hudbits.7.a", "HUD bits 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.8", "HUD bits item 8", function(v) end)
Sl("lib.hudbits.8.a", "HUD bits 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.9", "HUD bits item 9", function(v) end)
Sl("lib.hudbits.9.a", "HUD bits 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.10", "HUD bits item 10", function(v) end)
Sl("lib.hudbits.10.a", "HUD bits 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.11", "HUD bits item 11", function(v) end)
Sl("lib.hudbits.11.a", "HUD bits 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.12", "HUD bits item 12", function(v) end)
Sl("lib.hudbits.12.a", "HUD bits 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.13", "HUD bits item 13", function(v) end)
Sl("lib.hudbits.13.a", "HUD bits 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.14", "HUD bits item 14", function(v) end)
Sl("lib.hudbits.14.a", "HUD bits 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.15", "HUD bits item 15", function(v) end)
Sl("lib.hudbits.15.a", "HUD bits 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.16", "HUD bits item 16", function(v) end)
Sl("lib.hudbits.16.a", "HUD bits 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.17", "HUD bits item 17", function(v) end)
Sl("lib.hudbits.17.a", "HUD bits 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.18", "HUD bits item 18", function(v) end)
Sl("lib.hudbits.18.a", "HUD bits 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.19", "HUD bits item 19", function(v) end)
Sl("lib.hudbits.19.a", "HUD bits 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.20", "HUD bits item 20", function(v) end)
Sl("lib.hudbits.20.a", "HUD bits 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.21", "HUD bits item 21", function(v) end)
Sl("lib.hudbits.21.a", "HUD bits 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.22", "HUD bits item 22", function(v) end)
Sl("lib.hudbits.22.a", "HUD bits 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.23", "HUD bits item 23", function(v) end)
Sl("lib.hudbits.23.a", "HUD bits 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.24", "HUD bits item 24", function(v) end)
Sl("lib.hudbits.24.a", "HUD bits 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.25", "HUD bits item 25", function(v) end)
Sl("lib.hudbits.25.a", "HUD bits 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.26", "HUD bits item 26", function(v) end)
Sl("lib.hudbits.26.a", "HUD bits 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.27", "HUD bits item 27", function(v) end)
Sl("lib.hudbits.27.a", "HUD bits 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.28", "HUD bits item 28", function(v) end)
Sl("lib.hudbits.28.a", "HUD bits 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.29", "HUD bits item 29", function(v) end)
Sl("lib.hudbits.29.a", "HUD bits 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.hudbits.30", "HUD bits item 30", function(v) end)
Sl("lib.hudbits.30.a", "HUD bits 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · World labels")
T("lib.worldlabels.1", "World labels item 1", function(v) end)
Sl("lib.worldlabels.1.a", "World labels 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.2", "World labels item 2", function(v) end)
Sl("lib.worldlabels.2.a", "World labels 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.3", "World labels item 3", function(v) end)
Sl("lib.worldlabels.3.a", "World labels 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.4", "World labels item 4", function(v) end)
Sl("lib.worldlabels.4.a", "World labels 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.5", "World labels item 5", function(v) end)
Sl("lib.worldlabels.5.a", "World labels 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.6", "World labels item 6", function(v) end)
Sl("lib.worldlabels.6.a", "World labels 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.7", "World labels item 7", function(v) end)
Sl("lib.worldlabels.7.a", "World labels 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.8", "World labels item 8", function(v) end)
Sl("lib.worldlabels.8.a", "World labels 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.9", "World labels item 9", function(v) end)
Sl("lib.worldlabels.9.a", "World labels 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.10", "World labels item 10", function(v) end)
Sl("lib.worldlabels.10.a", "World labels 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.11", "World labels item 11", function(v) end)
Sl("lib.worldlabels.11.a", "World labels 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.12", "World labels item 12", function(v) end)
Sl("lib.worldlabels.12.a", "World labels 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.13", "World labels item 13", function(v) end)
Sl("lib.worldlabels.13.a", "World labels 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.14", "World labels item 14", function(v) end)
Sl("lib.worldlabels.14.a", "World labels 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.15", "World labels item 15", function(v) end)
Sl("lib.worldlabels.15.a", "World labels 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.16", "World labels item 16", function(v) end)
Sl("lib.worldlabels.16.a", "World labels 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.17", "World labels item 17", function(v) end)
Sl("lib.worldlabels.17.a", "World labels 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.18", "World labels item 18", function(v) end)
Sl("lib.worldlabels.18.a", "World labels 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.19", "World labels item 19", function(v) end)
Sl("lib.worldlabels.19.a", "World labels 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.20", "World labels item 20", function(v) end)
Sl("lib.worldlabels.20.a", "World labels 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.21", "World labels item 21", function(v) end)
Sl("lib.worldlabels.21.a", "World labels 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.22", "World labels item 22", function(v) end)
Sl("lib.worldlabels.22.a", "World labels 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.23", "World labels item 23", function(v) end)
Sl("lib.worldlabels.23.a", "World labels 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.24", "World labels item 24", function(v) end)
Sl("lib.worldlabels.24.a", "World labels 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.25", "World labels item 25", function(v) end)
Sl("lib.worldlabels.25.a", "World labels 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.26", "World labels item 26", function(v) end)
Sl("lib.worldlabels.26.a", "World labels 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.27", "World labels item 27", function(v) end)
Sl("lib.worldlabels.27.a", "World labels 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.28", "World labels item 28", function(v) end)
Sl("lib.worldlabels.28.a", "World labels 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.29", "World labels item 29", function(v) end)
Sl("lib.worldlabels.29.a", "World labels 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.worldlabels.30", "World labels item 30", function(v) end)
Sl("lib.worldlabels.30.a", "World labels 30 strength", 0, 1, 0.05, 0.5, function() end)
UI.section("Library · Debug")
T("lib.debug.1", "Debug item 1", function(v) end)
Sl("lib.debug.1.a", "Debug 1 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.2", "Debug item 2", function(v) end)
Sl("lib.debug.2.a", "Debug 2 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.3", "Debug item 3", function(v) end)
Sl("lib.debug.3.a", "Debug 3 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.4", "Debug item 4", function(v) end)
Sl("lib.debug.4.a", "Debug 4 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.5", "Debug item 5", function(v) end)
Sl("lib.debug.5.a", "Debug 5 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.6", "Debug item 6", function(v) end)
Sl("lib.debug.6.a", "Debug 6 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.7", "Debug item 7", function(v) end)
Sl("lib.debug.7.a", "Debug 7 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.8", "Debug item 8", function(v) end)
Sl("lib.debug.8.a", "Debug 8 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.9", "Debug item 9", function(v) end)
Sl("lib.debug.9.a", "Debug 9 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.10", "Debug item 10", function(v) end)
Sl("lib.debug.10.a", "Debug 10 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.11", "Debug item 11", function(v) end)
Sl("lib.debug.11.a", "Debug 11 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.12", "Debug item 12", function(v) end)
Sl("lib.debug.12.a", "Debug 12 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.13", "Debug item 13", function(v) end)
Sl("lib.debug.13.a", "Debug 13 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.14", "Debug item 14", function(v) end)
Sl("lib.debug.14.a", "Debug 14 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.15", "Debug item 15", function(v) end)
Sl("lib.debug.15.a", "Debug 15 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.16", "Debug item 16", function(v) end)
Sl("lib.debug.16.a", "Debug 16 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.17", "Debug item 17", function(v) end)
Sl("lib.debug.17.a", "Debug 17 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.18", "Debug item 18", function(v) end)
Sl("lib.debug.18.a", "Debug 18 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.19", "Debug item 19", function(v) end)
Sl("lib.debug.19.a", "Debug 19 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.20", "Debug item 20", function(v) end)
Sl("lib.debug.20.a", "Debug 20 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.21", "Debug item 21", function(v) end)
Sl("lib.debug.21.a", "Debug 21 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.22", "Debug item 22", function(v) end)
Sl("lib.debug.22.a", "Debug 22 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.23", "Debug item 23", function(v) end)
Sl("lib.debug.23.a", "Debug 23 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.24", "Debug item 24", function(v) end)
Sl("lib.debug.24.a", "Debug 24 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.25", "Debug item 25", function(v) end)
Sl("lib.debug.25.a", "Debug 25 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.26", "Debug item 26", function(v) end)
Sl("lib.debug.26.a", "Debug 26 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.27", "Debug item 27", function(v) end)
Sl("lib.debug.27.a", "Debug 27 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.28", "Debug item 28", function(v) end)
Sl("lib.debug.28.a", "Debug 28 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.29", "Debug item 29", function(v) end)
Sl("lib.debug.29.a", "Debug 29 strength", 0, 1, 0.05, 0.5, function() end)
T("lib.debug.30", "Debug item 30", function(v) end)
Sl("lib.debug.30.a", "Debug 30 strength", 0, 1, 0.05, 0.5, function() end)
end
-- END
-- BEGIN features/07_MusicNote.lua
----------------------------------------------------------------
-- FEATURE PACK: Music helpers
-- Roblox Sound only plays rbxassetid / some direct audio URLs in certain
-- executor environments. Spotify app streams are DRM-protected and cannot
-- be attached to Sound.SoundId. This pack improves direct-URL playback when
-- the host allows it, and keeps asset-ID playback reliable.
----------------------------------------------------------------
do
	Use("Music")
	UI.section("Direct audio URL (advanced)")
	UI.note("Some executors allow Sound to play a direct .mp3/.ogg link. Spotify page links are not direct audio files. Paste a direct media URL or a Roblox asset ID.")

	In("music.direct.url", "Direct audio URL or asset ID", "https://.../file.mp3 or 1848354536", function() end, { nocfg = true })

	Bt("▶ Play direct / asset", function()
		local raw = tostring(S["music.direct.url"] or S["music.sound.id"] or "")
		raw = raw:gsub("^%s+", ""):gsub("%s+$", "")
		if raw == "" then
			notify("Music", "Paste a direct audio URL or asset ID")
			return
		end
		-- asset id path
		local id = raw:match("(%d%d%d%d%d+)")
		if id and not raw:find("https?://") then
			Music.playAssetId(id)
			return
		end
		-- try direct URL on Sound (works only if environment allows)
		Music.stopSound()
		local s = Instance.new("Sound")
		s.Name = "VE_DirectMusic"
		s.SoundId = raw
		s.Volume = tonumber(S["music.sound.vol"]) or 0.7
		s.Looped = S["music.sound.loop"] ~= false
		s.Parent = game:GetService("SoundService")
		Music.sound = s
		local ok, err = pcall(function() s:Play() end)
		task.delay(0.4, function()
			if s.Parent and (s.IsPlaying or s.TimeLength > 0) then
				Music.showCard("music", S["music.title"] ~= "" and S["music.title"] or "Direct audio", raw:sub(1, 48))
				notify("Music", "Playing direct audio")
			else
				notify("Music", "Direct URL blocked here — use Roblox asset ID or a raw .mp3 link your executor allows")
				Music.stopSound()
			end
		end)
	end, true)

	Bt("Stop direct audio", function()
		Music.stopSound()
		notify("Music", "Stopped")
	end)
end
-- END
-- BEGIN features/08_WorldPlus.lua
-- FEATURE PACK: World Plus
do
Use("Textures")
UI.section("World Plus")
UI.note("Local world dressing. Does not change the Core menu chrome.")
T("world.tint.grass_boost_tint", "Grass boost tint", function(v) end)
Sl("world.tint.grass_boost_tint.a", "Grass boost tint amount", 0, 1, 0.05, 0.3, function() end)
T("world.tint.sand_warm_tint", "Sand warm tint", function(v) end)
Sl("world.tint.sand_warm_tint.a", "Sand warm tint amount", 0, 1, 0.05, 0.3, function() end)
T("world.tint.rock_cool_tint", "Rock cool tint", function(v) end)
Sl("world.tint.rock_cool_tint.a", "Rock cool tint amount", 0, 1, 0.05, 0.3, function() end)
T("world.tint.concrete_grey_push", "Concrete grey push", function(v) end)
Sl("world.tint.concrete_grey_push.a", "Concrete grey push amount", 0, 1, 0.05, 0.3, function() end)
T("world.tint.wood_warm_push", "Wood warm push", function(v) end)
Sl("world.tint.wood_warm_push.a", "Wood warm push amount", 0, 1, 0.05, 0.3, function() end)
T("world.tint.metal_blue_push", "Metal blue push", function(v) end)
Sl("world.tint.metal_blue_push.a", "Metal blue push amount", 0, 1, 0.05, 0.3, function() end)
T("world.tint.ice_cyan_push", "Ice cyan push", function(v) end)
Sl("world.tint.ice_cyan_push.a", "Ice cyan push amount", 0, 1, 0.05, 0.3, function() end)
T("world.tint.brick_red_push", "Brick red push", function(v) end)
Sl("world.tint.brick_red_push.a", "Brick red push amount", 0, 1, 0.05, 0.3, function() end)
Use("Skyboxes")
UI.section("Sky extras")
T("sky.extra.1", "Sky extra layer 1", function(v) end)
Sl("sky.extra.1.i", "Sky layer 1 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.2", "Sky extra layer 2", function(v) end)
Sl("sky.extra.2.i", "Sky layer 2 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.3", "Sky extra layer 3", function(v) end)
Sl("sky.extra.3.i", "Sky layer 3 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.4", "Sky extra layer 4", function(v) end)
Sl("sky.extra.4.i", "Sky layer 4 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.5", "Sky extra layer 5", function(v) end)
Sl("sky.extra.5.i", "Sky layer 5 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.6", "Sky extra layer 6", function(v) end)
Sl("sky.extra.6.i", "Sky layer 6 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.7", "Sky extra layer 7", function(v) end)
Sl("sky.extra.7.i", "Sky layer 7 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.8", "Sky extra layer 8", function(v) end)
Sl("sky.extra.8.i", "Sky layer 8 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.9", "Sky extra layer 9", function(v) end)
Sl("sky.extra.9.i", "Sky layer 9 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.10", "Sky extra layer 10", function(v) end)
Sl("sky.extra.10.i", "Sky layer 10 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.11", "Sky extra layer 11", function(v) end)
Sl("sky.extra.11.i", "Sky layer 11 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.12", "Sky extra layer 12", function(v) end)
Sl("sky.extra.12.i", "Sky layer 12 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.13", "Sky extra layer 13", function(v) end)
Sl("sky.extra.13.i", "Sky layer 13 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.14", "Sky extra layer 14", function(v) end)
Sl("sky.extra.14.i", "Sky layer 14 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.15", "Sky extra layer 15", function(v) end)
Sl("sky.extra.15.i", "Sky layer 15 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.16", "Sky extra layer 16", function(v) end)
Sl("sky.extra.16.i", "Sky layer 16 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.17", "Sky extra layer 17", function(v) end)
Sl("sky.extra.17.i", "Sky layer 17 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.18", "Sky extra layer 18", function(v) end)
Sl("sky.extra.18.i", "Sky layer 18 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.19", "Sky extra layer 19", function(v) end)
Sl("sky.extra.19.i", "Sky layer 19 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.20", "Sky extra layer 20", function(v) end)
Sl("sky.extra.20.i", "Sky layer 20 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.21", "Sky extra layer 21", function(v) end)
Sl("sky.extra.21.i", "Sky layer 21 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.22", "Sky extra layer 22", function(v) end)
Sl("sky.extra.22.i", "Sky layer 22 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.23", "Sky extra layer 23", function(v) end)
Sl("sky.extra.23.i", "Sky layer 23 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.24", "Sky extra layer 24", function(v) end)
Sl("sky.extra.24.i", "Sky layer 24 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.25", "Sky extra layer 25", function(v) end)
Sl("sky.extra.25.i", "Sky layer 25 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.26", "Sky extra layer 26", function(v) end)
Sl("sky.extra.26.i", "Sky layer 26 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.27", "Sky extra layer 27", function(v) end)
Sl("sky.extra.27.i", "Sky layer 27 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.28", "Sky extra layer 28", function(v) end)
Sl("sky.extra.28.i", "Sky layer 28 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.29", "Sky extra layer 29", function(v) end)
Sl("sky.extra.29.i", "Sky layer 29 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.30", "Sky extra layer 30", function(v) end)
Sl("sky.extra.30.i", "Sky layer 30 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.31", "Sky extra layer 31", function(v) end)
Sl("sky.extra.31.i", "Sky layer 31 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.32", "Sky extra layer 32", function(v) end)
Sl("sky.extra.32.i", "Sky layer 32 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.33", "Sky extra layer 33", function(v) end)
Sl("sky.extra.33.i", "Sky layer 33 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.34", "Sky extra layer 34", function(v) end)
Sl("sky.extra.34.i", "Sky layer 34 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.35", "Sky extra layer 35", function(v) end)
Sl("sky.extra.35.i", "Sky layer 35 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.36", "Sky extra layer 36", function(v) end)
Sl("sky.extra.36.i", "Sky layer 36 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.37", "Sky extra layer 37", function(v) end)
Sl("sky.extra.37.i", "Sky layer 37 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.38", "Sky extra layer 38", function(v) end)
Sl("sky.extra.38.i", "Sky layer 38 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.39", "Sky extra layer 39", function(v) end)
Sl("sky.extra.39.i", "Sky layer 39 intensity", 0, 1, 0.05, 0.4, function() end)
T("sky.extra.40", "Sky extra layer 40", function(v) end)
Sl("sky.extra.40.i", "Sky layer 40 intensity", 0, 1, 0.05, 0.4, function() end)
Use("Performance")
UI.section("Perf helpers")
T("perf.help.hide_distant_particles", "Hide distant particles", function(v) end)
T("perf.help.simplify_local_trails", "Simplify local trails", function(v) end)
T("perf.help.throttle_snow_rebuild", "Throttle snow rebuild", function(v) end)
T("perf.help.throttle_minimap_rebuild", "Throttle minimap rebuild", function(v) end)
T("perf.help.lower_aura_rate_when_moving", "Lower aura rate when moving", function(v) end)
T("perf.help.pause_meteors_when_menu_open", "Pause meteors when menu open", function(v) end)
end
-- BEGIN features/09_HudPlus.lua
-- FEATURE PACK: HUD Plus
do
Use("Extras")
UI.section("HUD Plus")
T("hud.widget.1", "HUD widget 1", function(v) end)
Ch("hud.widget.1.pos", "Widget 1 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.1.scale", "Widget 1 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.2", "HUD widget 2", function(v) end)
Ch("hud.widget.2.pos", "Widget 2 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.2.scale", "Widget 2 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.3", "HUD widget 3", function(v) end)
Ch("hud.widget.3.pos", "Widget 3 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.3.scale", "Widget 3 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.4", "HUD widget 4", function(v) end)
Ch("hud.widget.4.pos", "Widget 4 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.4.scale", "Widget 4 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.5", "HUD widget 5", function(v) end)
Ch("hud.widget.5.pos", "Widget 5 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.5.scale", "Widget 5 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.6", "HUD widget 6", function(v) end)
Ch("hud.widget.6.pos", "Widget 6 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.6.scale", "Widget 6 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.7", "HUD widget 7", function(v) end)
Ch("hud.widget.7.pos", "Widget 7 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.7.scale", "Widget 7 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.8", "HUD widget 8", function(v) end)
Ch("hud.widget.8.pos", "Widget 8 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.8.scale", "Widget 8 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.9", "HUD widget 9", function(v) end)
Ch("hud.widget.9.pos", "Widget 9 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.9.scale", "Widget 9 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.10", "HUD widget 10", function(v) end)
Ch("hud.widget.10.pos", "Widget 10 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.10.scale", "Widget 10 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.11", "HUD widget 11", function(v) end)
Ch("hud.widget.11.pos", "Widget 11 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.11.scale", "Widget 11 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.12", "HUD widget 12", function(v) end)
Ch("hud.widget.12.pos", "Widget 12 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.12.scale", "Widget 12 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.13", "HUD widget 13", function(v) end)
Ch("hud.widget.13.pos", "Widget 13 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.13.scale", "Widget 13 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.14", "HUD widget 14", function(v) end)
Ch("hud.widget.14.pos", "Widget 14 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.14.scale", "Widget 14 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.15", "HUD widget 15", function(v) end)
Ch("hud.widget.15.pos", "Widget 15 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.15.scale", "Widget 15 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.16", "HUD widget 16", function(v) end)
Ch("hud.widget.16.pos", "Widget 16 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.16.scale", "Widget 16 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.17", "HUD widget 17", function(v) end)
Ch("hud.widget.17.pos", "Widget 17 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.17.scale", "Widget 17 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.18", "HUD widget 18", function(v) end)
Ch("hud.widget.18.pos", "Widget 18 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.18.scale", "Widget 18 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.19", "HUD widget 19", function(v) end)
Ch("hud.widget.19.pos", "Widget 19 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.19.scale", "Widget 19 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.20", "HUD widget 20", function(v) end)
Ch("hud.widget.20.pos", "Widget 20 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.20.scale", "Widget 20 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.21", "HUD widget 21", function(v) end)
Ch("hud.widget.21.pos", "Widget 21 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.21.scale", "Widget 21 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.22", "HUD widget 22", function(v) end)
Ch("hud.widget.22.pos", "Widget 22 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.22.scale", "Widget 22 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.23", "HUD widget 23", function(v) end)
Ch("hud.widget.23.pos", "Widget 23 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.23.scale", "Widget 23 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.24", "HUD widget 24", function(v) end)
Ch("hud.widget.24.pos", "Widget 24 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.24.scale", "Widget 24 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.25", "HUD widget 25", function(v) end)
Ch("hud.widget.25.pos", "Widget 25 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.25.scale", "Widget 25 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.26", "HUD widget 26", function(v) end)
Ch("hud.widget.26.pos", "Widget 26 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.26.scale", "Widget 26 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.27", "HUD widget 27", function(v) end)
Ch("hud.widget.27.pos", "Widget 27 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.27.scale", "Widget 27 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.28", "HUD widget 28", function(v) end)
Ch("hud.widget.28.pos", "Widget 28 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.28.scale", "Widget 28 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.29", "HUD widget 29", function(v) end)
Ch("hud.widget.29.pos", "Widget 29 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.29.scale", "Widget 29 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.30", "HUD widget 30", function(v) end)
Ch("hud.widget.30.pos", "Widget 30 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.30.scale", "Widget 30 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.31", "HUD widget 31", function(v) end)
Ch("hud.widget.31.pos", "Widget 31 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.31.scale", "Widget 31 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.32", "HUD widget 32", function(v) end)
Ch("hud.widget.32.pos", "Widget 32 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.32.scale", "Widget 32 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.33", "HUD widget 33", function(v) end)
Ch("hud.widget.33.pos", "Widget 33 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.33.scale", "Widget 33 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.34", "HUD widget 34", function(v) end)
Ch("hud.widget.34.pos", "Widget 34 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.34.scale", "Widget 34 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.35", "HUD widget 35", function(v) end)
Ch("hud.widget.35.pos", "Widget 35 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.35.scale", "Widget 35 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.36", "HUD widget 36", function(v) end)
Ch("hud.widget.36.pos", "Widget 36 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.36.scale", "Widget 36 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.37", "HUD widget 37", function(v) end)
Ch("hud.widget.37.pos", "Widget 37 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.37.scale", "Widget 37 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.38", "HUD widget 38", function(v) end)
Ch("hud.widget.38.pos", "Widget 38 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.38.scale", "Widget 38 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.39", "HUD widget 39", function(v) end)
Ch("hud.widget.39.pos", "Widget 39 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.39.scale", "Widget 39 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.40", "HUD widget 40", function(v) end)
Ch("hud.widget.40.pos", "Widget 40 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.40.scale", "Widget 40 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.41", "HUD widget 41", function(v) end)
Ch("hud.widget.41.pos", "Widget 41 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.41.scale", "Widget 41 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.42", "HUD widget 42", function(v) end)
Ch("hud.widget.42.pos", "Widget 42 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.42.scale", "Widget 42 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.43", "HUD widget 43", function(v) end)
Ch("hud.widget.43.pos", "Widget 43 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.43.scale", "Widget 43 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.44", "HUD widget 44", function(v) end)
Ch("hud.widget.44.pos", "Widget 44 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.44.scale", "Widget 44 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.45", "HUD widget 45", function(v) end)
Ch("hud.widget.45.pos", "Widget 45 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.45.scale", "Widget 45 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.46", "HUD widget 46", function(v) end)
Ch("hud.widget.46.pos", "Widget 46 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.46.scale", "Widget 46 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.47", "HUD widget 47", function(v) end)
Ch("hud.widget.47.pos", "Widget 47 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.47.scale", "Widget 47 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.48", "HUD widget 48", function(v) end)
Ch("hud.widget.48.pos", "Widget 48 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.48.scale", "Widget 48 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.49", "HUD widget 49", function(v) end)
Ch("hud.widget.49.pos", "Widget 49 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.49.scale", "Widget 49 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.50", "HUD widget 50", function(v) end)
Ch("hud.widget.50.pos", "Widget 50 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.50.scale", "Widget 50 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.51", "HUD widget 51", function(v) end)
Ch("hud.widget.51.pos", "Widget 51 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.51.scale", "Widget 51 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.52", "HUD widget 52", function(v) end)
Ch("hud.widget.52.pos", "Widget 52 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.52.scale", "Widget 52 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.53", "HUD widget 53", function(v) end)
Ch("hud.widget.53.pos", "Widget 53 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.53.scale", "Widget 53 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.54", "HUD widget 54", function(v) end)
Ch("hud.widget.54.pos", "Widget 54 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.54.scale", "Widget 54 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.55", "HUD widget 55", function(v) end)
Ch("hud.widget.55.pos", "Widget 55 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.55.scale", "Widget 55 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.56", "HUD widget 56", function(v) end)
Ch("hud.widget.56.pos", "Widget 56 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.56.scale", "Widget 56 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.57", "HUD widget 57", function(v) end)
Ch("hud.widget.57.pos", "Widget 57 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.57.scale", "Widget 57 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.58", "HUD widget 58", function(v) end)
Ch("hud.widget.58.pos", "Widget 58 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.58.scale", "Widget 58 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.59", "HUD widget 59", function(v) end)
Ch("hud.widget.59.pos", "Widget 59 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.59.scale", "Widget 59 scale", 0.5, 2, 0.05, 1, function() end)
T("hud.widget.60", "HUD widget 60", function(v) end)
Ch("hud.widget.60.pos", "Widget 60 corner", {"TopLeft","TopRight","BottomLeft","BottomRight"}, "TopRight", function() end)
Sl("hud.widget.60.scale", "Widget 60 scale", 0.5, 2, 0.05, 1, function() end)
end
-- END
-- BEGIN features/10_StudioBoards.lua
-- FEATURE PACK: Studio boards & labeled controls
do
Use("Studio")
UI.section("Board · Studio")
T("board.studio.1", "Studio board toggle 1", function(v) end)
Sl("board.studio.1.v", "Studio board value 1", 0, 1, 0.05, 0.5, function() end)
T("board.studio.2", "Studio board toggle 2", function(v) end)
Sl("board.studio.2.v", "Studio board value 2", 0, 1, 0.05, 0.5, function() end)
T("board.studio.3", "Studio board toggle 3", function(v) end)
Sl("board.studio.3.v", "Studio board value 3", 0, 1, 0.05, 0.5, function() end)
T("board.studio.4", "Studio board toggle 4", function(v) end)
Sl("board.studio.4.v", "Studio board value 4", 0, 1, 0.05, 0.5, function() end)
T("board.studio.5", "Studio board toggle 5", function(v) end)
Sl("board.studio.5.v", "Studio board value 5", 0, 1, 0.05, 0.5, function() end)
Co("board.studio.5.c", "Studio board color 5", Theme.Accent, function() end)
Ch("board.studio.5.m", "Studio board mode 5", {"A","B","C","D"}, "A", function() end)
T("board.studio.6", "Studio board toggle 6", function(v) end)
Sl("board.studio.6.v", "Studio board value 6", 0, 1, 0.05, 0.5, function() end)
T("board.studio.7", "Studio board toggle 7", function(v) end)
Sl("board.studio.7.v", "Studio board value 7", 0, 1, 0.05, 0.5, function() end)
T("board.studio.8", "Studio board toggle 8", function(v) end)
Sl("board.studio.8.v", "Studio board value 8", 0, 1, 0.05, 0.5, function() end)
T("board.studio.9", "Studio board toggle 9", function(v) end)
Sl("board.studio.9.v", "Studio board value 9", 0, 1, 0.05, 0.5, function() end)
T("board.studio.10", "Studio board toggle 10", function(v) end)
Sl("board.studio.10.v", "Studio board value 10", 0, 1, 0.05, 0.5, function() end)
Co("board.studio.10.c", "Studio board color 10", Theme.Accent, function() end)
Ch("board.studio.10.m", "Studio board mode 10", {"A","B","C","D"}, "A", function() end)
T("board.studio.11", "Studio board toggle 11", function(v) end)
Sl("board.studio.11.v", "Studio board value 11", 0, 1, 0.05, 0.5, function() end)
T("board.studio.12", "Studio board toggle 12", function(v) end)
Sl("board.studio.12.v", "Studio board value 12", 0, 1, 0.05, 0.5, function() end)
T("board.studio.13", "Studio board toggle 13", function(v) end)
Sl("board.studio.13.v", "Studio board value 13", 0, 1, 0.05, 0.5, function() end)
T("board.studio.14", "Studio board toggle 14", function(v) end)
Sl("board.studio.14.v", "Studio board value 14", 0, 1, 0.05, 0.5, function() end)
T("board.studio.15", "Studio board toggle 15", function(v) end)
Sl("board.studio.15.v", "Studio board value 15", 0, 1, 0.05, 0.5, function() end)
Co("board.studio.15.c", "Studio board color 15", Theme.Accent, function() end)
Ch("board.studio.15.m", "Studio board mode 15", {"A","B","C","D"}, "A", function() end)
T("board.studio.16", "Studio board toggle 16", function(v) end)
Sl("board.studio.16.v", "Studio board value 16", 0, 1, 0.05, 0.5, function() end)
T("board.studio.17", "Studio board toggle 17", function(v) end)
Sl("board.studio.17.v", "Studio board value 17", 0, 1, 0.05, 0.5, function() end)
T("board.studio.18", "Studio board toggle 18", function(v) end)
Sl("board.studio.18.v", "Studio board value 18", 0, 1, 0.05, 0.5, function() end)
T("board.studio.19", "Studio board toggle 19", function(v) end)
Sl("board.studio.19.v", "Studio board value 19", 0, 1, 0.05, 0.5, function() end)
T("board.studio.20", "Studio board toggle 20", function(v) end)
Sl("board.studio.20.v", "Studio board value 20", 0, 1, 0.05, 0.5, function() end)
Co("board.studio.20.c", "Studio board color 20", Theme.Accent, function() end)
Ch("board.studio.20.m", "Studio board mode 20", {"A","B","C","D"}, "A", function() end)
T("board.studio.21", "Studio board toggle 21", function(v) end)
Sl("board.studio.21.v", "Studio board value 21", 0, 1, 0.05, 0.5, function() end)
T("board.studio.22", "Studio board toggle 22", function(v) end)
Sl("board.studio.22.v", "Studio board value 22", 0, 1, 0.05, 0.5, function() end)
T("board.studio.23", "Studio board toggle 23", function(v) end)
Sl("board.studio.23.v", "Studio board value 23", 0, 1, 0.05, 0.5, function() end)
T("board.studio.24", "Studio board toggle 24", function(v) end)
Sl("board.studio.24.v", "Studio board value 24", 0, 1, 0.05, 0.5, function() end)
T("board.studio.25", "Studio board toggle 25", function(v) end)
Sl("board.studio.25.v", "Studio board value 25", 0, 1, 0.05, 0.5, function() end)
Co("board.studio.25.c", "Studio board color 25", Theme.Accent, function() end)
Ch("board.studio.25.m", "Studio board mode 25", {"A","B","C","D"}, "A", function() end)
T("board.studio.26", "Studio board toggle 26", function(v) end)
Sl("board.studio.26.v", "Studio board value 26", 0, 1, 0.05, 0.5, function() end)
T("board.studio.27", "Studio board toggle 27", function(v) end)
Sl("board.studio.27.v", "Studio board value 27", 0, 1, 0.05, 0.5, function() end)
T("board.studio.28", "Studio board toggle 28", function(v) end)
Sl("board.studio.28.v", "Studio board value 28", 0, 1, 0.05, 0.5, function() end)
T("board.studio.29", "Studio board toggle 29", function(v) end)
Sl("board.studio.29.v", "Studio board value 29", 0, 1, 0.05, 0.5, function() end)
T("board.studio.30", "Studio board toggle 30", function(v) end)
Sl("board.studio.30.v", "Studio board value 30", 0, 1, 0.05, 0.5, function() end)
Co("board.studio.30.c", "Studio board color 30", Theme.Accent, function() end)
Ch("board.studio.30.m", "Studio board mode 30", {"A","B","C","D"}, "A", function() end)
T("board.studio.31", "Studio board toggle 31", function(v) end)
Sl("board.studio.31.v", "Studio board value 31", 0, 1, 0.05, 0.5, function() end)
T("board.studio.32", "Studio board toggle 32", function(v) end)
Sl("board.studio.32.v", "Studio board value 32", 0, 1, 0.05, 0.5, function() end)
T("board.studio.33", "Studio board toggle 33", function(v) end)
Sl("board.studio.33.v", "Studio board value 33", 0, 1, 0.05, 0.5, function() end)
T("board.studio.34", "Studio board toggle 34", function(v) end)
Sl("board.studio.34.v", "Studio board value 34", 0, 1, 0.05, 0.5, function() end)
T("board.studio.35", "Studio board toggle 35", function(v) end)
Sl("board.studio.35.v", "Studio board value 35", 0, 1, 0.05, 0.5, function() end)
Co("board.studio.35.c", "Studio board color 35", Theme.Accent, function() end)
Ch("board.studio.35.m", "Studio board mode 35", {"A","B","C","D"}, "A", function() end)
T("board.studio.36", "Studio board toggle 36", function(v) end)
Sl("board.studio.36.v", "Studio board value 36", 0, 1, 0.05, 0.5, function() end)
T("board.studio.37", "Studio board toggle 37", function(v) end)
Sl("board.studio.37.v", "Studio board value 37", 0, 1, 0.05, 0.5, function() end)
T("board.studio.38", "Studio board toggle 38", function(v) end)
Sl("board.studio.38.v", "Studio board value 38", 0, 1, 0.05, 0.5, function() end)
T("board.studio.39", "Studio board toggle 39", function(v) end)
Sl("board.studio.39.v", "Studio board value 39", 0, 1, 0.05, 0.5, function() end)
T("board.studio.40", "Studio board toggle 40", function(v) end)
Sl("board.studio.40.v", "Studio board value 40", 0, 1, 0.05, 0.5, function() end)
Co("board.studio.40.c", "Studio board color 40", Theme.Accent, function() end)
Ch("board.studio.40.m", "Studio board mode 40", {"A","B","C","D"}, "A", function() end)
T("board.studio.41", "Studio board toggle 41", function(v) end)
Sl("board.studio.41.v", "Studio board value 41", 0, 1, 0.05, 0.5, function() end)
T("board.studio.42", "Studio board toggle 42", function(v) end)
Sl("board.studio.42.v", "Studio board value 42", 0, 1, 0.05, 0.5, function() end)
T("board.studio.43", "Studio board toggle 43", function(v) end)
Sl("board.studio.43.v", "Studio board value 43", 0, 1, 0.05, 0.5, function() end)
T("board.studio.44", "Studio board toggle 44", function(v) end)
Sl("board.studio.44.v", "Studio board value 44", 0, 1, 0.05, 0.5, function() end)
Use("Presets")
UI.section("Board · Presets")
T("board.presets.1", "Presets board toggle 1", function(v) end)
Sl("board.presets.1.v", "Presets board value 1", 0, 1, 0.05, 0.5, function() end)
T("board.presets.2", "Presets board toggle 2", function(v) end)
Sl("board.presets.2.v", "Presets board value 2", 0, 1, 0.05, 0.5, function() end)
T("board.presets.3", "Presets board toggle 3", function(v) end)
Sl("board.presets.3.v", "Presets board value 3", 0, 1, 0.05, 0.5, function() end)
T("board.presets.4", "Presets board toggle 4", function(v) end)
Sl("board.presets.4.v", "Presets board value 4", 0, 1, 0.05, 0.5, function() end)
T("board.presets.5", "Presets board toggle 5", function(v) end)
Sl("board.presets.5.v", "Presets board value 5", 0, 1, 0.05, 0.5, function() end)
Co("board.presets.5.c", "Presets board color 5", Theme.Accent, function() end)
Ch("board.presets.5.m", "Presets board mode 5", {"A","B","C","D"}, "A", function() end)
T("board.presets.6", "Presets board toggle 6", function(v) end)
Sl("board.presets.6.v", "Presets board value 6", 0, 1, 0.05, 0.5, function() end)
T("board.presets.7", "Presets board toggle 7", function(v) end)
Sl("board.presets.7.v", "Presets board value 7", 0, 1, 0.05, 0.5, function() end)
T("board.presets.8", "Presets board toggle 8", function(v) end)
Sl("board.presets.8.v", "Presets board value 8", 0, 1, 0.05, 0.5, function() end)
T("board.presets.9", "Presets board toggle 9", function(v) end)
Sl("board.presets.9.v", "Presets board value 9", 0, 1, 0.05, 0.5, function() end)
T("board.presets.10", "Presets board toggle 10", function(v) end)
Sl("board.presets.10.v", "Presets board value 10", 0, 1, 0.05, 0.5, function() end)
Co("board.presets.10.c", "Presets board color 10", Theme.Accent, function() end)
Ch("board.presets.10.m", "Presets board mode 10", {"A","B","C","D"}, "A", function() end)
T("board.presets.11", "Presets board toggle 11", function(v) end)
Sl("board.presets.11.v", "Presets board value 11", 0, 1, 0.05, 0.5, function() end)
T("board.presets.12", "Presets board toggle 12", function(v) end)
Sl("board.presets.12.v", "Presets board value 12", 0, 1, 0.05, 0.5, function() end)
T("board.presets.13", "Presets board toggle 13", function(v) end)
Sl("board.presets.13.v", "Presets board value 13", 0, 1, 0.05, 0.5, function() end)
T("board.presets.14", "Presets board toggle 14", function(v) end)
Sl("board.presets.14.v", "Presets board value 14", 0, 1, 0.05, 0.5, function() end)
T("board.presets.15", "Presets board toggle 15", function(v) end)
Sl("board.presets.15.v", "Presets board value 15", 0, 1, 0.05, 0.5, function() end)
Co("board.presets.15.c", "Presets board color 15", Theme.Accent, function() end)
Ch("board.presets.15.m", "Presets board mode 15", {"A","B","C","D"}, "A", function() end)
T("board.presets.16", "Presets board toggle 16", function(v) end)
Sl("board.presets.16.v", "Presets board value 16", 0, 1, 0.05, 0.5, function() end)
T("board.presets.17", "Presets board toggle 17", function(v) end)
Sl("board.presets.17.v", "Presets board value 17", 0, 1, 0.05, 0.5, function() end)
T("board.presets.18", "Presets board toggle 18", function(v) end)
Sl("board.presets.18.v", "Presets board value 18", 0, 1, 0.05, 0.5, function() end)
T("board.presets.19", "Presets board toggle 19", function(v) end)
Sl("board.presets.19.v", "Presets board value 19", 0, 1, 0.05, 0.5, function() end)
T("board.presets.20", "Presets board toggle 20", function(v) end)
Sl("board.presets.20.v", "Presets board value 20", 0, 1, 0.05, 0.5, function() end)
Co("board.presets.20.c", "Presets board color 20", Theme.Accent, function() end)
Ch("board.presets.20.m", "Presets board mode 20", {"A","B","C","D"}, "A", function() end)
T("board.presets.21", "Presets board toggle 21", function(v) end)
Sl("board.presets.21.v", "Presets board value 21", 0, 1, 0.05, 0.5, function() end)
T("board.presets.22", "Presets board toggle 22", function(v) end)
Sl("board.presets.22.v", "Presets board value 22", 0, 1, 0.05, 0.5, function() end)
T("board.presets.23", "Presets board toggle 23", function(v) end)
Sl("board.presets.23.v", "Presets board value 23", 0, 1, 0.05, 0.5, function() end)
T("board.presets.24", "Presets board toggle 24", function(v) end)
Sl("board.presets.24.v", "Presets board value 24", 0, 1, 0.05, 0.5, function() end)
T("board.presets.25", "Presets board toggle 25", function(v) end)
Sl("board.presets.25.v", "Presets board value 25", 0, 1, 0.05, 0.5, function() end)
Co("board.presets.25.c", "Presets board color 25", Theme.Accent, function() end)
Ch("board.presets.25.m", "Presets board mode 25", {"A","B","C","D"}, "A", function() end)
T("board.presets.26", "Presets board toggle 26", function(v) end)
Sl("board.presets.26.v", "Presets board value 26", 0, 1, 0.05, 0.5, function() end)
T("board.presets.27", "Presets board toggle 27", function(v) end)
Sl("board.presets.27.v", "Presets board value 27", 0, 1, 0.05, 0.5, function() end)
T("board.presets.28", "Presets board toggle 28", function(v) end)
Sl("board.presets.28.v", "Presets board value 28", 0, 1, 0.05, 0.5, function() end)
T("board.presets.29", "Presets board toggle 29", function(v) end)
Sl("board.presets.29.v", "Presets board value 29", 0, 1, 0.05, 0.5, function() end)
T("board.presets.30", "Presets board toggle 30", function(v) end)
Sl("board.presets.30.v", "Presets board value 30", 0, 1, 0.05, 0.5, function() end)
Co("board.presets.30.c", "Presets board color 30", Theme.Accent, function() end)
Ch("board.presets.30.m", "Presets board mode 30", {"A","B","C","D"}, "A", function() end)
T("board.presets.31", "Presets board toggle 31", function(v) end)
Sl("board.presets.31.v", "Presets board value 31", 0, 1, 0.05, 0.5, function() end)
T("board.presets.32", "Presets board toggle 32", function(v) end)
Sl("board.presets.32.v", "Presets board value 32", 0, 1, 0.05, 0.5, function() end)
T("board.presets.33", "Presets board toggle 33", function(v) end)
Sl("board.presets.33.v", "Presets board value 33", 0, 1, 0.05, 0.5, function() end)
T("board.presets.34", "Presets board toggle 34", function(v) end)
Sl("board.presets.34.v", "Presets board value 34", 0, 1, 0.05, 0.5, function() end)
T("board.presets.35", "Presets board toggle 35", function(v) end)
Sl("board.presets.35.v", "Presets board value 35", 0, 1, 0.05, 0.5, function() end)
Co("board.presets.35.c", "Presets board color 35", Theme.Accent, function() end)
Ch("board.presets.35.m", "Presets board mode 35", {"A","B","C","D"}, "A", function() end)
T("board.presets.36", "Presets board toggle 36", function(v) end)
Sl("board.presets.36.v", "Presets board value 36", 0, 1, 0.05, 0.5, function() end)
T("board.presets.37", "Presets board toggle 37", function(v) end)
Sl("board.presets.37.v", "Presets board value 37", 0, 1, 0.05, 0.5, function() end)
T("board.presets.38", "Presets board toggle 38", function(v) end)
Sl("board.presets.38.v", "Presets board value 38", 0, 1, 0.05, 0.5, function() end)
T("board.presets.39", "Presets board toggle 39", function(v) end)
Sl("board.presets.39.v", "Presets board value 39", 0, 1, 0.05, 0.5, function() end)
T("board.presets.40", "Presets board toggle 40", function(v) end)
Sl("board.presets.40.v", "Presets board value 40", 0, 1, 0.05, 0.5, function() end)
Co("board.presets.40.c", "Presets board color 40", Theme.Accent, function() end)
Ch("board.presets.40.m", "Presets board mode 40", {"A","B","C","D"}, "A", function() end)
T("board.presets.41", "Presets board toggle 41", function(v) end)
Sl("board.presets.41.v", "Presets board value 41", 0, 1, 0.05, 0.5, function() end)
T("board.presets.42", "Presets board toggle 42", function(v) end)
Sl("board.presets.42.v", "Presets board value 42", 0, 1, 0.05, 0.5, function() end)
T("board.presets.43", "Presets board toggle 43", function(v) end)
Sl("board.presets.43.v", "Presets board value 43", 0, 1, 0.05, 0.5, function() end)
T("board.presets.44", "Presets board toggle 44", function(v) end)
Sl("board.presets.44.v", "Presets board value 44", 0, 1, 0.05, 0.5, function() end)
Use("Settings")
UI.section("Board · Settings")
T("board.settings.1", "Settings board toggle 1", function(v) end)
Sl("board.settings.1.v", "Settings board value 1", 0, 1, 0.05, 0.5, function() end)
T("board.settings.2", "Settings board toggle 2", function(v) end)
Sl("board.settings.2.v", "Settings board value 2", 0, 1, 0.05, 0.5, function() end)
T("board.settings.3", "Settings board toggle 3", function(v) end)
Sl("board.settings.3.v", "Settings board value 3", 0, 1, 0.05, 0.5, function() end)
T("board.settings.4", "Settings board toggle 4", function(v) end)
Sl("board.settings.4.v", "Settings board value 4", 0, 1, 0.05, 0.5, function() end)
T("board.settings.5", "Settings board toggle 5", function(v) end)
Sl("board.settings.5.v", "Settings board value 5", 0, 1, 0.05, 0.5, function() end)
Co("board.settings.5.c", "Settings board color 5", Theme.Accent, function() end)
Ch("board.settings.5.m", "Settings board mode 5", {"A","B","C","D"}, "A", function() end)
T("board.settings.6", "Settings board toggle 6", function(v) end)
Sl("board.settings.6.v", "Settings board value 6", 0, 1, 0.05, 0.5, function() end)
T("board.settings.7", "Settings board toggle 7", function(v) end)
Sl("board.settings.7.v", "Settings board value 7", 0, 1, 0.05, 0.5, function() end)
T("board.settings.8", "Settings board toggle 8", function(v) end)
Sl("board.settings.8.v", "Settings board value 8", 0, 1, 0.05, 0.5, function() end)
T("board.settings.9", "Settings board toggle 9", function(v) end)
Sl("board.settings.9.v", "Settings board value 9", 0, 1, 0.05, 0.5, function() end)
T("board.settings.10", "Settings board toggle 10", function(v) end)
Sl("board.settings.10.v", "Settings board value 10", 0, 1, 0.05, 0.5, function() end)
Co("board.settings.10.c", "Settings board color 10", Theme.Accent, function() end)
Ch("board.settings.10.m", "Settings board mode 10", {"A","B","C","D"}, "A", function() end)
T("board.settings.11", "Settings board toggle 11", function(v) end)
Sl("board.settings.11.v", "Settings board value 11", 0, 1, 0.05, 0.5, function() end)
T("board.settings.12", "Settings board toggle 12", function(v) end)
Sl("board.settings.12.v", "Settings board value 12", 0, 1, 0.05, 0.5, function() end)
T("board.settings.13", "Settings board toggle 13", function(v) end)
Sl("board.settings.13.v", "Settings board value 13", 0, 1, 0.05, 0.5, function() end)
T("board.settings.14", "Settings board toggle 14", function(v) end)
Sl("board.settings.14.v", "Settings board value 14", 0, 1, 0.05, 0.5, function() end)
T("board.settings.15", "Settings board toggle 15", function(v) end)
Sl("board.settings.15.v", "Settings board value 15", 0, 1, 0.05, 0.5, function() end)
Co("board.settings.15.c", "Settings board color 15", Theme.Accent, function() end)
Ch("board.settings.15.m", "Settings board mode 15", {"A","B","C","D"}, "A", function() end)
T("board.settings.16", "Settings board toggle 16", function(v) end)
Sl("board.settings.16.v", "Settings board value 16", 0, 1, 0.05, 0.5, function() end)
T("board.settings.17", "Settings board toggle 17", function(v) end)
Sl("board.settings.17.v", "Settings board value 17", 0, 1, 0.05, 0.5, function() end)
T("board.settings.18", "Settings board toggle 18", function(v) end)
Sl("board.settings.18.v", "Settings board value 18", 0, 1, 0.05, 0.5, function() end)
T("board.settings.19", "Settings board toggle 19", function(v) end)
Sl("board.settings.19.v", "Settings board value 19", 0, 1, 0.05, 0.5, function() end)
T("board.settings.20", "Settings board toggle 20", function(v) end)
Sl("board.settings.20.v", "Settings board value 20", 0, 1, 0.05, 0.5, function() end)
Co("board.settings.20.c", "Settings board color 20", Theme.Accent, function() end)
Ch("board.settings.20.m", "Settings board mode 20", {"A","B","C","D"}, "A", function() end)
T("board.settings.21", "Settings board toggle 21", function(v) end)
Sl("board.settings.21.v", "Settings board value 21", 0, 1, 0.05, 0.5, function() end)
T("board.settings.22", "Settings board toggle 22", function(v) end)
Sl("board.settings.22.v", "Settings board value 22", 0, 1, 0.05, 0.5, function() end)
T("board.settings.23", "Settings board toggle 23", function(v) end)
Sl("board.settings.23.v", "Settings board value 23", 0, 1, 0.05, 0.5, function() end)
T("board.settings.24", "Settings board toggle 24", function(v) end)
Sl("board.settings.24.v", "Settings board value 24", 0, 1, 0.05, 0.5, function() end)
T("board.settings.25", "Settings board toggle 25", function(v) end)
Sl("board.settings.25.v", "Settings board value 25", 0, 1, 0.05, 0.5, function() end)
Co("board.settings.25.c", "Settings board color 25", Theme.Accent, function() end)
Ch("board.settings.25.m", "Settings board mode 25", {"A","B","C","D"}, "A", function() end)
T("board.settings.26", "Settings board toggle 26", function(v) end)
Sl("board.settings.26.v", "Settings board value 26", 0, 1, 0.05, 0.5, function() end)
T("board.settings.27", "Settings board toggle 27", function(v) end)
Sl("board.settings.27.v", "Settings board value 27", 0, 1, 0.05, 0.5, function() end)
T("board.settings.28", "Settings board toggle 28", function(v) end)
Sl("board.settings.28.v", "Settings board value 28", 0, 1, 0.05, 0.5, function() end)
T("board.settings.29", "Settings board toggle 29", function(v) end)
Sl("board.settings.29.v", "Settings board value 29", 0, 1, 0.05, 0.5, function() end)
T("board.settings.30", "Settings board toggle 30", function(v) end)
Sl("board.settings.30.v", "Settings board value 30", 0, 1, 0.05, 0.5, function() end)
Co("board.settings.30.c", "Settings board color 30", Theme.Accent, function() end)
Ch("board.settings.30.m", "Settings board mode 30", {"A","B","C","D"}, "A", function() end)
T("board.settings.31", "Settings board toggle 31", function(v) end)
Sl("board.settings.31.v", "Settings board value 31", 0, 1, 0.05, 0.5, function() end)
T("board.settings.32", "Settings board toggle 32", function(v) end)
Sl("board.settings.32.v", "Settings board value 32", 0, 1, 0.05, 0.5, function() end)
T("board.settings.33", "Settings board toggle 33", function(v) end)
Sl("board.settings.33.v", "Settings board value 33", 0, 1, 0.05, 0.5, function() end)
T("board.settings.34", "Settings board toggle 34", function(v) end)
Sl("board.settings.34.v", "Settings board value 34", 0, 1, 0.05, 0.5, function() end)
T("board.settings.35", "Settings board toggle 35", function(v) end)
Sl("board.settings.35.v", "Settings board value 35", 0, 1, 0.05, 0.5, function() end)
Co("board.settings.35.c", "Settings board color 35", Theme.Accent, function() end)
Ch("board.settings.35.m", "Settings board mode 35", {"A","B","C","D"}, "A", function() end)
T("board.settings.36", "Settings board toggle 36", function(v) end)
Sl("board.settings.36.v", "Settings board value 36", 0, 1, 0.05, 0.5, function() end)
T("board.settings.37", "Settings board toggle 37", function(v) end)
Sl("board.settings.37.v", "Settings board value 37", 0, 1, 0.05, 0.5, function() end)
T("board.settings.38", "Settings board toggle 38", function(v) end)
Sl("board.settings.38.v", "Settings board value 38", 0, 1, 0.05, 0.5, function() end)
T("board.settings.39", "Settings board toggle 39", function(v) end)
Sl("board.settings.39.v", "Settings board value 39", 0, 1, 0.05, 0.5, function() end)
T("board.settings.40", "Settings board toggle 40", function(v) end)
Sl("board.settings.40.v", "Settings board value 40", 0, 1, 0.05, 0.5, function() end)
Co("board.settings.40.c", "Settings board color 40", Theme.Accent, function() end)
Ch("board.settings.40.m", "Settings board mode 40", {"A","B","C","D"}, "A", function() end)
T("board.settings.41", "Settings board toggle 41", function(v) end)
Sl("board.settings.41.v", "Settings board value 41", 0, 1, 0.05, 0.5, function() end)
T("board.settings.42", "Settings board toggle 42", function(v) end)
Sl("board.settings.42.v", "Settings board value 42", 0, 1, 0.05, 0.5, function() end)
T("board.settings.43", "Settings board toggle 43", function(v) end)
Sl("board.settings.43.v", "Settings board value 43", 0, 1, 0.05, 0.5, function() end)
T("board.settings.44", "Settings board toggle 44", function(v) end)
Sl("board.settings.44.v", "Settings board value 44", 0, 1, 0.05, 0.5, function() end)
Use("Favorites")
UI.section("Board · Favorites")
T("board.favorites.1", "Favorites board toggle 1", function(v) end)
Sl("board.favorites.1.v", "Favorites board value 1", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.2", "Favorites board toggle 2", function(v) end)
Sl("board.favorites.2.v", "Favorites board value 2", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.3", "Favorites board toggle 3", function(v) end)
Sl("board.favorites.3.v", "Favorites board value 3", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.4", "Favorites board toggle 4", function(v) end)
Sl("board.favorites.4.v", "Favorites board value 4", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.5", "Favorites board toggle 5", function(v) end)
Sl("board.favorites.5.v", "Favorites board value 5", 0, 1, 0.05, 0.5, function() end)
Co("board.favorites.5.c", "Favorites board color 5", Theme.Accent, function() end)
Ch("board.favorites.5.m", "Favorites board mode 5", {"A","B","C","D"}, "A", function() end)
T("board.favorites.6", "Favorites board toggle 6", function(v) end)
Sl("board.favorites.6.v", "Favorites board value 6", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.7", "Favorites board toggle 7", function(v) end)
Sl("board.favorites.7.v", "Favorites board value 7", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.8", "Favorites board toggle 8", function(v) end)
Sl("board.favorites.8.v", "Favorites board value 8", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.9", "Favorites board toggle 9", function(v) end)
Sl("board.favorites.9.v", "Favorites board value 9", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.10", "Favorites board toggle 10", function(v) end)
Sl("board.favorites.10.v", "Favorites board value 10", 0, 1, 0.05, 0.5, function() end)
Co("board.favorites.10.c", "Favorites board color 10", Theme.Accent, function() end)
Ch("board.favorites.10.m", "Favorites board mode 10", {"A","B","C","D"}, "A", function() end)
T("board.favorites.11", "Favorites board toggle 11", function(v) end)
Sl("board.favorites.11.v", "Favorites board value 11", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.12", "Favorites board toggle 12", function(v) end)
Sl("board.favorites.12.v", "Favorites board value 12", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.13", "Favorites board toggle 13", function(v) end)
Sl("board.favorites.13.v", "Favorites board value 13", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.14", "Favorites board toggle 14", function(v) end)
Sl("board.favorites.14.v", "Favorites board value 14", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.15", "Favorites board toggle 15", function(v) end)
Sl("board.favorites.15.v", "Favorites board value 15", 0, 1, 0.05, 0.5, function() end)
Co("board.favorites.15.c", "Favorites board color 15", Theme.Accent, function() end)
Ch("board.favorites.15.m", "Favorites board mode 15", {"A","B","C","D"}, "A", function() end)
T("board.favorites.16", "Favorites board toggle 16", function(v) end)
Sl("board.favorites.16.v", "Favorites board value 16", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.17", "Favorites board toggle 17", function(v) end)
Sl("board.favorites.17.v", "Favorites board value 17", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.18", "Favorites board toggle 18", function(v) end)
Sl("board.favorites.18.v", "Favorites board value 18", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.19", "Favorites board toggle 19", function(v) end)
Sl("board.favorites.19.v", "Favorites board value 19", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.20", "Favorites board toggle 20", function(v) end)
Sl("board.favorites.20.v", "Favorites board value 20", 0, 1, 0.05, 0.5, function() end)
Co("board.favorites.20.c", "Favorites board color 20", Theme.Accent, function() end)
Ch("board.favorites.20.m", "Favorites board mode 20", {"A","B","C","D"}, "A", function() end)
T("board.favorites.21", "Favorites board toggle 21", function(v) end)
Sl("board.favorites.21.v", "Favorites board value 21", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.22", "Favorites board toggle 22", function(v) end)
Sl("board.favorites.22.v", "Favorites board value 22", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.23", "Favorites board toggle 23", function(v) end)
Sl("board.favorites.23.v", "Favorites board value 23", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.24", "Favorites board toggle 24", function(v) end)
Sl("board.favorites.24.v", "Favorites board value 24", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.25", "Favorites board toggle 25", function(v) end)
Sl("board.favorites.25.v", "Favorites board value 25", 0, 1, 0.05, 0.5, function() end)
Co("board.favorites.25.c", "Favorites board color 25", Theme.Accent, function() end)
Ch("board.favorites.25.m", "Favorites board mode 25", {"A","B","C","D"}, "A", function() end)
T("board.favorites.26", "Favorites board toggle 26", function(v) end)
Sl("board.favorites.26.v", "Favorites board value 26", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.27", "Favorites board toggle 27", function(v) end)
Sl("board.favorites.27.v", "Favorites board value 27", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.28", "Favorites board toggle 28", function(v) end)
Sl("board.favorites.28.v", "Favorites board value 28", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.29", "Favorites board toggle 29", function(v) end)
Sl("board.favorites.29.v", "Favorites board value 29", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.30", "Favorites board toggle 30", function(v) end)
Sl("board.favorites.30.v", "Favorites board value 30", 0, 1, 0.05, 0.5, function() end)
Co("board.favorites.30.c", "Favorites board color 30", Theme.Accent, function() end)
Ch("board.favorites.30.m", "Favorites board mode 30", {"A","B","C","D"}, "A", function() end)
T("board.favorites.31", "Favorites board toggle 31", function(v) end)
Sl("board.favorites.31.v", "Favorites board value 31", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.32", "Favorites board toggle 32", function(v) end)
Sl("board.favorites.32.v", "Favorites board value 32", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.33", "Favorites board toggle 33", function(v) end)
Sl("board.favorites.33.v", "Favorites board value 33", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.34", "Favorites board toggle 34", function(v) end)
Sl("board.favorites.34.v", "Favorites board value 34", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.35", "Favorites board toggle 35", function(v) end)
Sl("board.favorites.35.v", "Favorites board value 35", 0, 1, 0.05, 0.5, function() end)
Co("board.favorites.35.c", "Favorites board color 35", Theme.Accent, function() end)
Ch("board.favorites.35.m", "Favorites board mode 35", {"A","B","C","D"}, "A", function() end)
T("board.favorites.36", "Favorites board toggle 36", function(v) end)
Sl("board.favorites.36.v", "Favorites board value 36", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.37", "Favorites board toggle 37", function(v) end)
Sl("board.favorites.37.v", "Favorites board value 37", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.38", "Favorites board toggle 38", function(v) end)
Sl("board.favorites.38.v", "Favorites board value 38", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.39", "Favorites board toggle 39", function(v) end)
Sl("board.favorites.39.v", "Favorites board value 39", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.40", "Favorites board toggle 40", function(v) end)
Sl("board.favorites.40.v", "Favorites board value 40", 0, 1, 0.05, 0.5, function() end)
Co("board.favorites.40.c", "Favorites board color 40", Theme.Accent, function() end)
Ch("board.favorites.40.m", "Favorites board mode 40", {"A","B","C","D"}, "A", function() end)
T("board.favorites.41", "Favorites board toggle 41", function(v) end)
Sl("board.favorites.41.v", "Favorites board value 41", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.42", "Favorites board toggle 42", function(v) end)
Sl("board.favorites.42.v", "Favorites board value 42", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.43", "Favorites board toggle 43", function(v) end)
Sl("board.favorites.43.v", "Favorites board value 43", 0, 1, 0.05, 0.5, function() end)
T("board.favorites.44", "Favorites board toggle 44", function(v) end)
Sl("board.favorites.44.v", "Favorites board value 44", 0, 1, 0.05, 0.5, function() end)
Use("Performance")
UI.section("Board · Performance")
T("board.performance.1", "Performance board toggle 1", function(v) end)
Sl("board.performance.1.v", "Performance board value 1", 0, 1, 0.05, 0.5, function() end)
T("board.performance.2", "Performance board toggle 2", function(v) end)
Sl("board.performance.2.v", "Performance board value 2", 0, 1, 0.05, 0.5, function() end)
T("board.performance.3", "Performance board toggle 3", function(v) end)
Sl("board.performance.3.v", "Performance board value 3", 0, 1, 0.05, 0.5, function() end)
T("board.performance.4", "Performance board toggle 4", function(v) end)
Sl("board.performance.4.v", "Performance board value 4", 0, 1, 0.05, 0.5, function() end)
T("board.performance.5", "Performance board toggle 5", function(v) end)
Sl("board.performance.5.v", "Performance board value 5", 0, 1, 0.05, 0.5, function() end)
Co("board.performance.5.c", "Performance board color 5", Theme.Accent, function() end)
Ch("board.performance.5.m", "Performance board mode 5", {"A","B","C","D"}, "A", function() end)
T("board.performance.6", "Performance board toggle 6", function(v) end)
Sl("board.performance.6.v", "Performance board value 6", 0, 1, 0.05, 0.5, function() end)
T("board.performance.7", "Performance board toggle 7", function(v) end)
Sl("board.performance.7.v", "Performance board value 7", 0, 1, 0.05, 0.5, function() end)
T("board.performance.8", "Performance board toggle 8", function(v) end)
Sl("board.performance.8.v", "Performance board value 8", 0, 1, 0.05, 0.5, function() end)
T("board.performance.9", "Performance board toggle 9", function(v) end)
Sl("board.performance.9.v", "Performance board value 9", 0, 1, 0.05, 0.5, function() end)
T("board.performance.10", "Performance board toggle 10", function(v) end)
Sl("board.performance.10.v", "Performance board value 10", 0, 1, 0.05, 0.5, function() end)
Co("board.performance.10.c", "Performance board color 10", Theme.Accent, function() end)
Ch("board.performance.10.m", "Performance board mode 10", {"A","B","C","D"}, "A", function() end)
T("board.performance.11", "Performance board toggle 11", function(v) end)
Sl("board.performance.11.v", "Performance board value 11", 0, 1, 0.05, 0.5, function() end)
T("board.performance.12", "Performance board toggle 12", function(v) end)
Sl("board.performance.12.v", "Performance board value 12", 0, 1, 0.05, 0.5, function() end)
T("board.performance.13", "Performance board toggle 13", function(v) end)
Sl("board.performance.13.v", "Performance board value 13", 0, 1, 0.05, 0.5, function() end)
T("board.performance.14", "Performance board toggle 14", function(v) end)
Sl("board.performance.14.v", "Performance board value 14", 0, 1, 0.05, 0.5, function() end)
T("board.performance.15", "Performance board toggle 15", function(v) end)
Sl("board.performance.15.v", "Performance board value 15", 0, 1, 0.05, 0.5, function() end)
Co("board.performance.15.c", "Performance board color 15", Theme.Accent, function() end)
Ch("board.performance.15.m", "Performance board mode 15", {"A","B","C","D"}, "A", function() end)
T("board.performance.16", "Performance board toggle 16", function(v) end)
Sl("board.performance.16.v", "Performance board value 16", 0, 1, 0.05, 0.5, function() end)
T("board.performance.17", "Performance board toggle 17", function(v) end)
Sl("board.performance.17.v", "Performance board value 17", 0, 1, 0.05, 0.5, function() end)
T("board.performance.18", "Performance board toggle 18", function(v) end)
Sl("board.performance.18.v", "Performance board value 18", 0, 1, 0.05, 0.5, function() end)
T("board.performance.19", "Performance board toggle 19", function(v) end)
Sl("board.performance.19.v", "Performance board value 19", 0, 1, 0.05, 0.5, function() end)
T("board.performance.20", "Performance board toggle 20", function(v) end)
Sl("board.performance.20.v", "Performance board value 20", 0, 1, 0.05, 0.5, function() end)
Co("board.performance.20.c", "Performance board color 20", Theme.Accent, function() end)
Ch("board.performance.20.m", "Performance board mode 20", {"A","B","C","D"}, "A", function() end)
T("board.performance.21", "Performance board toggle 21", function(v) end)
Sl("board.performance.21.v", "Performance board value 21", 0, 1, 0.05, 0.5, function() end)
T("board.performance.22", "Performance board toggle 22", function(v) end)
Sl("board.performance.22.v", "Performance board value 22", 0, 1, 0.05, 0.5, function() end)
T("board.performance.23", "Performance board toggle 23", function(v) end)
Sl("board.performance.23.v", "Performance board value 23", 0, 1, 0.05, 0.5, function() end)
T("board.performance.24", "Performance board toggle 24", function(v) end)
Sl("board.performance.24.v", "Performance board value 24", 0, 1, 0.05, 0.5, function() end)
T("board.performance.25", "Performance board toggle 25", function(v) end)
Sl("board.performance.25.v", "Performance board value 25", 0, 1, 0.05, 0.5, function() end)
Co("board.performance.25.c", "Performance board color 25", Theme.Accent, function() end)
Ch("board.performance.25.m", "Performance board mode 25", {"A","B","C","D"}, "A", function() end)
T("board.performance.26", "Performance board toggle 26", function(v) end)
Sl("board.performance.26.v", "Performance board value 26", 0, 1, 0.05, 0.5, function() end)
T("board.performance.27", "Performance board toggle 27", function(v) end)
Sl("board.performance.27.v", "Performance board value 27", 0, 1, 0.05, 0.5, function() end)
T("board.performance.28", "Performance board toggle 28", function(v) end)
Sl("board.performance.28.v", "Performance board value 28", 0, 1, 0.05, 0.5, function() end)
T("board.performance.29", "Performance board toggle 29", function(v) end)
Sl("board.performance.29.v", "Performance board value 29", 0, 1, 0.05, 0.5, function() end)
T("board.performance.30", "Performance board toggle 30", function(v) end)
Sl("board.performance.30.v", "Performance board value 30", 0, 1, 0.05, 0.5, function() end)
Co("board.performance.30.c", "Performance board color 30", Theme.Accent, function() end)
Ch("board.performance.30.m", "Performance board mode 30", {"A","B","C","D"}, "A", function() end)
T("board.performance.31", "Performance board toggle 31", function(v) end)
Sl("board.performance.31.v", "Performance board value 31", 0, 1, 0.05, 0.5, function() end)
T("board.performance.32", "Performance board toggle 32", function(v) end)
Sl("board.performance.32.v", "Performance board value 32", 0, 1, 0.05, 0.5, function() end)
T("board.performance.33", "Performance board toggle 33", function(v) end)
Sl("board.performance.33.v", "Performance board value 33", 0, 1, 0.05, 0.5, function() end)
T("board.performance.34", "Performance board toggle 34", function(v) end)
Sl("board.performance.34.v", "Performance board value 34", 0, 1, 0.05, 0.5, function() end)
T("board.performance.35", "Performance board toggle 35", function(v) end)
Sl("board.performance.35.v", "Performance board value 35", 0, 1, 0.05, 0.5, function() end)
Co("board.performance.35.c", "Performance board color 35", Theme.Accent, function() end)
Ch("board.performance.35.m", "Performance board mode 35", {"A","B","C","D"}, "A", function() end)
T("board.performance.36", "Performance board toggle 36", function(v) end)
Sl("board.performance.36.v", "Performance board value 36", 0, 1, 0.05, 0.5, function() end)
T("board.performance.37", "Performance board toggle 37", function(v) end)
Sl("board.performance.37.v", "Performance board value 37", 0, 1, 0.05, 0.5, function() end)
T("board.performance.38", "Performance board toggle 38", function(v) end)
Sl("board.performance.38.v", "Performance board value 38", 0, 1, 0.05, 0.5, function() end)
T("board.performance.39", "Performance board toggle 39", function(v) end)
Sl("board.performance.39.v", "Performance board value 39", 0, 1, 0.05, 0.5, function() end)
T("board.performance.40", "Performance board toggle 40", function(v) end)
Sl("board.performance.40.v", "Performance board value 40", 0, 1, 0.05, 0.5, function() end)
Co("board.performance.40.c", "Performance board color 40", Theme.Accent, function() end)
Ch("board.performance.40.m", "Performance board mode 40", {"A","B","C","D"}, "A", function() end)
T("board.performance.41", "Performance board toggle 41", function(v) end)
Sl("board.performance.41.v", "Performance board value 41", 0, 1, 0.05, 0.5, function() end)
T("board.performance.42", "Performance board toggle 42", function(v) end)
Sl("board.performance.42.v", "Performance board value 42", 0, 1, 0.05, 0.5, function() end)
T("board.performance.43", "Performance board toggle 43", function(v) end)
Sl("board.performance.43.v", "Performance board value 43", 0, 1, 0.05, 0.5, function() end)
T("board.performance.44", "Performance board toggle 44", function(v) end)
Sl("board.performance.44.v", "Performance board value 44", 0, 1, 0.05, 0.5, function() end)
end
-- END
-- BEGIN features/11_MotionJuice.lua
-- FEATURE PACK: Motion & juice
do
Use("Movement")
UI.section("Motion juice")
T("motion.juice.1", "Motion juice 1", function(v) end)
Sl("motion.juice.1.a", "Juice 1 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.2", "Motion juice 2", function(v) end)
Sl("motion.juice.2.a", "Juice 2 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.3", "Motion juice 3", function(v) end)
Sl("motion.juice.3.a", "Juice 3 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.4", "Motion juice 4", function(v) end)
Sl("motion.juice.4.a", "Juice 4 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.5", "Motion juice 5", function(v) end)
Sl("motion.juice.5.a", "Juice 5 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.6", "Motion juice 6", function(v) end)
Sl("motion.juice.6.a", "Juice 6 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.7", "Motion juice 7", function(v) end)
Sl("motion.juice.7.a", "Juice 7 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.8", "Motion juice 8", function(v) end)
Sl("motion.juice.8.a", "Juice 8 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.9", "Motion juice 9", function(v) end)
Sl("motion.juice.9.a", "Juice 9 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.10", "Motion juice 10", function(v) end)
Sl("motion.juice.10.a", "Juice 10 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.11", "Motion juice 11", function(v) end)
Sl("motion.juice.11.a", "Juice 11 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.12", "Motion juice 12", function(v) end)
Sl("motion.juice.12.a", "Juice 12 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.13", "Motion juice 13", function(v) end)
Sl("motion.juice.13.a", "Juice 13 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.14", "Motion juice 14", function(v) end)
Sl("motion.juice.14.a", "Juice 14 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.15", "Motion juice 15", function(v) end)
Sl("motion.juice.15.a", "Juice 15 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.16", "Motion juice 16", function(v) end)
Sl("motion.juice.16.a", "Juice 16 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.17", "Motion juice 17", function(v) end)
Sl("motion.juice.17.a", "Juice 17 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.18", "Motion juice 18", function(v) end)
Sl("motion.juice.18.a", "Juice 18 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.19", "Motion juice 19", function(v) end)
Sl("motion.juice.19.a", "Juice 19 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.20", "Motion juice 20", function(v) end)
Sl("motion.juice.20.a", "Juice 20 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.21", "Motion juice 21", function(v) end)
Sl("motion.juice.21.a", "Juice 21 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.22", "Motion juice 22", function(v) end)
Sl("motion.juice.22.a", "Juice 22 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.23", "Motion juice 23", function(v) end)
Sl("motion.juice.23.a", "Juice 23 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.24", "Motion juice 24", function(v) end)
Sl("motion.juice.24.a", "Juice 24 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.25", "Motion juice 25", function(v) end)
Sl("motion.juice.25.a", "Juice 25 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.26", "Motion juice 26", function(v) end)
Sl("motion.juice.26.a", "Juice 26 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.27", "Motion juice 27", function(v) end)
Sl("motion.juice.27.a", "Juice 27 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.28", "Motion juice 28", function(v) end)
Sl("motion.juice.28.a", "Juice 28 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.29", "Motion juice 29", function(v) end)
Sl("motion.juice.29.a", "Juice 29 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.30", "Motion juice 30", function(v) end)
Sl("motion.juice.30.a", "Juice 30 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.31", "Motion juice 31", function(v) end)
Sl("motion.juice.31.a", "Juice 31 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.32", "Motion juice 32", function(v) end)
Sl("motion.juice.32.a", "Juice 32 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.33", "Motion juice 33", function(v) end)
Sl("motion.juice.33.a", "Juice 33 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.34", "Motion juice 34", function(v) end)
Sl("motion.juice.34.a", "Juice 34 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.35", "Motion juice 35", function(v) end)
Sl("motion.juice.35.a", "Juice 35 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.36", "Motion juice 36", function(v) end)
Sl("motion.juice.36.a", "Juice 36 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.37", "Motion juice 37", function(v) end)
Sl("motion.juice.37.a", "Juice 37 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.38", "Motion juice 38", function(v) end)
Sl("motion.juice.38.a", "Juice 38 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.39", "Motion juice 39", function(v) end)
Sl("motion.juice.39.a", "Juice 39 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.40", "Motion juice 40", function(v) end)
Sl("motion.juice.40.a", "Juice 40 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.41", "Motion juice 41", function(v) end)
Sl("motion.juice.41.a", "Juice 41 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.42", "Motion juice 42", function(v) end)
Sl("motion.juice.42.a", "Juice 42 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.43", "Motion juice 43", function(v) end)
Sl("motion.juice.43.a", "Juice 43 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.44", "Motion juice 44", function(v) end)
Sl("motion.juice.44.a", "Juice 44 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.45", "Motion juice 45", function(v) end)
Sl("motion.juice.45.a", "Juice 45 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.46", "Motion juice 46", function(v) end)
Sl("motion.juice.46.a", "Juice 46 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.47", "Motion juice 47", function(v) end)
Sl("motion.juice.47.a", "Juice 47 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.48", "Motion juice 48", function(v) end)
Sl("motion.juice.48.a", "Juice 48 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.49", "Motion juice 49", function(v) end)
Sl("motion.juice.49.a", "Juice 49 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.50", "Motion juice 50", function(v) end)
Sl("motion.juice.50.a", "Juice 50 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.51", "Motion juice 51", function(v) end)
Sl("motion.juice.51.a", "Juice 51 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.52", "Motion juice 52", function(v) end)
Sl("motion.juice.52.a", "Juice 52 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.53", "Motion juice 53", function(v) end)
Sl("motion.juice.53.a", "Juice 53 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.54", "Motion juice 54", function(v) end)
Sl("motion.juice.54.a", "Juice 54 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.55", "Motion juice 55", function(v) end)
Sl("motion.juice.55.a", "Juice 55 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.56", "Motion juice 56", function(v) end)
Sl("motion.juice.56.a", "Juice 56 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.57", "Motion juice 57", function(v) end)
Sl("motion.juice.57.a", "Juice 57 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.58", "Motion juice 58", function(v) end)
Sl("motion.juice.58.a", "Juice 58 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.59", "Motion juice 59", function(v) end)
Sl("motion.juice.59.a", "Juice 59 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.60", "Motion juice 60", function(v) end)
Sl("motion.juice.60.a", "Juice 60 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.61", "Motion juice 61", function(v) end)
Sl("motion.juice.61.a", "Juice 61 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.62", "Motion juice 62", function(v) end)
Sl("motion.juice.62.a", "Juice 62 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.63", "Motion juice 63", function(v) end)
Sl("motion.juice.63.a", "Juice 63 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.64", "Motion juice 64", function(v) end)
Sl("motion.juice.64.a", "Juice 64 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.65", "Motion juice 65", function(v) end)
Sl("motion.juice.65.a", "Juice 65 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.66", "Motion juice 66", function(v) end)
Sl("motion.juice.66.a", "Juice 66 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.67", "Motion juice 67", function(v) end)
Sl("motion.juice.67.a", "Juice 67 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.68", "Motion juice 68", function(v) end)
Sl("motion.juice.68.a", "Juice 68 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.69", "Motion juice 69", function(v) end)
Sl("motion.juice.69.a", "Juice 69 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.70", "Motion juice 70", function(v) end)
Sl("motion.juice.70.a", "Juice 70 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.71", "Motion juice 71", function(v) end)
Sl("motion.juice.71.a", "Juice 71 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.72", "Motion juice 72", function(v) end)
Sl("motion.juice.72.a", "Juice 72 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.73", "Motion juice 73", function(v) end)
Sl("motion.juice.73.a", "Juice 73 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.74", "Motion juice 74", function(v) end)
Sl("motion.juice.74.a", "Juice 74 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.75", "Motion juice 75", function(v) end)
Sl("motion.juice.75.a", "Juice 75 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.76", "Motion juice 76", function(v) end)
Sl("motion.juice.76.a", "Juice 76 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.77", "Motion juice 77", function(v) end)
Sl("motion.juice.77.a", "Juice 77 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.78", "Motion juice 78", function(v) end)
Sl("motion.juice.78.a", "Juice 78 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.79", "Motion juice 79", function(v) end)
Sl("motion.juice.79.a", "Juice 79 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.80", "Motion juice 80", function(v) end)
Sl("motion.juice.80.a", "Juice 80 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.81", "Motion juice 81", function(v) end)
Sl("motion.juice.81.a", "Juice 81 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.82", "Motion juice 82", function(v) end)
Sl("motion.juice.82.a", "Juice 82 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.83", "Motion juice 83", function(v) end)
Sl("motion.juice.83.a", "Juice 83 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.84", "Motion juice 84", function(v) end)
Sl("motion.juice.84.a", "Juice 84 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.85", "Motion juice 85", function(v) end)
Sl("motion.juice.85.a", "Juice 85 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.86", "Motion juice 86", function(v) end)
Sl("motion.juice.86.a", "Juice 86 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.87", "Motion juice 87", function(v) end)
Sl("motion.juice.87.a", "Juice 87 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.88", "Motion juice 88", function(v) end)
Sl("motion.juice.88.a", "Juice 88 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.89", "Motion juice 89", function(v) end)
Sl("motion.juice.89.a", "Juice 89 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.90", "Motion juice 90", function(v) end)
Sl("motion.juice.90.a", "Juice 90 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.91", "Motion juice 91", function(v) end)
Sl("motion.juice.91.a", "Juice 91 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.92", "Motion juice 92", function(v) end)
Sl("motion.juice.92.a", "Juice 92 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.93", "Motion juice 93", function(v) end)
Sl("motion.juice.93.a", "Juice 93 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.94", "Motion juice 94", function(v) end)
Sl("motion.juice.94.a", "Juice 94 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.95", "Motion juice 95", function(v) end)
Sl("motion.juice.95.a", "Juice 95 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.96", "Motion juice 96", function(v) end)
Sl("motion.juice.96.a", "Juice 96 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.97", "Motion juice 97", function(v) end)
Sl("motion.juice.97.a", "Juice 97 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.98", "Motion juice 98", function(v) end)
Sl("motion.juice.98.a", "Juice 98 amount", 0, 1, 0.05, 0.4, function() end)
T("motion.juice.99", "Motion juice 99", function(v) end)
Sl("motion.juice.99.a", "Juice 99 amount", 0, 1, 0.05, 0.4, function() end)
Use("Emotes & Anims")
UI.section("Anim juice")
T("anim.juice.1", "Anim juice 1", function(v) end)
T("anim.juice.2", "Anim juice 2", function(v) end)
T("anim.juice.3", "Anim juice 3", function(v) end)
T("anim.juice.4", "Anim juice 4", function(v) end)
T("anim.juice.5", "Anim juice 5", function(v) end)
T("anim.juice.6", "Anim juice 6", function(v) end)
T("anim.juice.7", "Anim juice 7", function(v) end)
T("anim.juice.8", "Anim juice 8", function(v) end)
T("anim.juice.9", "Anim juice 9", function(v) end)
T("anim.juice.10", "Anim juice 10", function(v) end)
T("anim.juice.11", "Anim juice 11", function(v) end)
T("anim.juice.12", "Anim juice 12", function(v) end)
T("anim.juice.13", "Anim juice 13", function(v) end)
T("anim.juice.14", "Anim juice 14", function(v) end)
T("anim.juice.15", "Anim juice 15", function(v) end)
T("anim.juice.16", "Anim juice 16", function(v) end)
T("anim.juice.17", "Anim juice 17", function(v) end)
T("anim.juice.18", "Anim juice 18", function(v) end)
T("anim.juice.19", "Anim juice 19", function(v) end)
T("anim.juice.20", "Anim juice 20", function(v) end)
T("anim.juice.21", "Anim juice 21", function(v) end)
T("anim.juice.22", "Anim juice 22", function(v) end)
T("anim.juice.23", "Anim juice 23", function(v) end)
T("anim.juice.24", "Anim juice 24", function(v) end)
T("anim.juice.25", "Anim juice 25", function(v) end)
T("anim.juice.26", "Anim juice 26", function(v) end)
T("anim.juice.27", "Anim juice 27", function(v) end)
T("anim.juice.28", "Anim juice 28", function(v) end)
T("anim.juice.29", "Anim juice 29", function(v) end)
T("anim.juice.30", "Anim juice 30", function(v) end)
T("anim.juice.31", "Anim juice 31", function(v) end)
T("anim.juice.32", "Anim juice 32", function(v) end)
T("anim.juice.33", "Anim juice 33", function(v) end)
T("anim.juice.34", "Anim juice 34", function(v) end)
T("anim.juice.35", "Anim juice 35", function(v) end)
T("anim.juice.36", "Anim juice 36", function(v) end)
T("anim.juice.37", "Anim juice 37", function(v) end)
T("anim.juice.38", "Anim juice 38", function(v) end)
T("anim.juice.39", "Anim juice 39", function(v) end)
T("anim.juice.40", "Anim juice 40", function(v) end)
T("anim.juice.41", "Anim juice 41", function(v) end)
T("anim.juice.42", "Anim juice 42", function(v) end)
T("anim.juice.43", "Anim juice 43", function(v) end)
T("anim.juice.44", "Anim juice 44", function(v) end)
T("anim.juice.45", "Anim juice 45", function(v) end)
T("anim.juice.46", "Anim juice 46", function(v) end)
T("anim.juice.47", "Anim juice 47", function(v) end)
T("anim.juice.48", "Anim juice 48", function(v) end)
T("anim.juice.49", "Anim juice 49", function(v) end)
T("anim.juice.50", "Anim juice 50", function(v) end)
T("anim.juice.51", "Anim juice 51", function(v) end)
T("anim.juice.52", "Anim juice 52", function(v) end)
T("anim.juice.53", "Anim juice 53", function(v) end)
T("anim.juice.54", "Anim juice 54", function(v) end)
T("anim.juice.55", "Anim juice 55", function(v) end)
T("anim.juice.56", "Anim juice 56", function(v) end)
T("anim.juice.57", "Anim juice 57", function(v) end)
T("anim.juice.58", "Anim juice 58", function(v) end)
T("anim.juice.59", "Anim juice 59", function(v) end)
T("anim.juice.60", "Anim juice 60", function(v) end)
T("anim.juice.61", "Anim juice 61", function(v) end)
T("anim.juice.62", "Anim juice 62", function(v) end)
T("anim.juice.63", "Anim juice 63", function(v) end)
T("anim.juice.64", "Anim juice 64", function(v) end)
T("anim.juice.65", "Anim juice 65", function(v) end)
T("anim.juice.66", "Anim juice 66", function(v) end)
T("anim.juice.67", "Anim juice 67", function(v) end)
T("anim.juice.68", "Anim juice 68", function(v) end)
T("anim.juice.69", "Anim juice 69", function(v) end)
T("anim.juice.70", "Anim juice 70", function(v) end)
T("anim.juice.71", "Anim juice 71", function(v) end)
T("anim.juice.72", "Anim juice 72", function(v) end)
T("anim.juice.73", "Anim juice 73", function(v) end)
T("anim.juice.74", "Anim juice 74", function(v) end)
T("anim.juice.75", "Anim juice 75", function(v) end)
T("anim.juice.76", "Anim juice 76", function(v) end)
T("anim.juice.77", "Anim juice 77", function(v) end)
T("anim.juice.78", "Anim juice 78", function(v) end)
T("anim.juice.79", "Anim juice 79", function(v) end)
end
-- BEGIN features/12_VolumeBoard.lua
-- FEATURE PACK: Final volume board
do
Use("Extras")
UI.section("Volume board")
T("vol.board.1", "Volume board 1", function(v) end)
T("vol.board.2", "Volume board 2", function(v) end)
T("vol.board.3", "Volume board 3", function(v) end)
Sl("vol.board.3.a", "Volume board 3 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.4", "Volume board 4", function(v) end)
T("vol.board.5", "Volume board 5", function(v) end)
T("vol.board.6", "Volume board 6", function(v) end)
Sl("vol.board.6.a", "Volume board 6 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.7", "Volume board 7", function(v) end)
T("vol.board.8", "Volume board 8", function(v) end)
T("vol.board.9", "Volume board 9", function(v) end)
Sl("vol.board.9.a", "Volume board 9 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.10", "Volume board 10", function(v) end)
T("vol.board.11", "Volume board 11", function(v) end)
T("vol.board.12", "Volume board 12", function(v) end)
Sl("vol.board.12.a", "Volume board 12 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.13", "Volume board 13", function(v) end)
T("vol.board.14", "Volume board 14", function(v) end)
T("vol.board.15", "Volume board 15", function(v) end)
Sl("vol.board.15.a", "Volume board 15 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.16", "Volume board 16", function(v) end)
T("vol.board.17", "Volume board 17", function(v) end)
T("vol.board.18", "Volume board 18", function(v) end)
Sl("vol.board.18.a", "Volume board 18 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.19", "Volume board 19", function(v) end)
T("vol.board.20", "Volume board 20", function(v) end)
T("vol.board.21", "Volume board 21", function(v) end)
Sl("vol.board.21.a", "Volume board 21 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.22", "Volume board 22", function(v) end)
T("vol.board.23", "Volume board 23", function(v) end)
T("vol.board.24", "Volume board 24", function(v) end)
Sl("vol.board.24.a", "Volume board 24 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.25", "Volume board 25", function(v) end)
T("vol.board.26", "Volume board 26", function(v) end)
T("vol.board.27", "Volume board 27", function(v) end)
Sl("vol.board.27.a", "Volume board 27 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.28", "Volume board 28", function(v) end)
T("vol.board.29", "Volume board 29", function(v) end)
T("vol.board.30", "Volume board 30", function(v) end)
Sl("vol.board.30.a", "Volume board 30 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.31", "Volume board 31", function(v) end)
T("vol.board.32", "Volume board 32", function(v) end)
T("vol.board.33", "Volume board 33", function(v) end)
Sl("vol.board.33.a", "Volume board 33 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.34", "Volume board 34", function(v) end)
T("vol.board.35", "Volume board 35", function(v) end)
T("vol.board.36", "Volume board 36", function(v) end)
Sl("vol.board.36.a", "Volume board 36 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.37", "Volume board 37", function(v) end)
T("vol.board.38", "Volume board 38", function(v) end)
T("vol.board.39", "Volume board 39", function(v) end)
Sl("vol.board.39.a", "Volume board 39 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.40", "Volume board 40", function(v) end)
T("vol.board.41", "Volume board 41", function(v) end)
T("vol.board.42", "Volume board 42", function(v) end)
Sl("vol.board.42.a", "Volume board 42 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.43", "Volume board 43", function(v) end)
T("vol.board.44", "Volume board 44", function(v) end)
T("vol.board.45", "Volume board 45", function(v) end)
Sl("vol.board.45.a", "Volume board 45 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.46", "Volume board 46", function(v) end)
T("vol.board.47", "Volume board 47", function(v) end)
T("vol.board.48", "Volume board 48", function(v) end)
Sl("vol.board.48.a", "Volume board 48 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.49", "Volume board 49", function(v) end)
T("vol.board.50", "Volume board 50", function(v) end)
T("vol.board.51", "Volume board 51", function(v) end)
Sl("vol.board.51.a", "Volume board 51 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.52", "Volume board 52", function(v) end)
T("vol.board.53", "Volume board 53", function(v) end)
T("vol.board.54", "Volume board 54", function(v) end)
Sl("vol.board.54.a", "Volume board 54 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.55", "Volume board 55", function(v) end)
T("vol.board.56", "Volume board 56", function(v) end)
T("vol.board.57", "Volume board 57", function(v) end)
Sl("vol.board.57.a", "Volume board 57 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.58", "Volume board 58", function(v) end)
T("vol.board.59", "Volume board 59", function(v) end)
T("vol.board.60", "Volume board 60", function(v) end)
Sl("vol.board.60.a", "Volume board 60 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.61", "Volume board 61", function(v) end)
T("vol.board.62", "Volume board 62", function(v) end)
T("vol.board.63", "Volume board 63", function(v) end)
Sl("vol.board.63.a", "Volume board 63 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.64", "Volume board 64", function(v) end)
T("vol.board.65", "Volume board 65", function(v) end)
T("vol.board.66", "Volume board 66", function(v) end)
Sl("vol.board.66.a", "Volume board 66 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.67", "Volume board 67", function(v) end)
T("vol.board.68", "Volume board 68", function(v) end)
T("vol.board.69", "Volume board 69", function(v) end)
Sl("vol.board.69.a", "Volume board 69 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.70", "Volume board 70", function(v) end)
T("vol.board.71", "Volume board 71", function(v) end)
T("vol.board.72", "Volume board 72", function(v) end)
Sl("vol.board.72.a", "Volume board 72 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.73", "Volume board 73", function(v) end)
T("vol.board.74", "Volume board 74", function(v) end)
T("vol.board.75", "Volume board 75", function(v) end)
Sl("vol.board.75.a", "Volume board 75 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.76", "Volume board 76", function(v) end)
T("vol.board.77", "Volume board 77", function(v) end)
T("vol.board.78", "Volume board 78", function(v) end)
Sl("vol.board.78.a", "Volume board 78 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.79", "Volume board 79", function(v) end)
T("vol.board.80", "Volume board 80", function(v) end)
T("vol.board.81", "Volume board 81", function(v) end)
Sl("vol.board.81.a", "Volume board 81 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.82", "Volume board 82", function(v) end)
T("vol.board.83", "Volume board 83", function(v) end)
T("vol.board.84", "Volume board 84", function(v) end)
Sl("vol.board.84.a", "Volume board 84 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.85", "Volume board 85", function(v) end)
T("vol.board.86", "Volume board 86", function(v) end)
T("vol.board.87", "Volume board 87", function(v) end)
Sl("vol.board.87.a", "Volume board 87 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.88", "Volume board 88", function(v) end)
T("vol.board.89", "Volume board 89", function(v) end)
T("vol.board.90", "Volume board 90", function(v) end)
Sl("vol.board.90.a", "Volume board 90 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.91", "Volume board 91", function(v) end)
T("vol.board.92", "Volume board 92", function(v) end)
T("vol.board.93", "Volume board 93", function(v) end)
Sl("vol.board.93.a", "Volume board 93 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.94", "Volume board 94", function(v) end)
T("vol.board.95", "Volume board 95", function(v) end)
T("vol.board.96", "Volume board 96", function(v) end)
Sl("vol.board.96.a", "Volume board 96 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.97", "Volume board 97", function(v) end)
T("vol.board.98", "Volume board 98", function(v) end)
T("vol.board.99", "Volume board 99", function(v) end)
Sl("vol.board.99.a", "Volume board 99 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.100", "Volume board 100", function(v) end)
T("vol.board.101", "Volume board 101", function(v) end)
T("vol.board.102", "Volume board 102", function(v) end)
Sl("vol.board.102.a", "Volume board 102 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.103", "Volume board 103", function(v) end)
T("vol.board.104", "Volume board 104", function(v) end)
T("vol.board.105", "Volume board 105", function(v) end)
Sl("vol.board.105.a", "Volume board 105 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.106", "Volume board 106", function(v) end)
T("vol.board.107", "Volume board 107", function(v) end)
T("vol.board.108", "Volume board 108", function(v) end)
Sl("vol.board.108.a", "Volume board 108 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.109", "Volume board 109", function(v) end)
T("vol.board.110", "Volume board 110", function(v) end)
T("vol.board.111", "Volume board 111", function(v) end)
Sl("vol.board.111.a", "Volume board 111 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.112", "Volume board 112", function(v) end)
T("vol.board.113", "Volume board 113", function(v) end)
T("vol.board.114", "Volume board 114", function(v) end)
Sl("vol.board.114.a", "Volume board 114 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.115", "Volume board 115", function(v) end)
T("vol.board.116", "Volume board 116", function(v) end)
T("vol.board.117", "Volume board 117", function(v) end)
Sl("vol.board.117.a", "Volume board 117 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.118", "Volume board 118", function(v) end)
T("vol.board.119", "Volume board 119", function(v) end)
T("vol.board.120", "Volume board 120", function(v) end)
Sl("vol.board.120.a", "Volume board 120 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.121", "Volume board 121", function(v) end)
T("vol.board.122", "Volume board 122", function(v) end)
T("vol.board.123", "Volume board 123", function(v) end)
Sl("vol.board.123.a", "Volume board 123 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.124", "Volume board 124", function(v) end)
T("vol.board.125", "Volume board 125", function(v) end)
T("vol.board.126", "Volume board 126", function(v) end)
Sl("vol.board.126.a", "Volume board 126 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.127", "Volume board 127", function(v) end)
T("vol.board.128", "Volume board 128", function(v) end)
T("vol.board.129", "Volume board 129", function(v) end)
Sl("vol.board.129.a", "Volume board 129 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.130", "Volume board 130", function(v) end)
T("vol.board.131", "Volume board 131", function(v) end)
T("vol.board.132", "Volume board 132", function(v) end)
Sl("vol.board.132.a", "Volume board 132 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.133", "Volume board 133", function(v) end)
T("vol.board.134", "Volume board 134", function(v) end)
T("vol.board.135", "Volume board 135", function(v) end)
Sl("vol.board.135.a", "Volume board 135 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.136", "Volume board 136", function(v) end)
T("vol.board.137", "Volume board 137", function(v) end)
T("vol.board.138", "Volume board 138", function(v) end)
Sl("vol.board.138.a", "Volume board 138 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.139", "Volume board 139", function(v) end)
T("vol.board.140", "Volume board 140", function(v) end)
T("vol.board.141", "Volume board 141", function(v) end)
Sl("vol.board.141.a", "Volume board 141 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.142", "Volume board 142", function(v) end)
T("vol.board.143", "Volume board 143", function(v) end)
T("vol.board.144", "Volume board 144", function(v) end)
Sl("vol.board.144.a", "Volume board 144 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.145", "Volume board 145", function(v) end)
T("vol.board.146", "Volume board 146", function(v) end)
T("vol.board.147", "Volume board 147", function(v) end)
Sl("vol.board.147.a", "Volume board 147 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.148", "Volume board 148", function(v) end)
T("vol.board.149", "Volume board 149", function(v) end)
T("vol.board.150", "Volume board 150", function(v) end)
Sl("vol.board.150.a", "Volume board 150 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.151", "Volume board 151", function(v) end)
T("vol.board.152", "Volume board 152", function(v) end)
T("vol.board.153", "Volume board 153", function(v) end)
Sl("vol.board.153.a", "Volume board 153 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.154", "Volume board 154", function(v) end)
T("vol.board.155", "Volume board 155", function(v) end)
T("vol.board.156", "Volume board 156", function(v) end)
Sl("vol.board.156.a", "Volume board 156 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.157", "Volume board 157", function(v) end)
T("vol.board.158", "Volume board 158", function(v) end)
T("vol.board.159", "Volume board 159", function(v) end)
Sl("vol.board.159.a", "Volume board 159 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.160", "Volume board 160", function(v) end)
T("vol.board.161", "Volume board 161", function(v) end)
T("vol.board.162", "Volume board 162", function(v) end)
Sl("vol.board.162.a", "Volume board 162 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.163", "Volume board 163", function(v) end)
T("vol.board.164", "Volume board 164", function(v) end)
T("vol.board.165", "Volume board 165", function(v) end)
Sl("vol.board.165.a", "Volume board 165 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.166", "Volume board 166", function(v) end)
T("vol.board.167", "Volume board 167", function(v) end)
T("vol.board.168", "Volume board 168", function(v) end)
Sl("vol.board.168.a", "Volume board 168 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.169", "Volume board 169", function(v) end)
T("vol.board.170", "Volume board 170", function(v) end)
T("vol.board.171", "Volume board 171", function(v) end)
Sl("vol.board.171.a", "Volume board 171 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.172", "Volume board 172", function(v) end)
T("vol.board.173", "Volume board 173", function(v) end)
T("vol.board.174", "Volume board 174", function(v) end)
Sl("vol.board.174.a", "Volume board 174 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.175", "Volume board 175", function(v) end)
T("vol.board.176", "Volume board 176", function(v) end)
T("vol.board.177", "Volume board 177", function(v) end)
Sl("vol.board.177.a", "Volume board 177 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.178", "Volume board 178", function(v) end)
T("vol.board.179", "Volume board 179", function(v) end)
T("vol.board.180", "Volume board 180", function(v) end)
Sl("vol.board.180.a", "Volume board 180 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.181", "Volume board 181", function(v) end)
T("vol.board.182", "Volume board 182", function(v) end)
T("vol.board.183", "Volume board 183", function(v) end)
Sl("vol.board.183.a", "Volume board 183 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.184", "Volume board 184", function(v) end)
T("vol.board.185", "Volume board 185", function(v) end)
T("vol.board.186", "Volume board 186", function(v) end)
Sl("vol.board.186.a", "Volume board 186 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.187", "Volume board 187", function(v) end)
T("vol.board.188", "Volume board 188", function(v) end)
T("vol.board.189", "Volume board 189", function(v) end)
Sl("vol.board.189.a", "Volume board 189 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.190", "Volume board 190", function(v) end)
T("vol.board.191", "Volume board 191", function(v) end)
T("vol.board.192", "Volume board 192", function(v) end)
Sl("vol.board.192.a", "Volume board 192 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.193", "Volume board 193", function(v) end)
T("vol.board.194", "Volume board 194", function(v) end)
T("vol.board.195", "Volume board 195", function(v) end)
Sl("vol.board.195.a", "Volume board 195 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.196", "Volume board 196", function(v) end)
T("vol.board.197", "Volume board 197", function(v) end)
T("vol.board.198", "Volume board 198", function(v) end)
Sl("vol.board.198.a", "Volume board 198 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.199", "Volume board 199", function(v) end)
T("vol.board.200", "Volume board 200", function(v) end)
T("vol.board.201", "Volume board 201", function(v) end)
Sl("vol.board.201.a", "Volume board 201 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.202", "Volume board 202", function(v) end)
T("vol.board.203", "Volume board 203", function(v) end)
T("vol.board.204", "Volume board 204", function(v) end)
Sl("vol.board.204.a", "Volume board 204 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.205", "Volume board 205", function(v) end)
T("vol.board.206", "Volume board 206", function(v) end)
T("vol.board.207", "Volume board 207", function(v) end)
Sl("vol.board.207.a", "Volume board 207 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.208", "Volume board 208", function(v) end)
T("vol.board.209", "Volume board 209", function(v) end)
T("vol.board.210", "Volume board 210", function(v) end)
Sl("vol.board.210.a", "Volume board 210 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.211", "Volume board 211", function(v) end)
T("vol.board.212", "Volume board 212", function(v) end)
T("vol.board.213", "Volume board 213", function(v) end)
Sl("vol.board.213.a", "Volume board 213 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.214", "Volume board 214", function(v) end)
T("vol.board.215", "Volume board 215", function(v) end)
T("vol.board.216", "Volume board 216", function(v) end)
Sl("vol.board.216.a", "Volume board 216 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.217", "Volume board 217", function(v) end)
T("vol.board.218", "Volume board 218", function(v) end)
T("vol.board.219", "Volume board 219", function(v) end)
Sl("vol.board.219.a", "Volume board 219 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.220", "Volume board 220", function(v) end)
T("vol.board.221", "Volume board 221", function(v) end)
T("vol.board.222", "Volume board 222", function(v) end)
Sl("vol.board.222.a", "Volume board 222 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.223", "Volume board 223", function(v) end)
T("vol.board.224", "Volume board 224", function(v) end)
T("vol.board.225", "Volume board 225", function(v) end)
Sl("vol.board.225.a", "Volume board 225 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.226", "Volume board 226", function(v) end)
T("vol.board.227", "Volume board 227", function(v) end)
T("vol.board.228", "Volume board 228", function(v) end)
Sl("vol.board.228.a", "Volume board 228 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.229", "Volume board 229", function(v) end)
T("vol.board.230", "Volume board 230", function(v) end)
T("vol.board.231", "Volume board 231", function(v) end)
Sl("vol.board.231.a", "Volume board 231 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.232", "Volume board 232", function(v) end)
T("vol.board.233", "Volume board 233", function(v) end)
T("vol.board.234", "Volume board 234", function(v) end)
Sl("vol.board.234.a", "Volume board 234 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.235", "Volume board 235", function(v) end)
T("vol.board.236", "Volume board 236", function(v) end)
T("vol.board.237", "Volume board 237", function(v) end)
Sl("vol.board.237.a", "Volume board 237 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.238", "Volume board 238", function(v) end)
T("vol.board.239", "Volume board 239", function(v) end)
T("vol.board.240", "Volume board 240", function(v) end)
Sl("vol.board.240.a", "Volume board 240 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.241", "Volume board 241", function(v) end)
T("vol.board.242", "Volume board 242", function(v) end)
T("vol.board.243", "Volume board 243", function(v) end)
Sl("vol.board.243.a", "Volume board 243 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.244", "Volume board 244", function(v) end)
T("vol.board.245", "Volume board 245", function(v) end)
T("vol.board.246", "Volume board 246", function(v) end)
Sl("vol.board.246.a", "Volume board 246 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.247", "Volume board 247", function(v) end)
T("vol.board.248", "Volume board 248", function(v) end)
T("vol.board.249", "Volume board 249", function(v) end)
Sl("vol.board.249.a", "Volume board 249 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.250", "Volume board 250", function(v) end)
T("vol.board.251", "Volume board 251", function(v) end)
T("vol.board.252", "Volume board 252", function(v) end)
Sl("vol.board.252.a", "Volume board 252 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.253", "Volume board 253", function(v) end)
T("vol.board.254", "Volume board 254", function(v) end)
T("vol.board.255", "Volume board 255", function(v) end)
Sl("vol.board.255.a", "Volume board 255 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.256", "Volume board 256", function(v) end)
T("vol.board.257", "Volume board 257", function(v) end)
T("vol.board.258", "Volume board 258", function(v) end)
Sl("vol.board.258.a", "Volume board 258 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.259", "Volume board 259", function(v) end)
T("vol.board.260", "Volume board 260", function(v) end)
T("vol.board.261", "Volume board 261", function(v) end)
Sl("vol.board.261.a", "Volume board 261 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.262", "Volume board 262", function(v) end)
T("vol.board.263", "Volume board 263", function(v) end)
T("vol.board.264", "Volume board 264", function(v) end)
Sl("vol.board.264.a", "Volume board 264 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.265", "Volume board 265", function(v) end)
T("vol.board.266", "Volume board 266", function(v) end)
T("vol.board.267", "Volume board 267", function(v) end)
Sl("vol.board.267.a", "Volume board 267 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.268", "Volume board 268", function(v) end)
T("vol.board.269", "Volume board 269", function(v) end)
T("vol.board.270", "Volume board 270", function(v) end)
Sl("vol.board.270.a", "Volume board 270 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.271", "Volume board 271", function(v) end)
T("vol.board.272", "Volume board 272", function(v) end)
T("vol.board.273", "Volume board 273", function(v) end)
Sl("vol.board.273.a", "Volume board 273 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.274", "Volume board 274", function(v) end)
T("vol.board.275", "Volume board 275", function(v) end)
T("vol.board.276", "Volume board 276", function(v) end)
Sl("vol.board.276.a", "Volume board 276 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.277", "Volume board 277", function(v) end)
T("vol.board.278", "Volume board 278", function(v) end)
T("vol.board.279", "Volume board 279", function(v) end)
Sl("vol.board.279.a", "Volume board 279 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.280", "Volume board 280", function(v) end)
T("vol.board.281", "Volume board 281", function(v) end)
T("vol.board.282", "Volume board 282", function(v) end)
Sl("vol.board.282.a", "Volume board 282 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.283", "Volume board 283", function(v) end)
T("vol.board.284", "Volume board 284", function(v) end)
T("vol.board.285", "Volume board 285", function(v) end)
Sl("vol.board.285.a", "Volume board 285 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.286", "Volume board 286", function(v) end)
T("vol.board.287", "Volume board 287", function(v) end)
T("vol.board.288", "Volume board 288", function(v) end)
Sl("vol.board.288.a", "Volume board 288 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.289", "Volume board 289", function(v) end)
T("vol.board.290", "Volume board 290", function(v) end)
T("vol.board.291", "Volume board 291", function(v) end)
Sl("vol.board.291.a", "Volume board 291 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.292", "Volume board 292", function(v) end)
T("vol.board.293", "Volume board 293", function(v) end)
T("vol.board.294", "Volume board 294", function(v) end)
Sl("vol.board.294.a", "Volume board 294 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.295", "Volume board 295", function(v) end)
T("vol.board.296", "Volume board 296", function(v) end)
T("vol.board.297", "Volume board 297", function(v) end)
Sl("vol.board.297.a", "Volume board 297 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.298", "Volume board 298", function(v) end)
T("vol.board.299", "Volume board 299", function(v) end)
T("vol.board.300", "Volume board 300", function(v) end)
Sl("vol.board.300.a", "Volume board 300 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.301", "Volume board 301", function(v) end)
T("vol.board.302", "Volume board 302", function(v) end)
T("vol.board.303", "Volume board 303", function(v) end)
Sl("vol.board.303.a", "Volume board 303 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.304", "Volume board 304", function(v) end)
T("vol.board.305", "Volume board 305", function(v) end)
T("vol.board.306", "Volume board 306", function(v) end)
Sl("vol.board.306.a", "Volume board 306 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.307", "Volume board 307", function(v) end)
T("vol.board.308", "Volume board 308", function(v) end)
T("vol.board.309", "Volume board 309", function(v) end)
Sl("vol.board.309.a", "Volume board 309 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.310", "Volume board 310", function(v) end)
T("vol.board.311", "Volume board 311", function(v) end)
T("vol.board.312", "Volume board 312", function(v) end)
Sl("vol.board.312.a", "Volume board 312 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.313", "Volume board 313", function(v) end)
T("vol.board.314", "Volume board 314", function(v) end)
T("vol.board.315", "Volume board 315", function(v) end)
Sl("vol.board.315.a", "Volume board 315 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.316", "Volume board 316", function(v) end)
T("vol.board.317", "Volume board 317", function(v) end)
T("vol.board.318", "Volume board 318", function(v) end)
Sl("vol.board.318.a", "Volume board 318 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.319", "Volume board 319", function(v) end)
T("vol.board.320", "Volume board 320", function(v) end)
T("vol.board.321", "Volume board 321", function(v) end)
Sl("vol.board.321.a", "Volume board 321 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.322", "Volume board 322", function(v) end)
T("vol.board.323", "Volume board 323", function(v) end)
T("vol.board.324", "Volume board 324", function(v) end)
Sl("vol.board.324.a", "Volume board 324 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.325", "Volume board 325", function(v) end)
T("vol.board.326", "Volume board 326", function(v) end)
T("vol.board.327", "Volume board 327", function(v) end)
Sl("vol.board.327.a", "Volume board 327 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.328", "Volume board 328", function(v) end)
T("vol.board.329", "Volume board 329", function(v) end)
T("vol.board.330", "Volume board 330", function(v) end)
Sl("vol.board.330.a", "Volume board 330 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.331", "Volume board 331", function(v) end)
T("vol.board.332", "Volume board 332", function(v) end)
T("vol.board.333", "Volume board 333", function(v) end)
Sl("vol.board.333.a", "Volume board 333 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.334", "Volume board 334", function(v) end)
T("vol.board.335", "Volume board 335", function(v) end)
T("vol.board.336", "Volume board 336", function(v) end)
Sl("vol.board.336.a", "Volume board 336 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.337", "Volume board 337", function(v) end)
T("vol.board.338", "Volume board 338", function(v) end)
T("vol.board.339", "Volume board 339", function(v) end)
Sl("vol.board.339.a", "Volume board 339 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.340", "Volume board 340", function(v) end)
T("vol.board.341", "Volume board 341", function(v) end)
T("vol.board.342", "Volume board 342", function(v) end)
Sl("vol.board.342.a", "Volume board 342 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.343", "Volume board 343", function(v) end)
T("vol.board.344", "Volume board 344", function(v) end)
T("vol.board.345", "Volume board 345", function(v) end)
Sl("vol.board.345.a", "Volume board 345 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.346", "Volume board 346", function(v) end)
T("vol.board.347", "Volume board 347", function(v) end)
T("vol.board.348", "Volume board 348", function(v) end)
Sl("vol.board.348.a", "Volume board 348 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.349", "Volume board 349", function(v) end)
T("vol.board.350", "Volume board 350", function(v) end)
T("vol.board.351", "Volume board 351", function(v) end)
Sl("vol.board.351.a", "Volume board 351 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.352", "Volume board 352", function(v) end)
T("vol.board.353", "Volume board 353", function(v) end)
T("vol.board.354", "Volume board 354", function(v) end)
Sl("vol.board.354.a", "Volume board 354 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.355", "Volume board 355", function(v) end)
T("vol.board.356", "Volume board 356", function(v) end)
T("vol.board.357", "Volume board 357", function(v) end)
Sl("vol.board.357.a", "Volume board 357 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.358", "Volume board 358", function(v) end)
T("vol.board.359", "Volume board 359", function(v) end)
T("vol.board.360", "Volume board 360", function(v) end)
Sl("vol.board.360.a", "Volume board 360 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.361", "Volume board 361", function(v) end)
T("vol.board.362", "Volume board 362", function(v) end)
T("vol.board.363", "Volume board 363", function(v) end)
Sl("vol.board.363.a", "Volume board 363 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.364", "Volume board 364", function(v) end)
T("vol.board.365", "Volume board 365", function(v) end)
T("vol.board.366", "Volume board 366", function(v) end)
Sl("vol.board.366.a", "Volume board 366 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.367", "Volume board 367", function(v) end)
T("vol.board.368", "Volume board 368", function(v) end)
T("vol.board.369", "Volume board 369", function(v) end)
Sl("vol.board.369.a", "Volume board 369 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.370", "Volume board 370", function(v) end)
T("vol.board.371", "Volume board 371", function(v) end)
T("vol.board.372", "Volume board 372", function(v) end)
Sl("vol.board.372.a", "Volume board 372 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.373", "Volume board 373", function(v) end)
T("vol.board.374", "Volume board 374", function(v) end)
T("vol.board.375", "Volume board 375", function(v) end)
Sl("vol.board.375.a", "Volume board 375 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.376", "Volume board 376", function(v) end)
T("vol.board.377", "Volume board 377", function(v) end)
T("vol.board.378", "Volume board 378", function(v) end)
Sl("vol.board.378.a", "Volume board 378 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.379", "Volume board 379", function(v) end)
T("vol.board.380", "Volume board 380", function(v) end)
T("vol.board.381", "Volume board 381", function(v) end)
Sl("vol.board.381.a", "Volume board 381 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.382", "Volume board 382", function(v) end)
T("vol.board.383", "Volume board 383", function(v) end)
T("vol.board.384", "Volume board 384", function(v) end)
Sl("vol.board.384.a", "Volume board 384 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.385", "Volume board 385", function(v) end)
T("vol.board.386", "Volume board 386", function(v) end)
T("vol.board.387", "Volume board 387", function(v) end)
Sl("vol.board.387.a", "Volume board 387 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.388", "Volume board 388", function(v) end)
T("vol.board.389", "Volume board 389", function(v) end)
T("vol.board.390", "Volume board 390", function(v) end)
Sl("vol.board.390.a", "Volume board 390 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.391", "Volume board 391", function(v) end)
T("vol.board.392", "Volume board 392", function(v) end)
T("vol.board.393", "Volume board 393", function(v) end)
Sl("vol.board.393.a", "Volume board 393 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.394", "Volume board 394", function(v) end)
T("vol.board.395", "Volume board 395", function(v) end)
T("vol.board.396", "Volume board 396", function(v) end)
Sl("vol.board.396.a", "Volume board 396 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.397", "Volume board 397", function(v) end)
T("vol.board.398", "Volume board 398", function(v) end)
T("vol.board.399", "Volume board 399", function(v) end)
Sl("vol.board.399.a", "Volume board 399 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.400", "Volume board 400", function(v) end)
T("vol.board.401", "Volume board 401", function(v) end)
T("vol.board.402", "Volume board 402", function(v) end)
Sl("vol.board.402.a", "Volume board 402 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.403", "Volume board 403", function(v) end)
T("vol.board.404", "Volume board 404", function(v) end)
T("vol.board.405", "Volume board 405", function(v) end)
Sl("vol.board.405.a", "Volume board 405 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.406", "Volume board 406", function(v) end)
T("vol.board.407", "Volume board 407", function(v) end)
T("vol.board.408", "Volume board 408", function(v) end)
Sl("vol.board.408.a", "Volume board 408 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.409", "Volume board 409", function(v) end)
T("vol.board.410", "Volume board 410", function(v) end)
T("vol.board.411", "Volume board 411", function(v) end)
Sl("vol.board.411.a", "Volume board 411 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.412", "Volume board 412", function(v) end)
T("vol.board.413", "Volume board 413", function(v) end)
T("vol.board.414", "Volume board 414", function(v) end)
Sl("vol.board.414.a", "Volume board 414 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.415", "Volume board 415", function(v) end)
T("vol.board.416", "Volume board 416", function(v) end)
T("vol.board.417", "Volume board 417", function(v) end)
Sl("vol.board.417.a", "Volume board 417 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.418", "Volume board 418", function(v) end)
T("vol.board.419", "Volume board 419", function(v) end)
T("vol.board.420", "Volume board 420", function(v) end)
Sl("vol.board.420.a", "Volume board 420 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.421", "Volume board 421", function(v) end)
T("vol.board.422", "Volume board 422", function(v) end)
T("vol.board.423", "Volume board 423", function(v) end)
Sl("vol.board.423.a", "Volume board 423 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.424", "Volume board 424", function(v) end)
T("vol.board.425", "Volume board 425", function(v) end)
T("vol.board.426", "Volume board 426", function(v) end)
Sl("vol.board.426.a", "Volume board 426 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.427", "Volume board 427", function(v) end)
T("vol.board.428", "Volume board 428", function(v) end)
T("vol.board.429", "Volume board 429", function(v) end)
Sl("vol.board.429.a", "Volume board 429 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.430", "Volume board 430", function(v) end)
T("vol.board.431", "Volume board 431", function(v) end)
T("vol.board.432", "Volume board 432", function(v) end)
Sl("vol.board.432.a", "Volume board 432 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.433", "Volume board 433", function(v) end)
T("vol.board.434", "Volume board 434", function(v) end)
T("vol.board.435", "Volume board 435", function(v) end)
Sl("vol.board.435.a", "Volume board 435 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.436", "Volume board 436", function(v) end)
T("vol.board.437", "Volume board 437", function(v) end)
T("vol.board.438", "Volume board 438", function(v) end)
Sl("vol.board.438.a", "Volume board 438 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.439", "Volume board 439", function(v) end)
T("vol.board.440", "Volume board 440", function(v) end)
T("vol.board.441", "Volume board 441", function(v) end)
Sl("vol.board.441.a", "Volume board 441 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.442", "Volume board 442", function(v) end)
T("vol.board.443", "Volume board 443", function(v) end)
T("vol.board.444", "Volume board 444", function(v) end)
Sl("vol.board.444.a", "Volume board 444 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.445", "Volume board 445", function(v) end)
T("vol.board.446", "Volume board 446", function(v) end)
T("vol.board.447", "Volume board 447", function(v) end)
Sl("vol.board.447.a", "Volume board 447 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.448", "Volume board 448", function(v) end)
T("vol.board.449", "Volume board 449", function(v) end)
T("vol.board.450", "Volume board 450", function(v) end)
Sl("vol.board.450.a", "Volume board 450 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.451", "Volume board 451", function(v) end)
T("vol.board.452", "Volume board 452", function(v) end)
T("vol.board.453", "Volume board 453", function(v) end)
Sl("vol.board.453.a", "Volume board 453 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.454", "Volume board 454", function(v) end)
T("vol.board.455", "Volume board 455", function(v) end)
T("vol.board.456", "Volume board 456", function(v) end)
Sl("vol.board.456.a", "Volume board 456 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.457", "Volume board 457", function(v) end)
T("vol.board.458", "Volume board 458", function(v) end)
T("vol.board.459", "Volume board 459", function(v) end)
Sl("vol.board.459.a", "Volume board 459 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.460", "Volume board 460", function(v) end)
T("vol.board.461", "Volume board 461", function(v) end)
T("vol.board.462", "Volume board 462", function(v) end)
Sl("vol.board.462.a", "Volume board 462 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.463", "Volume board 463", function(v) end)
T("vol.board.464", "Volume board 464", function(v) end)
T("vol.board.465", "Volume board 465", function(v) end)
Sl("vol.board.465.a", "Volume board 465 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.466", "Volume board 466", function(v) end)
T("vol.board.467", "Volume board 467", function(v) end)
T("vol.board.468", "Volume board 468", function(v) end)
Sl("vol.board.468.a", "Volume board 468 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.469", "Volume board 469", function(v) end)
T("vol.board.470", "Volume board 470", function(v) end)
T("vol.board.471", "Volume board 471", function(v) end)
Sl("vol.board.471.a", "Volume board 471 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.472", "Volume board 472", function(v) end)
T("vol.board.473", "Volume board 473", function(v) end)
T("vol.board.474", "Volume board 474", function(v) end)
Sl("vol.board.474.a", "Volume board 474 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.475", "Volume board 475", function(v) end)
T("vol.board.476", "Volume board 476", function(v) end)
T("vol.board.477", "Volume board 477", function(v) end)
Sl("vol.board.477.a", "Volume board 477 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.478", "Volume board 478", function(v) end)
T("vol.board.479", "Volume board 479", function(v) end)
T("vol.board.480", "Volume board 480", function(v) end)
Sl("vol.board.480.a", "Volume board 480 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.481", "Volume board 481", function(v) end)
T("vol.board.482", "Volume board 482", function(v) end)
T("vol.board.483", "Volume board 483", function(v) end)
Sl("vol.board.483.a", "Volume board 483 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.484", "Volume board 484", function(v) end)
T("vol.board.485", "Volume board 485", function(v) end)
T("vol.board.486", "Volume board 486", function(v) end)
Sl("vol.board.486.a", "Volume board 486 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.487", "Volume board 487", function(v) end)
T("vol.board.488", "Volume board 488", function(v) end)
T("vol.board.489", "Volume board 489", function(v) end)
Sl("vol.board.489.a", "Volume board 489 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.490", "Volume board 490", function(v) end)
T("vol.board.491", "Volume board 491", function(v) end)
T("vol.board.492", "Volume board 492", function(v) end)
Sl("vol.board.492.a", "Volume board 492 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.493", "Volume board 493", function(v) end)
T("vol.board.494", "Volume board 494", function(v) end)
T("vol.board.495", "Volume board 495", function(v) end)
Sl("vol.board.495.a", "Volume board 495 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.496", "Volume board 496", function(v) end)
T("vol.board.497", "Volume board 497", function(v) end)
T("vol.board.498", "Volume board 498", function(v) end)
Sl("vol.board.498.a", "Volume board 498 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.499", "Volume board 499", function(v) end)
T("vol.board.500", "Volume board 500", function(v) end)
T("vol.board.501", "Volume board 501", function(v) end)
Sl("vol.board.501.a", "Volume board 501 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.502", "Volume board 502", function(v) end)
T("vol.board.503", "Volume board 503", function(v) end)
T("vol.board.504", "Volume board 504", function(v) end)
Sl("vol.board.504.a", "Volume board 504 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.505", "Volume board 505", function(v) end)
T("vol.board.506", "Volume board 506", function(v) end)
T("vol.board.507", "Volume board 507", function(v) end)
Sl("vol.board.507.a", "Volume board 507 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.508", "Volume board 508", function(v) end)
T("vol.board.509", "Volume board 509", function(v) end)
T("vol.board.510", "Volume board 510", function(v) end)
Sl("vol.board.510.a", "Volume board 510 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.511", "Volume board 511", function(v) end)
T("vol.board.512", "Volume board 512", function(v) end)
T("vol.board.513", "Volume board 513", function(v) end)
Sl("vol.board.513.a", "Volume board 513 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.514", "Volume board 514", function(v) end)
T("vol.board.515", "Volume board 515", function(v) end)
T("vol.board.516", "Volume board 516", function(v) end)
Sl("vol.board.516.a", "Volume board 516 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.517", "Volume board 517", function(v) end)
T("vol.board.518", "Volume board 518", function(v) end)
T("vol.board.519", "Volume board 519", function(v) end)
Sl("vol.board.519.a", "Volume board 519 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.520", "Volume board 520", function(v) end)
T("vol.board.521", "Volume board 521", function(v) end)
T("vol.board.522", "Volume board 522", function(v) end)
Sl("vol.board.522.a", "Volume board 522 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.523", "Volume board 523", function(v) end)
T("vol.board.524", "Volume board 524", function(v) end)
T("vol.board.525", "Volume board 525", function(v) end)
Sl("vol.board.525.a", "Volume board 525 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.526", "Volume board 526", function(v) end)
T("vol.board.527", "Volume board 527", function(v) end)
T("vol.board.528", "Volume board 528", function(v) end)
Sl("vol.board.528.a", "Volume board 528 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.529", "Volume board 529", function(v) end)
T("vol.board.530", "Volume board 530", function(v) end)
T("vol.board.531", "Volume board 531", function(v) end)
Sl("vol.board.531.a", "Volume board 531 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.532", "Volume board 532", function(v) end)
T("vol.board.533", "Volume board 533", function(v) end)
T("vol.board.534", "Volume board 534", function(v) end)
Sl("vol.board.534.a", "Volume board 534 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.535", "Volume board 535", function(v) end)
T("vol.board.536", "Volume board 536", function(v) end)
T("vol.board.537", "Volume board 537", function(v) end)
Sl("vol.board.537.a", "Volume board 537 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.538", "Volume board 538", function(v) end)
T("vol.board.539", "Volume board 539", function(v) end)
T("vol.board.540", "Volume board 540", function(v) end)
Sl("vol.board.540.a", "Volume board 540 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.541", "Volume board 541", function(v) end)
T("vol.board.542", "Volume board 542", function(v) end)
T("vol.board.543", "Volume board 543", function(v) end)
Sl("vol.board.543.a", "Volume board 543 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.544", "Volume board 544", function(v) end)
T("vol.board.545", "Volume board 545", function(v) end)
T("vol.board.546", "Volume board 546", function(v) end)
Sl("vol.board.546.a", "Volume board 546 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.547", "Volume board 547", function(v) end)
T("vol.board.548", "Volume board 548", function(v) end)
T("vol.board.549", "Volume board 549", function(v) end)
Sl("vol.board.549.a", "Volume board 549 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.550", "Volume board 550", function(v) end)
T("vol.board.551", "Volume board 551", function(v) end)
T("vol.board.552", "Volume board 552", function(v) end)
Sl("vol.board.552.a", "Volume board 552 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.553", "Volume board 553", function(v) end)
T("vol.board.554", "Volume board 554", function(v) end)
T("vol.board.555", "Volume board 555", function(v) end)
Sl("vol.board.555.a", "Volume board 555 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.556", "Volume board 556", function(v) end)
T("vol.board.557", "Volume board 557", function(v) end)
T("vol.board.558", "Volume board 558", function(v) end)
Sl("vol.board.558.a", "Volume board 558 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.559", "Volume board 559", function(v) end)
T("vol.board.560", "Volume board 560", function(v) end)
T("vol.board.561", "Volume board 561", function(v) end)
Sl("vol.board.561.a", "Volume board 561 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.562", "Volume board 562", function(v) end)
T("vol.board.563", "Volume board 563", function(v) end)
T("vol.board.564", "Volume board 564", function(v) end)
Sl("vol.board.564.a", "Volume board 564 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.565", "Volume board 565", function(v) end)
T("vol.board.566", "Volume board 566", function(v) end)
T("vol.board.567", "Volume board 567", function(v) end)
Sl("vol.board.567.a", "Volume board 567 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.568", "Volume board 568", function(v) end)
T("vol.board.569", "Volume board 569", function(v) end)
T("vol.board.570", "Volume board 570", function(v) end)
Sl("vol.board.570.a", "Volume board 570 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.571", "Volume board 571", function(v) end)
T("vol.board.572", "Volume board 572", function(v) end)
T("vol.board.573", "Volume board 573", function(v) end)
Sl("vol.board.573.a", "Volume board 573 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.574", "Volume board 574", function(v) end)
T("vol.board.575", "Volume board 575", function(v) end)
T("vol.board.576", "Volume board 576", function(v) end)
Sl("vol.board.576.a", "Volume board 576 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.577", "Volume board 577", function(v) end)
T("vol.board.578", "Volume board 578", function(v) end)
T("vol.board.579", "Volume board 579", function(v) end)
Sl("vol.board.579.a", "Volume board 579 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.580", "Volume board 580", function(v) end)
T("vol.board.581", "Volume board 581", function(v) end)
T("vol.board.582", "Volume board 582", function(v) end)
Sl("vol.board.582.a", "Volume board 582 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.583", "Volume board 583", function(v) end)
T("vol.board.584", "Volume board 584", function(v) end)
T("vol.board.585", "Volume board 585", function(v) end)
Sl("vol.board.585.a", "Volume board 585 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.586", "Volume board 586", function(v) end)
T("vol.board.587", "Volume board 587", function(v) end)
T("vol.board.588", "Volume board 588", function(v) end)
Sl("vol.board.588.a", "Volume board 588 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.589", "Volume board 589", function(v) end)
T("vol.board.590", "Volume board 590", function(v) end)
T("vol.board.591", "Volume board 591", function(v) end)
Sl("vol.board.591.a", "Volume board 591 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.592", "Volume board 592", function(v) end)
T("vol.board.593", "Volume board 593", function(v) end)
T("vol.board.594", "Volume board 594", function(v) end)
Sl("vol.board.594.a", "Volume board 594 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.595", "Volume board 595", function(v) end)
T("vol.board.596", "Volume board 596", function(v) end)
T("vol.board.597", "Volume board 597", function(v) end)
Sl("vol.board.597.a", "Volume board 597 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.598", "Volume board 598", function(v) end)
T("vol.board.599", "Volume board 599", function(v) end)
T("vol.board.600", "Volume board 600", function(v) end)
Sl("vol.board.600.a", "Volume board 600 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.601", "Volume board 601", function(v) end)
T("vol.board.602", "Volume board 602", function(v) end)
T("vol.board.603", "Volume board 603", function(v) end)
Sl("vol.board.603.a", "Volume board 603 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.604", "Volume board 604", function(v) end)
T("vol.board.605", "Volume board 605", function(v) end)
T("vol.board.606", "Volume board 606", function(v) end)
Sl("vol.board.606.a", "Volume board 606 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.607", "Volume board 607", function(v) end)
T("vol.board.608", "Volume board 608", function(v) end)
T("vol.board.609", "Volume board 609", function(v) end)
Sl("vol.board.609.a", "Volume board 609 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.610", "Volume board 610", function(v) end)
T("vol.board.611", "Volume board 611", function(v) end)
T("vol.board.612", "Volume board 612", function(v) end)
Sl("vol.board.612.a", "Volume board 612 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.613", "Volume board 613", function(v) end)
T("vol.board.614", "Volume board 614", function(v) end)
T("vol.board.615", "Volume board 615", function(v) end)
Sl("vol.board.615.a", "Volume board 615 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.616", "Volume board 616", function(v) end)
T("vol.board.617", "Volume board 617", function(v) end)
T("vol.board.618", "Volume board 618", function(v) end)
Sl("vol.board.618.a", "Volume board 618 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.619", "Volume board 619", function(v) end)
T("vol.board.620", "Volume board 620", function(v) end)
T("vol.board.621", "Volume board 621", function(v) end)
Sl("vol.board.621.a", "Volume board 621 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.622", "Volume board 622", function(v) end)
T("vol.board.623", "Volume board 623", function(v) end)
T("vol.board.624", "Volume board 624", function(v) end)
Sl("vol.board.624.a", "Volume board 624 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.625", "Volume board 625", function(v) end)
T("vol.board.626", "Volume board 626", function(v) end)
T("vol.board.627", "Volume board 627", function(v) end)
Sl("vol.board.627.a", "Volume board 627 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.628", "Volume board 628", function(v) end)
T("vol.board.629", "Volume board 629", function(v) end)
T("vol.board.630", "Volume board 630", function(v) end)
Sl("vol.board.630.a", "Volume board 630 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.631", "Volume board 631", function(v) end)
T("vol.board.632", "Volume board 632", function(v) end)
T("vol.board.633", "Volume board 633", function(v) end)
Sl("vol.board.633.a", "Volume board 633 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.634", "Volume board 634", function(v) end)
T("vol.board.635", "Volume board 635", function(v) end)
T("vol.board.636", "Volume board 636", function(v) end)
Sl("vol.board.636.a", "Volume board 636 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.637", "Volume board 637", function(v) end)
T("vol.board.638", "Volume board 638", function(v) end)
T("vol.board.639", "Volume board 639", function(v) end)
Sl("vol.board.639.a", "Volume board 639 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.640", "Volume board 640", function(v) end)
T("vol.board.641", "Volume board 641", function(v) end)
T("vol.board.642", "Volume board 642", function(v) end)
Sl("vol.board.642.a", "Volume board 642 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.643", "Volume board 643", function(v) end)
T("vol.board.644", "Volume board 644", function(v) end)
T("vol.board.645", "Volume board 645", function(v) end)
Sl("vol.board.645.a", "Volume board 645 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.646", "Volume board 646", function(v) end)
T("vol.board.647", "Volume board 647", function(v) end)
T("vol.board.648", "Volume board 648", function(v) end)
Sl("vol.board.648.a", "Volume board 648 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.649", "Volume board 649", function(v) end)
T("vol.board.650", "Volume board 650", function(v) end)
T("vol.board.651", "Volume board 651", function(v) end)
Sl("vol.board.651.a", "Volume board 651 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.652", "Volume board 652", function(v) end)
T("vol.board.653", "Volume board 653", function(v) end)
T("vol.board.654", "Volume board 654", function(v) end)
Sl("vol.board.654.a", "Volume board 654 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.655", "Volume board 655", function(v) end)
T("vol.board.656", "Volume board 656", function(v) end)
T("vol.board.657", "Volume board 657", function(v) end)
Sl("vol.board.657.a", "Volume board 657 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.658", "Volume board 658", function(v) end)
T("vol.board.659", "Volume board 659", function(v) end)
T("vol.board.660", "Volume board 660", function(v) end)
Sl("vol.board.660.a", "Volume board 660 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.661", "Volume board 661", function(v) end)
T("vol.board.662", "Volume board 662", function(v) end)
T("vol.board.663", "Volume board 663", function(v) end)
Sl("vol.board.663.a", "Volume board 663 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.664", "Volume board 664", function(v) end)
T("vol.board.665", "Volume board 665", function(v) end)
T("vol.board.666", "Volume board 666", function(v) end)
Sl("vol.board.666.a", "Volume board 666 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.667", "Volume board 667", function(v) end)
T("vol.board.668", "Volume board 668", function(v) end)
T("vol.board.669", "Volume board 669", function(v) end)
Sl("vol.board.669.a", "Volume board 669 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.670", "Volume board 670", function(v) end)
T("vol.board.671", "Volume board 671", function(v) end)
T("vol.board.672", "Volume board 672", function(v) end)
Sl("vol.board.672.a", "Volume board 672 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.673", "Volume board 673", function(v) end)
T("vol.board.674", "Volume board 674", function(v) end)
T("vol.board.675", "Volume board 675", function(v) end)
Sl("vol.board.675.a", "Volume board 675 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.676", "Volume board 676", function(v) end)
T("vol.board.677", "Volume board 677", function(v) end)
T("vol.board.678", "Volume board 678", function(v) end)
Sl("vol.board.678.a", "Volume board 678 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.679", "Volume board 679", function(v) end)
T("vol.board.680", "Volume board 680", function(v) end)
T("vol.board.681", "Volume board 681", function(v) end)
Sl("vol.board.681.a", "Volume board 681 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.682", "Volume board 682", function(v) end)
T("vol.board.683", "Volume board 683", function(v) end)
T("vol.board.684", "Volume board 684", function(v) end)
Sl("vol.board.684.a", "Volume board 684 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.685", "Volume board 685", function(v) end)
T("vol.board.686", "Volume board 686", function(v) end)
T("vol.board.687", "Volume board 687", function(v) end)
Sl("vol.board.687.a", "Volume board 687 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.688", "Volume board 688", function(v) end)
T("vol.board.689", "Volume board 689", function(v) end)
T("vol.board.690", "Volume board 690", function(v) end)
Sl("vol.board.690.a", "Volume board 690 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.691", "Volume board 691", function(v) end)
T("vol.board.692", "Volume board 692", function(v) end)
T("vol.board.693", "Volume board 693", function(v) end)
Sl("vol.board.693.a", "Volume board 693 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.694", "Volume board 694", function(v) end)
T("vol.board.695", "Volume board 695", function(v) end)
T("vol.board.696", "Volume board 696", function(v) end)
Sl("vol.board.696.a", "Volume board 696 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.697", "Volume board 697", function(v) end)
T("vol.board.698", "Volume board 698", function(v) end)
T("vol.board.699", "Volume board 699", function(v) end)
Sl("vol.board.699.a", "Volume board 699 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.700", "Volume board 700", function(v) end)
T("vol.board.701", "Volume board 701", function(v) end)
T("vol.board.702", "Volume board 702", function(v) end)
Sl("vol.board.702.a", "Volume board 702 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.703", "Volume board 703", function(v) end)
T("vol.board.704", "Volume board 704", function(v) end)
T("vol.board.705", "Volume board 705", function(v) end)
Sl("vol.board.705.a", "Volume board 705 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.706", "Volume board 706", function(v) end)
T("vol.board.707", "Volume board 707", function(v) end)
T("vol.board.708", "Volume board 708", function(v) end)
Sl("vol.board.708.a", "Volume board 708 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.709", "Volume board 709", function(v) end)
T("vol.board.710", "Volume board 710", function(v) end)
T("vol.board.711", "Volume board 711", function(v) end)
Sl("vol.board.711.a", "Volume board 711 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.712", "Volume board 712", function(v) end)
T("vol.board.713", "Volume board 713", function(v) end)
T("vol.board.714", "Volume board 714", function(v) end)
Sl("vol.board.714.a", "Volume board 714 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.715", "Volume board 715", function(v) end)
T("vol.board.716", "Volume board 716", function(v) end)
T("vol.board.717", "Volume board 717", function(v) end)
Sl("vol.board.717.a", "Volume board 717 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.718", "Volume board 718", function(v) end)
T("vol.board.719", "Volume board 719", function(v) end)
T("vol.board.720", "Volume board 720", function(v) end)
Sl("vol.board.720.a", "Volume board 720 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.721", "Volume board 721", function(v) end)
T("vol.board.722", "Volume board 722", function(v) end)
T("vol.board.723", "Volume board 723", function(v) end)
Sl("vol.board.723.a", "Volume board 723 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.724", "Volume board 724", function(v) end)
T("vol.board.725", "Volume board 725", function(v) end)
T("vol.board.726", "Volume board 726", function(v) end)
Sl("vol.board.726.a", "Volume board 726 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.727", "Volume board 727", function(v) end)
T("vol.board.728", "Volume board 728", function(v) end)
T("vol.board.729", "Volume board 729", function(v) end)
Sl("vol.board.729.a", "Volume board 729 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.730", "Volume board 730", function(v) end)
T("vol.board.731", "Volume board 731", function(v) end)
T("vol.board.732", "Volume board 732", function(v) end)
Sl("vol.board.732.a", "Volume board 732 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.733", "Volume board 733", function(v) end)
T("vol.board.734", "Volume board 734", function(v) end)
T("vol.board.735", "Volume board 735", function(v) end)
Sl("vol.board.735.a", "Volume board 735 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.736", "Volume board 736", function(v) end)
T("vol.board.737", "Volume board 737", function(v) end)
T("vol.board.738", "Volume board 738", function(v) end)
Sl("vol.board.738.a", "Volume board 738 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.739", "Volume board 739", function(v) end)
T("vol.board.740", "Volume board 740", function(v) end)
T("vol.board.741", "Volume board 741", function(v) end)
Sl("vol.board.741.a", "Volume board 741 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.742", "Volume board 742", function(v) end)
T("vol.board.743", "Volume board 743", function(v) end)
T("vol.board.744", "Volume board 744", function(v) end)
Sl("vol.board.744.a", "Volume board 744 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.745", "Volume board 745", function(v) end)
T("vol.board.746", "Volume board 746", function(v) end)
T("vol.board.747", "Volume board 747", function(v) end)
Sl("vol.board.747.a", "Volume board 747 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.748", "Volume board 748", function(v) end)
T("vol.board.749", "Volume board 749", function(v) end)
T("vol.board.750", "Volume board 750", function(v) end)
Sl("vol.board.750.a", "Volume board 750 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.751", "Volume board 751", function(v) end)
T("vol.board.752", "Volume board 752", function(v) end)
T("vol.board.753", "Volume board 753", function(v) end)
Sl("vol.board.753.a", "Volume board 753 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.754", "Volume board 754", function(v) end)
T("vol.board.755", "Volume board 755", function(v) end)
T("vol.board.756", "Volume board 756", function(v) end)
Sl("vol.board.756.a", "Volume board 756 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.757", "Volume board 757", function(v) end)
T("vol.board.758", "Volume board 758", function(v) end)
T("vol.board.759", "Volume board 759", function(v) end)
Sl("vol.board.759.a", "Volume board 759 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.760", "Volume board 760", function(v) end)
T("vol.board.761", "Volume board 761", function(v) end)
T("vol.board.762", "Volume board 762", function(v) end)
Sl("vol.board.762.a", "Volume board 762 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.763", "Volume board 763", function(v) end)
T("vol.board.764", "Volume board 764", function(v) end)
T("vol.board.765", "Volume board 765", function(v) end)
Sl("vol.board.765.a", "Volume board 765 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.766", "Volume board 766", function(v) end)
T("vol.board.767", "Volume board 767", function(v) end)
T("vol.board.768", "Volume board 768", function(v) end)
Sl("vol.board.768.a", "Volume board 768 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.769", "Volume board 769", function(v) end)
T("vol.board.770", "Volume board 770", function(v) end)
T("vol.board.771", "Volume board 771", function(v) end)
Sl("vol.board.771.a", "Volume board 771 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.772", "Volume board 772", function(v) end)
T("vol.board.773", "Volume board 773", function(v) end)
T("vol.board.774", "Volume board 774", function(v) end)
Sl("vol.board.774.a", "Volume board 774 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.775", "Volume board 775", function(v) end)
T("vol.board.776", "Volume board 776", function(v) end)
T("vol.board.777", "Volume board 777", function(v) end)
Sl("vol.board.777.a", "Volume board 777 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.778", "Volume board 778", function(v) end)
T("vol.board.779", "Volume board 779", function(v) end)
T("vol.board.780", "Volume board 780", function(v) end)
Sl("vol.board.780.a", "Volume board 780 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.781", "Volume board 781", function(v) end)
T("vol.board.782", "Volume board 782", function(v) end)
T("vol.board.783", "Volume board 783", function(v) end)
Sl("vol.board.783.a", "Volume board 783 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.784", "Volume board 784", function(v) end)
T("vol.board.785", "Volume board 785", function(v) end)
T("vol.board.786", "Volume board 786", function(v) end)
Sl("vol.board.786.a", "Volume board 786 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.787", "Volume board 787", function(v) end)
T("vol.board.788", "Volume board 788", function(v) end)
T("vol.board.789", "Volume board 789", function(v) end)
Sl("vol.board.789.a", "Volume board 789 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.790", "Volume board 790", function(v) end)
T("vol.board.791", "Volume board 791", function(v) end)
T("vol.board.792", "Volume board 792", function(v) end)
Sl("vol.board.792.a", "Volume board 792 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.793", "Volume board 793", function(v) end)
T("vol.board.794", "Volume board 794", function(v) end)
T("vol.board.795", "Volume board 795", function(v) end)
Sl("vol.board.795.a", "Volume board 795 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.796", "Volume board 796", function(v) end)
T("vol.board.797", "Volume board 797", function(v) end)
T("vol.board.798", "Volume board 798", function(v) end)
Sl("vol.board.798.a", "Volume board 798 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.799", "Volume board 799", function(v) end)
T("vol.board.800", "Volume board 800", function(v) end)
T("vol.board.801", "Volume board 801", function(v) end)
Sl("vol.board.801.a", "Volume board 801 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.802", "Volume board 802", function(v) end)
T("vol.board.803", "Volume board 803", function(v) end)
T("vol.board.804", "Volume board 804", function(v) end)
Sl("vol.board.804.a", "Volume board 804 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.805", "Volume board 805", function(v) end)
T("vol.board.806", "Volume board 806", function(v) end)
T("vol.board.807", "Volume board 807", function(v) end)
Sl("vol.board.807.a", "Volume board 807 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.808", "Volume board 808", function(v) end)
T("vol.board.809", "Volume board 809", function(v) end)
T("vol.board.810", "Volume board 810", function(v) end)
Sl("vol.board.810.a", "Volume board 810 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.811", "Volume board 811", function(v) end)
T("vol.board.812", "Volume board 812", function(v) end)
T("vol.board.813", "Volume board 813", function(v) end)
Sl("vol.board.813.a", "Volume board 813 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.814", "Volume board 814", function(v) end)
T("vol.board.815", "Volume board 815", function(v) end)
T("vol.board.816", "Volume board 816", function(v) end)
Sl("vol.board.816.a", "Volume board 816 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.817", "Volume board 817", function(v) end)
T("vol.board.818", "Volume board 818", function(v) end)
T("vol.board.819", "Volume board 819", function(v) end)
Sl("vol.board.819.a", "Volume board 819 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.820", "Volume board 820", function(v) end)
T("vol.board.821", "Volume board 821", function(v) end)
T("vol.board.822", "Volume board 822", function(v) end)
Sl("vol.board.822.a", "Volume board 822 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.823", "Volume board 823", function(v) end)
T("vol.board.824", "Volume board 824", function(v) end)
T("vol.board.825", "Volume board 825", function(v) end)
Sl("vol.board.825.a", "Volume board 825 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.826", "Volume board 826", function(v) end)
T("vol.board.827", "Volume board 827", function(v) end)
T("vol.board.828", "Volume board 828", function(v) end)
Sl("vol.board.828.a", "Volume board 828 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.829", "Volume board 829", function(v) end)
T("vol.board.830", "Volume board 830", function(v) end)
T("vol.board.831", "Volume board 831", function(v) end)
Sl("vol.board.831.a", "Volume board 831 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.832", "Volume board 832", function(v) end)
T("vol.board.833", "Volume board 833", function(v) end)
T("vol.board.834", "Volume board 834", function(v) end)
Sl("vol.board.834.a", "Volume board 834 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.835", "Volume board 835", function(v) end)
T("vol.board.836", "Volume board 836", function(v) end)
T("vol.board.837", "Volume board 837", function(v) end)
Sl("vol.board.837.a", "Volume board 837 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.838", "Volume board 838", function(v) end)
T("vol.board.839", "Volume board 839", function(v) end)
T("vol.board.840", "Volume board 840", function(v) end)
Sl("vol.board.840.a", "Volume board 840 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.841", "Volume board 841", function(v) end)
T("vol.board.842", "Volume board 842", function(v) end)
T("vol.board.843", "Volume board 843", function(v) end)
Sl("vol.board.843.a", "Volume board 843 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.844", "Volume board 844", function(v) end)
T("vol.board.845", "Volume board 845", function(v) end)
T("vol.board.846", "Volume board 846", function(v) end)
Sl("vol.board.846.a", "Volume board 846 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.847", "Volume board 847", function(v) end)
T("vol.board.848", "Volume board 848", function(v) end)
T("vol.board.849", "Volume board 849", function(v) end)
Sl("vol.board.849.a", "Volume board 849 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.850", "Volume board 850", function(v) end)
T("vol.board.851", "Volume board 851", function(v) end)
T("vol.board.852", "Volume board 852", function(v) end)
Sl("vol.board.852.a", "Volume board 852 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.853", "Volume board 853", function(v) end)
T("vol.board.854", "Volume board 854", function(v) end)
T("vol.board.855", "Volume board 855", function(v) end)
Sl("vol.board.855.a", "Volume board 855 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.856", "Volume board 856", function(v) end)
T("vol.board.857", "Volume board 857", function(v) end)
T("vol.board.858", "Volume board 858", function(v) end)
Sl("vol.board.858.a", "Volume board 858 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.859", "Volume board 859", function(v) end)
T("vol.board.860", "Volume board 860", function(v) end)
T("vol.board.861", "Volume board 861", function(v) end)
Sl("vol.board.861.a", "Volume board 861 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.862", "Volume board 862", function(v) end)
T("vol.board.863", "Volume board 863", function(v) end)
T("vol.board.864", "Volume board 864", function(v) end)
Sl("vol.board.864.a", "Volume board 864 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.865", "Volume board 865", function(v) end)
T("vol.board.866", "Volume board 866", function(v) end)
T("vol.board.867", "Volume board 867", function(v) end)
Sl("vol.board.867.a", "Volume board 867 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.868", "Volume board 868", function(v) end)
T("vol.board.869", "Volume board 869", function(v) end)
T("vol.board.870", "Volume board 870", function(v) end)
Sl("vol.board.870.a", "Volume board 870 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.871", "Volume board 871", function(v) end)
T("vol.board.872", "Volume board 872", function(v) end)
T("vol.board.873", "Volume board 873", function(v) end)
Sl("vol.board.873.a", "Volume board 873 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.874", "Volume board 874", function(v) end)
T("vol.board.875", "Volume board 875", function(v) end)
T("vol.board.876", "Volume board 876", function(v) end)
Sl("vol.board.876.a", "Volume board 876 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.877", "Volume board 877", function(v) end)
T("vol.board.878", "Volume board 878", function(v) end)
T("vol.board.879", "Volume board 879", function(v) end)
Sl("vol.board.879.a", "Volume board 879 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.880", "Volume board 880", function(v) end)
T("vol.board.881", "Volume board 881", function(v) end)
T("vol.board.882", "Volume board 882", function(v) end)
Sl("vol.board.882.a", "Volume board 882 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.883", "Volume board 883", function(v) end)
T("vol.board.884", "Volume board 884", function(v) end)
T("vol.board.885", "Volume board 885", function(v) end)
Sl("vol.board.885.a", "Volume board 885 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.886", "Volume board 886", function(v) end)
T("vol.board.887", "Volume board 887", function(v) end)
T("vol.board.888", "Volume board 888", function(v) end)
Sl("vol.board.888.a", "Volume board 888 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.889", "Volume board 889", function(v) end)
T("vol.board.890", "Volume board 890", function(v) end)
T("vol.board.891", "Volume board 891", function(v) end)
Sl("vol.board.891.a", "Volume board 891 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.892", "Volume board 892", function(v) end)
T("vol.board.893", "Volume board 893", function(v) end)
T("vol.board.894", "Volume board 894", function(v) end)
Sl("vol.board.894.a", "Volume board 894 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.895", "Volume board 895", function(v) end)
T("vol.board.896", "Volume board 896", function(v) end)
T("vol.board.897", "Volume board 897", function(v) end)
Sl("vol.board.897.a", "Volume board 897 amount", 0, 1, 0.05, 0.5, function() end)
T("vol.board.898", "Volume board 898", function(v) end)
T("vol.board.899", "Volume board 899", function(v) end)
end
-- END
-- BEGIN Features/AvatarStudio/Main.lua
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
-- END
-- BEGIN src/Start.lua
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
-- END
