--[[
	Visual Enhancer — GitHub loader
	==========================================================================
	Usage (executor / loadstring):

	  loadstring(game:HttpGet("https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/loader.lua"))()

	Edit BASE below to your repo's raw root (must end with /).
	Files are fetched and concatenated into ONE chunk so Core locals stay visible
	to feature packs (fast sequential download, single compile).
]]

local BASE = "https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/"

local FILES = {
	"src/Core.lua",
	"features/01_WeatherRealism.lua",
	"features/02_VisualPlus.lua",
	"features/03_CharacterPlus.lua",
	"features/04_ToolsPlus.lua",
	"features/05_BulkKits.lua",
	"features/06_ExpandedLibrary.lua",
	"features/07_MusicNote.lua",
	"features/08_WorldPlus.lua",
	"features/09_HudPlus.lua",
	"features/10_StudioBoards.lua",
	"features/11_MotionJuice.lua",
	"features/12_VolumeBoard.lua",
	"src/Start.lua",
}

local function httpGet(url)
	local ok, res = pcall(function()
		if game and game.HttpGet then
			return game:HttpGet(url, true)
		end
		return game:GetService("HttpService"):GetAsync(url)
	end)
	if ok and type(res) == "string" and #res > 0 then
		return res
	end
	-- executor fallbacks
	ok, res = pcall(function()
		return game:HttpGetAsync(url)
	end)
	if ok and type(res) == "string" then return res end
	error("Failed to download: " .. url .. " — " .. tostring(res))
end

local parts = {}
for _, path in ipairs(FILES) do
	local url = BASE .. path
	local body = httpGet(url)
	table.insert(parts, "-- BEGIN " .. path .. "\n" .. body .. "\n-- END " .. path .. "\n")
end

local src = table.concat(parts, "\n")
local fn, err = loadstring(src)
if not fn then
	error("Visual Enhancer compile error: " .. tostring(err))
end
fn()
