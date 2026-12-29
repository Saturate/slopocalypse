class_name SoundBank
extends RefCounted
## Every sound in the game. A recording wins when there is one: `<id>.ogg` in `SOUNDS_DIR`,
## or several takes `<id>_1.ogg`, `<id>_2.ogg`, ... picked at random per play. Without one
## the sound is synthesised once at runtime from noise and tones, a short mono 16-bit
## AudioStreamWAV cached by name, so recordings can land one sound at a time.

const RATE := 44100
## Recorded sounds; see its README for naming and licences.
const SOUNDS_DIR := "res://modules/audio/sounds"
## Sounds that play as loops; a recording of one is set to loop as well.
const LOOPED: Array[String] = ["wind", "rotor", "crickets", "rain"]
## The wind loop is long so nobody hears it repeat.
const WIND_SECONDS := 24.0
const RAIN_SECONDS := 7.0
## Different bird songs, asked for as "bird0", "bird1", ...
const BIRD_VARIANTS := 4
## Surface sounds by material family (see `audio.json` `surface_families`): a hit is
## "hit_<family>", a piece breaking "break_<family>".
const SURFACE_FAMILIES: Array[String] = ["wood", "metal", "glass", "glass_small", "brick", "concrete"]

static var _cache: Dictionary[String, AudioStreamWAV] = {}
## Recorded takes by sound id (each an Array[AudioStream]), found once per folder list.
static var _takes: Dictionary = {}
static var _scanned := false
static var _dirs := PackedStringArray()
static var _dirs_set := false
static var _take_name: RegEx


## A recording of `sound` (a random take) when there is one, otherwise the generated sound.
static func get_sound(sound: String) -> AudioStream:
	var recorded := takes(sound)
	if not recorded.is_empty():
		return recorded.pick_random()
	return generated(sound)


## The recorded takes of `sound`, empty when it has none.
static func takes(sound: String) -> Array[AudioStream]:
	find_recordings()
	if not _takes.has(sound):
		return []
	return _takes[sound]


## Where recordings are looked for: the built-in folder, then its copy under the `tweaks/`
## folder beside an exported game, whose takes replace the built-in ones for that sound.
static func default_dirs() -> PackedStringArray:
	var dirs := PackedStringArray([SOUNDS_DIR])
	if not Data.tweaks_root.is_empty():
		dirs.append(Data.tweaks_root.path_join(SOUNDS_DIR.trim_prefix("res://")))
	return dirs


## Look for recordings in `dirs` instead, in order: a later folder's takes of a sound replace
## an earlier one's. Takes effect on the next lookup.
static func use_recordings(dirs: PackedStringArray) -> void:
	_dirs = dirs
	_dirs_set = true
	_scanned = false
	_takes.clear()


## Finds and loads the recordings now if that hasn't happened yet, so the first play of a
## sound doesn't wait on the disk.
static func find_recordings() -> void:
	if not _scanned:
		_scan()


## The sound id a recording's file name is for: "rifle.ogg" and "rifle_2.ogg" are both
## "rifle"; "" for anything that isn't an .ogg.
static func take_id(file: String) -> String:
	if file.get_extension().to_lower() != "ogg":
		return ""
	if _take_name == null:
		_take_name = RegEx.create_from_string("^(.+)_\\d+$")
	var base := file.get_basename()
	var m := _take_name.search(base)
	return m.get_string(1) if m != null else base


## Every recording is found and loaded once, before the first sound plays, so a play never
## touches the disk.
static func _scan() -> void:
	_scanned = true
	_takes.clear()
	if not _dirs_set:
		_dirs = default_dirs()
	for dir in _dirs:
		var found: Dictionary = {}
		var files := _list(dir)
		files.sort()
		for file in files:
			var id := take_id(file)
			if id.is_empty():
				continue
			var stream := _load_take(dir.path_join(file), id)
			if stream == null:
				continue
			var list: Array[AudioStream] = []
			if found.has(id):
				list = found[id]
			list.append(stream)
			found[id] = list
		for id: String in found:
			if _takes.has(id):
				Log.info(&"audio", "%s: takes from %s replace the built-in ones" % [id, dir])
			_takes[id] = found[id]


## File names in `dir`. In an exported game a res:// folder holds only the `.import` stubs
## of recordings (the audio itself is remapped into `.godot/imported`), so res:// folders
## are listed through the resource loader, which reports them under their own names.
static func _list(dir: String) -> PackedStringArray:
	if dir.begins_with("res://"):
		return ResourceLoader.list_directory(dir)
	return DirAccess.get_files_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray()


## A res:// recording is an imported resource (ResourceLoader, never FileAccess on the raw
## path, which an export doesn't ship); anything else (tweaks, tests) is a raw .ogg file.
static func _load_take(path: String, id: String) -> AudioStream:
	var stream: AudioStream = null
	if path.begins_with("res://"):
		if ResourceLoader.exists(path, "AudioStream"):
			stream = ResourceLoader.load(path, "AudioStream") as AudioStream
	else:
		stream = AudioStreamOggVorbis.load_from_file(path)
	if stream == null:
		Log.error(&"audio", "%s: not imported yet, or not a playable Ogg Vorbis file" % path)
		return null
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = id in LOOPED
	return stream


## The sound made in code, whether or not a recording exists.
static func generated(sound: String) -> AudioStreamWAV:
	if _cache.has(sound):
		return _cache[sound]
	var samples := PackedFloat32Array()
	var looped := false
	match sound:
		"rifle": samples = _shot(0.42, 70.0, 1.0, 9000.0, 1)
		"pistol": samples = _shot(0.3, 110.0, 0.8, 7000.0, 2)
		"bolt_rifle": samples = _shot(0.75, 52.0, 1.25, 11000.0, 6)
		"bolt_cycle": samples = _bolt_cycle()
		"suppressed": samples = _shot(0.16, 140.0, 0.35, 1800.0, 3)
		"impact": samples = _thud(0.09, 900.0, 4)
		"hit": samples = _tick()
		"explosion": samples = _boom()
		"footstep": samples = _thud(0.07, 500.0, 5)
		"reload": samples = _clicks()
		"pickup": samples = _blip()
		"hurt": samples = _hurt()
		"hit_wood": samples = _knock()
		"hit_metal": samples = _ping()
		"hit_glass", "hit_glass_small": samples = _tink()
		"hit_brick": samples = _chip(4200.0, 160.0, 11)
		"hit_concrete": samples = _chip(2200.0, 110.0, 12)
		"break_wood": samples = _splinter()
		"break_metal": samples = _crunch()
		"break_glass": samples = _shatter(9, 0.7, 1.0, 21)
		"break_glass_small": samples = _shatter(28, 0.55, 1.6, 22)
		"break_brick": samples = _crumble(900.0, 0.8, 31)
		"break_concrete": samples = _crumble(520.0, 1.0, 32)
		"collapse": samples = _collapse()
		"creak": samples = _creak()
		"thunder_near": samples = _thunder(5.5, 1.0, 71)
		"thunder_far": samples = _thunder(8.0, 0.0, 72)
		"launch": samples = _launch()
		"dive": samples = _dive()
		"crack": samples = _crack()
		"flutter": samples = _flutter()
		"wind":
			samples = _wind()
			looped = true
		"rotor":
			samples = _rotor()
			looped = true
		"rain":
			samples = _rain()
			looped = true
		"crickets":
			samples = _crickets()
			looped = true
		_:
			if sound.begins_with("bird"):
				samples = _bird(int(sound.trim_prefix("bird")))
	if samples.is_empty():
		return null
	var stream := _to_wav(samples, looped)
	_cache[sound] = stream
	return stream


## A gunshot: a sharp noise crack that dies fast, a low thump under it, and a tail.
## `body_hz` is the thump's pitch, `bright_hz` how much of the crack gets through.
static func _shot(seconds: float, body_hz: float, crack: float, bright_hz: float, seed: int) -> PackedFloat32Array:
	var rng := _rng(seed)
	var out := PackedFloat32Array()
	var lp := 0.0
	var a := _one_pole(bright_hz)
	for i in int(seconds * RATE):
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp += (noise - lp) * a
		var crack_env := exp(-t * 55.0) * crack
		var tail_env := exp(-t * 9.0) * 0.35
		var thump := sin(TAU * body_hz * t * (1.0 - t)) * exp(-t * 24.0) * 0.9
		out.append(clampf(lp * (crack_env + tail_env) * 1.6 + thump, -1.0, 1.0))
	return out


## A short muffled knock: impacts, footsteps.
static func _thud(seconds: float, bright_hz: float, seed: int) -> PackedFloat32Array:
	var rng := _rng(seed)
	var out := PackedFloat32Array()
	var lp := 0.0
	var a := _one_pole(bright_hz)
	for i in int(seconds * RATE):
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		out.append(lp * exp(-t * 45.0) * 1.8 + sin(TAU * 90.0 * t) * exp(-t * 60.0) * 0.4)
	return out


## A round into a plank: a short bright tap over a hollow body that rings for a moment.
static func _knock() -> PackedFloat32Array:
	var rng := _rng(13)
	var out := PackedFloat32Array()
	var lp := 0.0
	var a := _one_pole(2600.0)
	for i in int(0.16 * RATE):
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		var body := sin(TAU * 185.0 * t) * 0.55 + sin(TAU * 420.0 * t) * 0.3
		out.append(clampf(lp * exp(-t * 90.0) * 1.4 + body * exp(-t * 38.0), -1.0, 1.0))
	return out


## A round into sheet metal: a click, then out-of-tune partials that ring on.
static func _ping() -> PackedFloat32Array:
	var rng := _rng(14)
	var out := PackedFloat32Array()
	var partials := [[1180.0, 9.0, 0.45], [2730.0, 13.0, 0.3], [4120.0, 18.0, 0.2], [5960.0, 26.0, 0.12]]
	for i in int(0.55 * RATE):
		var t := float(i) / RATE
		var v := rng.randf_range(-1.0, 1.0) * exp(-t * 160.0) * 0.7
		for p: Array in partials:
			v += sin(TAU * float(p[0]) * t) * exp(-t * float(p[1])) * float(p[2])
		out.append(clampf(v, -1.0, 1.0))
	return out


## A round into glass: a tiny click and a high, glassy ring.
static func _tink() -> PackedFloat32Array:
	var rng := _rng(15)
	var out := PackedFloat32Array()
	for i in int(0.22 * RATE):
		var t := float(i) / RATE
		var v := rng.randf_range(-1.0, 1.0) * exp(-t * 300.0) * 0.5
		v += sin(TAU * 3350.0 * t) * exp(-t * 28.0) * 0.4 + sin(TAU * 5180.0 * t) * exp(-t * 36.0) * 0.25 + sin(TAU * 7420.0 * t) * exp(-t * 50.0) * 0.15
		out.append(clampf(v, -1.0, 1.0))
	return out


## A round off masonry: a dry crack (`bright_hz`: brick brighter than concrete) and a low
## knock under it.
static func _chip(bright_hz: float, body_hz: float, seed: int) -> PackedFloat32Array:
	var rng := _rng(seed)
	var out := PackedFloat32Array()
	var lp := 0.0
	var a := _one_pole(bright_hz)
	for i in int(0.13 * RATE):
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		out.append(clampf(lp * exp(-t * 75.0) * 2.0 + sin(TAU * body_hz * t) * exp(-t * 55.0) * 0.45, -1.0, 1.0))
	return out


## A plank wall giving way: a run of cracks of different sizes and a low groan.
static func _splinter() -> PackedFloat32Array:
	var rng := _rng(23)
	var out := PackedFloat32Array()
	out.resize(int(0.65 * RATE))
	for k in 9:
		_noise_burst(out, rng.randf_range(0.0, 0.4), rng.randf_range(0.03, 0.09), rng.randf_range(1500.0, 4500.0), rng.randf_range(0.4, 1.0), 40 + k)
	for i in out.size():
		var t := float(i) / RATE
		out[i] = clampf(out[i] + sin(TAU * (95.0 - t * 30.0) * t) * exp(-t * 6.0) * 0.3, -1.0, 1.0)
	return out


## Sheet metal tearing: a grinding crunch and a few clanks.
static func _crunch() -> PackedFloat32Array:
	var rng := _rng(24)
	var out := PackedFloat32Array()
	out.resize(int(0.7 * RATE))
	_noise_burst(out, 0.0, 0.45, 2400.0, 0.9, 50)
	for k in 4:
		var at := rng.randf_range(0.0, 0.35)
		var hz := rng.randf_range(700.0, 1900.0)
		for i in range(int(at * RATE), out.size()):
			var t := float(i) / RATE - at
			out[i] += sin(TAU * hz * t) * exp(-t * 14.0) * 0.25 + sin(TAU * hz * 2.31 * t) * exp(-t * 20.0) * 0.12
	for i in out.size():
		out[i] = clampf(out[i], -1.0, 1.0)
	return out


## A pane going: `count` pieces ringing out at random over the first part of `seconds`, plus
## a hiss; `bright` pitches the pieces up (small tempered cubes are many and high).
static func _shatter(count: int, seconds: float, bright: float, seed: int) -> PackedFloat32Array:
	var rng := _rng(seed)
	var out := PackedFloat32Array()
	out.resize(int(seconds * RATE))
	_noise_burst(out, 0.0, 0.25, 6000.0, 0.6, seed + 100)
	for k in count:
		var at := rng.randf_range(0.0, seconds * 0.6)
		var hz := rng.randf_range(2500.0, 6500.0) * bright
		var gain := rng.randf_range(0.15, 0.4) * (1.0 - at / seconds)
		for i in range(int(at * RATE), mini(out.size(), int((at + 0.15) * RATE))):
			var t := float(i) / RATE - at
			out[i] += sin(TAU * hz * t) * exp(-t * 40.0) * gain
	for i in out.size():
		out[i] = clampf(out[i], -1.0, 1.0)
	return out


## Masonry crumbling: low, rough noise in many small bursts over `seconds`; `bright_hz` is
## how gritty (brick grittier than concrete).
static func _crumble(bright_hz: float, seconds: float, seed: int) -> PackedFloat32Array:
	var rng := _rng(seed)
	var out := PackedFloat32Array()
	out.resize(int(seconds * RATE))
	_noise_burst(out, 0.0, seconds * 0.8, bright_hz * 0.5, 0.7, seed + 100)
	for k in 14:
		_noise_burst(out, rng.randf_range(0.0, seconds * 0.7), rng.randf_range(0.02, 0.07), bright_hz * rng.randf_range(1.0, 3.0), rng.randf_range(0.3, 0.8), seed + k)
	for i in out.size():
		out[i] = clampf(out[i], -1.0, 1.0)
	return out


## A rocket leaving its tube: a deep thump, then a hiss that rises and fades as it goes.
static func _launch() -> PackedFloat32Array:
	var rng := _rng(41)
	var out := PackedFloat32Array()
	var lp := 0.0
	for i in int(1.4 * RATE):
		var t := float(i) / RATE
		var a := _one_pole(lerpf(900.0, 3200.0, clampf(t / 0.4, 0.0, 1.0)))
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		var hiss := lp * exp(-t * 2.2) * minf(1.0, t * 12.0) * 1.4
		var thump := sin(TAU * 60.0 * t) * exp(-t * 18.0)
		out.append(clampf(hiss + thump, -1.0, 1.0))
	return out


## A building part landing: a heavy thud into a long rumble.
static func _collapse() -> PackedFloat32Array:
	var rng := _rng(33)
	var out := PackedFloat32Array()
	var lp := 0.0
	var lp2 := 0.0
	var a := _one_pole(260.0)
	for i in int(1.6 * RATE):
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		lp2 += (lp - lp2) * a
		var env := exp(-t * 2.2) * 0.8 + exp(-t * 25.0)
		out.append(clampf(lp2 * env * 5.0 + sin(TAU * 52.0 * t) * exp(-t * 9.0) * 0.8, -1.0, 1.0))
	return out


## A building giving way: a low groan that sticks and slips, with grit coming loose.
static func _creak() -> PackedFloat32Array:
	var rng := _rng(35)
	var out := PackedFloat32Array()
	var phase := 0.0
	var lp := 0.0
	var a := _one_pole(520.0)
	for i in int(1.3 * RATE):
		var t := float(i) / RATE
		phase += (58.0 + 22.0 * sin(t * 5.0) + 9.0 * sin(t * 23.0)) / RATE
		var stick := fposmod(phase, 1.0) * 2.0 - 1.0
		lp += (stick + rng.randf_range(-0.35, 0.35) - lp) * a
		var env := minf(t * 6.0, 1.0) * clampf((1.3 - t) * 3.0, 0.0, 1.0)
		out.append(clampf(lp * env * (0.55 + 0.45 * sin(t * 11.0)), -1.0, 1.0))
	for k in 6:
		_noise_burst(out, rng.randf_range(0.2, 1.1), 0.05, rng.randf_range(1200.0, 2600.0), 0.3, 350 + k)
	for i in out.size():
		out[i] = clampf(out[i], -1.0, 1.0)
	return out


## Adds a decaying burst of low-passed noise into `out`, starting `at` seconds in.
static func _noise_burst(out: PackedFloat32Array, at: float, seconds: float, bright_hz: float, gain: float, seed: int) -> void:
	var rng := _rng(seed)
	var lp := 0.0
	var a := _one_pole(bright_hz)
	var start := int(at * RATE)
	var decay := 5.0 / maxf(seconds, 0.001)
	for i in range(start, mini(out.size(), start + int(seconds * RATE))):
		var t := float(i - start) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		out[i] += lp * exp(-t * decay) * gain * 2.0


## A round going past close by: the sharp double snap of its shock wave (a jump up, a
## straight fall through to below, a jump back), then a short hiss of bright noise.
static func _crack() -> PackedFloat32Array:
	var rng := _rng(41)
	var out := PackedFloat32Array()
	var wave := 0.0012
	var lp := 0.0
	var a := _one_pole(7000.0)
	for i in int(0.09 * RATE):
		var t := float(i) / RATE
		var n_wave := 0.0
		if t < wave:
			n_wave = 0.95 * (1.0 - 2.0 * t / wave)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		var hiss := lp * exp(-t * 70.0) * 0.9
		out.append(clampf(n_wave + hiss, -1.0, 1.0))
	return out


## A flock going up: each bird's wings clap a few times hard, then beat softer as it climbs away.
static func _flutter() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(2.2 * RATE))
	var rng := _rng(83)
	for bird in 7:
		var at := rng.randf_range(0.0, 0.45)
		var beat := rng.randf_range(0.085, 0.115)
		var gain := rng.randf_range(0.35, 0.7)
		var bright := rng.randf_range(1400.0, 3200.0)
		var k := 0
		while at < 2.0:
			var fading := exp(-1.7 * k * beat)
			_noise_burst(out, at, 0.055, bright, gain * fading * (1.0 if k < 4 else 0.6), 831 + bird * 40 + k)
			at += beat * (1.0 + 0.02 * k)
			k += 1
	for i in out.size():
		out[i] = clampf(out[i], -1.0, 1.0)
	return out


## The hit marker: a bright, dry tick.
static func _tick() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in int(0.05 * RATE):
		var t := float(i) / RATE
		out.append(sin(TAU * 2600.0 * t) * exp(-t * 90.0) * 0.6 + sin(TAU * 1300.0 * t) * exp(-t * 70.0) * 0.3)
	return out


## A long low rumble with a hard start.
static func _boom() -> PackedFloat32Array:
	var rng := _rng(6)
	var out := PackedFloat32Array()
	var lp := 0.0
	var lp2 := 0.0
	var a := _one_pole(380.0)
	for i in int(1.8 * RATE):
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		lp2 += (lp - lp2) * a
		var env := exp(-t * 2.6) + exp(-t * 30.0) * 1.5
		var thump := sin(TAU * 45.0 * t) * exp(-t * 6.0)
		out.append(clampf(lp2 * env * 4.0 + thump * 0.8, -1.0, 1.0))
	return out


## Magazine out, magazine in: two clicks a beat apart.
static func _clicks() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var rng := _rng(7)
	for i in int(0.45 * RATE):
		var t := float(i) / RATE
		var v := 0.0
		for at: float in [0.0, 0.32]:
			if t >= at:
				var u := t - at
				v += rng.randf_range(-1.0, 1.0) * exp(-u * 160.0) * 0.8 + sin(TAU * 1800.0 * u) * exp(-u * 120.0) * 0.4
		out.append(clampf(v, -1.0, 1.0))
	return out


## A bolt worked by hand: a click as the handle lifts, a scrape back to a clack at the
## stop, a scrape forward to a heavier clack, and the click of the handle turning down.
static func _bolt_cycle() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var rng := _rng(8)
	# [time, loudness, ring pitch] of each metal-on-metal hit.
	var hits := [[0.0, 0.6, 2400.0], [0.23, 0.9, 1500.0], [0.36, 1.0, 1300.0], [0.5, 0.6, 2600.0]]
	var scrapes := [[0.11, 0.23], [0.27, 0.36]]
	var lp := 0.0
	var a := _one_pole(3500.0)
	for i in int(0.62 * RATE):
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp += (noise - lp) * a
		var v := 0.0
		for s: Array in scrapes:
			if t >= float(s[0]) and t < float(s[1]):
				v += lp * 0.18
		for h: Array in hits:
			if t >= float(h[0]):
				var u := t - float(h[0])
				v += (noise * exp(-u * 180.0) * 0.7 + sin(TAU * float(h[2]) * u) * exp(-u * 90.0) * 0.35) * float(h[1])
		out.append(clampf(v, -1.0, 1.0))
	return out


## Two rising notes for picking something up.
static func _blip() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in int(0.16 * RATE):
		var t := float(i) / RATE
		var hz := 880.0 if t < 0.07 else 1320.0
		out.append(sin(TAU * hz * t) * 0.35 * minf(1.0, (0.16 - t) * 30.0))
	return out


## A drone diving: a buzzing whine rising in pitch, as a warning.
static func _dive() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var phase := 0.0
	for i in int(1.4 * RATE):
		var t := float(i) / RATE
		var hz := lerpf(380.0, 1400.0, pow(t / 1.4, 1.5))
		phase += TAU * hz / RATE
		var buzz := sin(phase) + 0.4 * sin(phase * 2.0) + 0.25 * signf(sin(phase * 0.5))
		out.append(buzz * 0.35 * minf(1.0, t * 6.0))
	return out


## A drone's rotors: a buzzing tone with its harmonics, chopped by the blades, over a hiss.
## Every frequency is a whole number of cycles in the one-second loop, so it never clicks.
static func _rotor() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var rng := _rng(10)
	var lp := 0.0
	var a := _one_pole(2400.0)
	for i in RATE:
		var t := float(i) / RATE
		var tone := sin(TAU * 170.0 * t) + 0.5 * sin(TAU * 340.0 * t) + 0.25 * sin(TAU * 510.0 * t)
		var chop := 0.7 + 0.3 * sin(TAU * 34.0 * t)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		out.append((tone * 0.28 * chop + lp * 0.35) * 0.8)
	return out


## Getting hit: a dull low blow.
static func _hurt() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var rng := _rng(8)
	for i in int(0.25 * RATE):
		var t := float(i) / RATE
		out.append(sin(TAU * 70.0 * t) * exp(-t * 14.0) * 0.8 + rng.randf_range(-1.0, 1.0) * exp(-t * 40.0) * 0.2)
	return out


## Wind: dark, slowly breathing air. Brown noise through a low-pass whose cutoff rides each
## gust (calm and low, brighter as it builds), gusts that swell and settle over many seconds,
## and now and then a soft rustle of leaves, mostly in the gusts. No constant hiss.
static func _wind() -> PackedFloat32Array:
	var rng := _rng(9)
	var n := int(WIND_SECONDS * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n)
	var brown := 0.0
	var lp1 := 0.0
	var lp2 := 0.0
	var rustle := 0.0
	var rustle_lp := 0.0
	var rustle_env := 0.0
	var rustle_hp := 0.0
	for i in n:
		var t := float(i) / RATE
		# Gusts: three slow swells that don't line up, from calm (0) to a full gust (1).
		var gust := clampf(0.45 + 0.3 * sin(TAU * t / 17.0) + 0.2 * sin(TAU * t / 9.3 + 1.1) + 0.12 * sin(TAU * t / 5.1 + 2.3), 0.0, 1.0)
		var white := rng.randf_range(-1.0, 1.0)
		brown = clampf(brown + white * 0.02, -1.0, 1.0) * 0.999
		var a := _one_pole(lerpf(220.0, 650.0, gust))
		lp1 += (brown - lp1) * a
		lp2 += (lp1 - lp2) * a
		var air := lp2 * (0.35 + 0.65 * gust * gust)
		# Leaves: a rustle starts now and then, likelier in a gust, and dies away.
		if rng.randf() < 0.00004 * (0.2 + gust * 2.0):
			rustle_env = rng.randf_range(0.4, 1.0)
		rustle_env *= 0.99993
		rustle += (white - rustle) * _one_pole(2600.0)
		rustle_hp += (rustle - rustle_hp) * _one_pole(700.0)
		rustle_lp = rustle - rustle_hp
		raw[i] = air * 3.2 + rustle_lp * rustle_env * 0.18
	return _seamless(raw, int(1.5 * RATE))


## Crossfades the end of a sound into its start, so it loops without a click.
static func _seamless(raw: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var n := raw.size()
	var out := PackedFloat32Array()
	out.resize(n - fade)
	for i in n - fade:
		var v := raw[i]
		if i < fade:
			var w := float(i) / fade
			v = raw[i] * w + raw[n - fade + i] * (1.0 - w)
		out[i] = clampf(v, -1.0, 1.0)
	return out


## One songbird phrase. Each variant is its own little song: quick rising chirps, a trill,
## a falling whistle, or a two-note call. A sine whose pitch is swept and wobbled, shaped
## with short fades so nothing clicks.
static func _bird(variant: int) -> PackedFloat32Array:
	var rng := _rng(40 + variant)
	var out := PackedFloat32Array()
	match variant % BIRD_VARIANTS:
		0:
			# Rising chirps, three to five of them.
			for c in rng.randi_range(3, 5):
				_note(out, 0.07, 2600.0, 4400.0, 0.0, 0.0)
				_rest(out, rng.randf_range(0.05, 0.09))
		1:
			# A fast trill that slows and drops at the end.
			for c in 9:
				var top := 3800.0 - c * 90.0
				_note(out, 0.035 + c * 0.004, top, top - 600.0, 0.0, 0.0)
				_rest(out, 0.018 + c * 0.004)
		2:
			# A long falling whistle with a little vibrato.
			_note(out, 0.55, 3400.0, 2100.0, 18.0, 70.0)
		_:
			# Two clear notes, high then lower, sometimes repeated.
			for r in rng.randi_range(1, 2):
				_note(out, 0.18, 2900.0, 3000.0, 0.0, 0.0)
				_rest(out, 0.07)
				_note(out, 0.24, 2300.0, 2200.0, 6.0, 30.0)
				_rest(out, 0.25)
	return out


## Appends a swept sine note: from `from_hz` to `to_hz` over `seconds`, with vibrato.
static func _note(out: PackedFloat32Array, seconds: float, from_hz: float, to_hz: float, vibrato_hz: float, vibrato_depth: float) -> void:
	var n := int(seconds * RATE)
	var phase := 0.0
	var edge := mini(int(0.008 * RATE), n / 2)
	for i in n:
		var t := float(i) / n
		var hz := lerpf(from_hz, to_hz, t) + sin(TAU * vibrato_hz * float(i) / RATE) * vibrato_depth
		phase += TAU * hz / RATE
		var env := minf(1.0, minf(float(i) / maxf(edge, 1), float(n - i) / maxf(edge, 1)))
		# A touch of the octave makes it sound like a throat rather than a test tone.
		out.append((sin(phase) + 0.18 * sin(phase * 2.0)) * 0.5 * env)


static func _rest(out: PackedFloat32Array, seconds: float) -> void:
	for i in int(seconds * RATE):
		out.append(0.0)


## Thunder: rolls of low noise that swell and die at random. `crack` (0 to 1) puts the tearing
## crack of a close strike in front.
static func _thunder(seconds: float, crack: float, seed_value: int) -> PackedFloat32Array:
	var rng := _rng(seed_value)
	var n := int(seconds * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var low := 0.0
	var lower := 0.0
	var sharp := 0.0
	var swell := 0.0
	var aim := 0.0
	var a := _one_pole(lerpf(170.0, 420.0, crack))
	var b := _one_pole(90.0)
	var c := _one_pole(7000.0)
	for i in n:
		var t := float(i) / RATE
		var white := rng.randf_range(-1.0, 1.0)
		low += (white - low) * a
		lower += (low - lower) * b
		if i % (RATE / 5) == 0:
			aim = rng.randf_range(0.25, 1.0)
		swell += (aim - swell) * 0.00022
		var body := (low * 2.6 + lower * 9.0) * swell * minf(1.0, t / lerpf(0.9, 0.05, crack)) * pow(1.0 - t / seconds, 1.4)
		sharp += (white - sharp) * c
		var tear := sharp * crack * (exp(-t * 9.0) + 0.7 * exp(-absf(t - 0.16) * 26.0) + 0.5 * exp(-absf(t - 0.34) * 20.0))
		out[i] = clampf(body + tear * 0.9, -1.0, 1.0)
	return out


## Rain on hard ground: a bright hiss with single drops ticking in it.
static func _rain() -> PackedFloat32Array:
	var rng := _rng(63)
	var n := int(RAIN_SECONDS * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n)
	var low := 0.0
	var high := 0.0
	var tick := 0.0
	var tick_hz := 0.0
	var smooth := _one_pole(5200.0)
	var rumble := _one_pole(420.0)
	for i in n:
		var white := rng.randf_range(-1.0, 1.0)
		high += (white - high) * smooth
		low += (high - low) * rumble
		if rng.randf() < 60.0 / RATE:
			tick = rng.randf_range(0.15, 0.6)
			tick_hz = rng.randf_range(1400.0, 4200.0)
		tick *= 0.9965
		raw[i] = (high - low) * 0.42 + low * 0.5 + sin(TAU * tick_hz * i / RATE) * tick * 0.22
	return _seamless(raw, int(0.4 * RATE))


## Night crickets that loop: a high tone pulsed in quick bursts, two insects slightly out of
## step, under a breath of noise.
static func _crickets() -> PackedFloat32Array:
	var rng := _rng(77)
	var n := int(4.0 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n)
	for i in n:
		var t := float(i) / RATE
		var a := _cricket(t, 4700.0, 0.0, 0.53)
		var b := _cricket(t, 4300.0, 0.21, 0.71)
		raw[i] = (a + b * 0.7) * 0.35 + rng.randf_range(-1.0, 1.0) * 0.01
	return _seamless(raw, int(0.3 * RATE))


## One cricket: chirps of 3 pulses, one every `period` seconds.
static func _cricket(t: float, hz: float, offset: float, period: float) -> float:
	var into := fposmod(t + offset, period)
	var pulse := into / 0.016
	if pulse >= 6.0 or int(pulse) % 2 == 1:
		return 0.0
	return sin(TAU * hz * t) * sin(PI * fposmod(pulse, 1.0))


static func _to_wav(samples: PackedFloat32Array, looped: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	if looped:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = samples.size()
	return wav


## Coefficient for a one-pole low-pass at `hz`.
static func _one_pole(hz: float) -> float:
	return 1.0 - exp(-TAU * hz / RATE)


## Sounds are the same every run: seeded noise.
static func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng
