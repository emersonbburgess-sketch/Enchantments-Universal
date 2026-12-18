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
