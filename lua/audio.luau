--!strict
-- Object-style wrapper over the native `audio.*` API.
--
--   local Audio = require("@engine/audio")
--   local jump = Audio.load("sfx/jump.wav")        -- .wav or .ogg from game/, cached
--   jump:play({ volume = 0.8, pitch = 1 + math.random() * 0.2 })
--
--   Audio.play_music("music/theme.ogg", { fade = 1.5 })   -- loops, crossfades
--   Audio.set_volume("music", 0.5)                         -- buses: sfx music voice ui
--
-- Music is decoded fully into memory (16-bit): fine for short loops, heavy for
-- long tracks. With no sound device everything still runs, silently.

local Audio = {}

local Sound = {}
Sound.__index = Sound
local Voice = {}
Voice.__index = Voice

export type PlayOptions = { volume: number?, pan: number?, pitch: number?, loop: boolean?, bus: string? }
export type Sound = typeof(setmetatable({} :: { _id: number, path: string, duration: number }, Sound))
export type Voice = typeof(setmetatable({} :: { _id: number }, Voice))

function Audio.load(path: string): Sound
	local id: number = audio.load(path)
	return setmetatable({ _id = id, path = path, duration = audio.duration(id) }, Sound)
end

function Sound.play(self: Sound, opts: PlayOptions?): Voice
	return setmetatable({ _id = audio.play(self._id, opts) :: number }, Voice)
end

function Voice.stop(self: Voice)
	audio.stop(self._id)
end

function Voice.pause(self: Voice)
	audio.pause(self._id, true)
end

function Voice.resume(self: Voice)
	audio.pause(self._id, false)
end

function Voice.is_playing(self: Voice): boolean
	return audio.is_playing(self._id)
end

-- Any of volume, pan, pitch, loop.
function Voice.set(self: Voice, opts: PlayOptions)
	audio.set(self._id, opts)
end

function Voice.fade_to(self: Voice, volume: number, seconds: number)
	audio.fade(self._id, volume, seconds, false)
end

-- Fades to silence, then stops the voice.
function Voice.fade_out(self: Voice, seconds: number)
	audio.fade(self._id, 0, seconds, true)
end

function Audio.stop_all(bus: string?)
	audio.stop_all(bus)
end

-- nil bus = master volume.
function Audio.set_volume(bus: string?, volume: number)
	audio.set_volume(bus, volume)
end

function Audio.get_volume(bus: string?): number
	return audio.get_volume(bus)
end

function Audio.available(): boolean
	return audio.available()
end

-- ---- music -----------------------------------------------------------------

local current_music: Voice? = nil
local current_path: string? = nil

export type MusicOptions = { volume: number?, fade: number?, loop: boolean? }

-- Starts a looping track on the "music" bus; the previous track fades out.
-- Playing the track that is already playing does nothing.
function Audio.play_music(path: string, opts: MusicOptions?): Voice?
	local o: MusicOptions = opts or {}
	local fade = o.fade or 0.5
	if current_music ~= nil and current_path == path and current_music:is_playing() then
		return current_music
	end
	if current_music ~= nil then
		current_music:fade_out(fade)
	end
	local volume = o.volume or 1
	local voice = Audio.load(path):play({
		bus = "music",
		loop = if o.loop == nil then true else o.loop,
		volume = if fade > 0 then 0 else volume,
	})
	if fade > 0 then
		voice:fade_to(volume, fade)
	end
	current_music, current_path = voice, path
	return voice
end

function Audio.stop_music(fade: number?)
	if current_music ~= nil then
		if fade ~= nil and fade > 0 then
			current_music:fade_out(fade)
		else
			current_music:stop()
		end
	end
	current_music, current_path = nil, nil
end

return Audio
