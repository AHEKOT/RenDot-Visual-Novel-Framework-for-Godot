@tool
extends RefCounted
## Authoring-only media preparation. Arguments go directly to the process, never a shell.
var ffmpeg := ""
var ffprobe := ""
var _encoders := ""
const FORMATS := "mov,matroska,webm,avi,mpeg,mpegvideo,ogg,flac,aac,aiff,asf,wav,mp3"

static func configured_path(name: String) -> String:
	var configured := str(ProjectSettings.get_setting("rendot/media/" + name + "_path", ""))
	if configured.is_empty(): configured = OS.get_environment("RENDOT_" + name.to_upper())
	return "" if configured.is_empty() else ProjectSettings.globalize_path(configured)

static func search_path() -> PackedStringArray:
	return OS.get_environment("PATH").split(";" if OS.has_feature("windows") else ":", false)

static func find_command(filename: String, paths: PackedStringArray) -> String:
	for folder in paths:
		var candidate: String = folder.path_join(filename)
		if candidate.is_absolute_path() and FileAccess.file_exists(candidate): return candidate
	return ""

static func homebrew() -> String:
	return find_command("brew", search_path() + PackedStringArray(["/opt/homebrew/bin", "/usr/local/bin", "/home/linuxbrew/.linuxbrew/bin"]))

static func tool_directories() -> PackedStringArray:
	var paths := search_path()
	if OS.get_name() in ["macOS", "Linux"]:
		var brew := homebrew()
		if not brew.is_empty(): paths.insert(0, brew.get_base_dir().get_base_dir().path_join("opt/ffmpeg-full/bin"))
		paths.append_array(["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"])
	elif OS.get_name() == "Windows":
		var local := OS.get_environment("LOCALAPPDATA")
		if local.is_absolute_path(): paths.append(local.path_join("Microsoft/WinGet/Links"))
	return paths

static func executable(name: String) -> String:
	var configured := configured_path(name)
	if not configured.is_empty(): return configured
	return find_command(name + (".exe" if OS.has_feature("windows") else ""), tool_directories())

static func movie_poster(source: String, target: String, side_mask := false, logical_size := Vector2.ZERO) -> Texture2D:
	var tool := executable("ffmpeg")
	if tool.is_empty() or not FileAccess.file_exists(tool): return null
	var pending := target + ".pending.png"
	if FileAccess.file_exists(pending) or FileAccess.file_exists(target): return null
	var arguments := ["-nostdin", "-hide_banner", "-v", "error", "-n", "-protocol_whitelist", "file,pipe", "-format_whitelist", FORMATS, "-i", ProjectSettings.globalize_path(source)]
	var scale := "scale='min(iw,1920)':-2"
	if side_mask:
		var unpack := "[0:v:0]split[color][mask];[color]crop=iw/2:ih:0:0[rgb];[mask]crop=iw/2:ih:iw/2:0,format=gray[alpha];[rgb][alpha]alphamerge,"
		arguments.append_array(["-filter_complex", unpack + scale + "[still]", "-map", "[still]"])
	else: arguments.append_array(["-map", "0:v:0", "-vf", scale])
	arguments.append_array(["-frames:v", "1", "-c:v", "png", ProjectSettings.globalize_path(pending)])
	var status := OS.execute(tool, arguments, [], true, false)
	if not FileAccess.file_exists(pending): return null
	var image := Image.new()
	var loaded := image.load(pending) if status == 0 else FAILED
	DirAccess.remove_absolute(pending)
	if loaded != OK or image.is_empty(): return null
	var texture := ImageTexture.create_from_image(image)
	if logical_size != Vector2.ZERO: texture.set_meta("rendot_logical_size", logical_size)
	if ResourceSaver.save(texture, target, ResourceSaver.FLAG_COMPRESS) != OK: return null
	texture.take_over_path(target)
	return texture

func ensure(needs_video: bool) -> String:
	if not ffmpeg.is_empty() and supports_conversion(needs_video): return ""
	if find_pair(needs_video): return ""
	var help := installation_help()
	return "FFmpeg and ffprobe with the required encoders are unavailable.\n%s\n%s" % [help.command, help.url]

func find_pair(needs_video: bool) -> bool:
	var suffix := ".exe" if OS.has_feature("windows") else ""
	var preferred := [executable("ffmpeg"), executable("ffprobe")]
	if inspect_pair(preferred[0], preferred[1], needs_video): return true
	for folder in tool_directories():
		if not folder.is_absolute_path(): continue
		var encoder := folder.path_join("ffmpeg" + suffix)
		var probe_tool := folder.path_join("ffprobe" + suffix)
		if [encoder, probe_tool] != preferred and inspect_pair(encoder, probe_tool, needs_video): return true
	return false

func inspect_pair(encoder: String, probe_tool: String, needs_video: bool) -> bool:
	for entry in [["ffmpeg", encoder], ["ffprobe", probe_tool]]:
		if not FileAccess.file_exists(entry[1]): return false
		var response: Array = []
		var status := OS.execute(entry[1], ["-version"], response, true, false)
		if status != 0 or response.is_empty() or not str(response[0]).begins_with(entry[0] + " version "):
			return false
	var response: Array = []
	if OS.execute(encoder, ["-hide_banner", "-encoders"], response, true, false) != 0: return false
	var previous := _encoders
	_encoders = "\n".join(response)
	if not supports_conversion(needs_video):
		_encoders = previous
		return false
	ffmpeg = encoder
	ffprobe = probe_tool
	return true

func supports_conversion(needs_video: bool) -> bool:
	return has_encoder("pcm_s16le") and (not needs_video or has_encoder("libtheora") and (has_encoder("libvorbis") or has_encoder("vorbis")))

static func installation_help() -> Dictionary:
	match OS.get_name():
		"macOS":
			if homebrew().is_empty():
				return {"command": "Install Homebrew, then run brew install ffmpeg-full.", "url": "https://brew.sh/"}
			return {"command": "brew install ffmpeg-full", "url": "https://formulae.brew.sh/formula/ffmpeg-full"}
		"Windows": return {"command": "winget install --id Gyan.FFmpeg --exact", "url": "https://www.gyan.dev/ffmpeg/builds/#release-builds"}
		"Linux":
			var command := "Install FFmpeg from your distribution."
			if FileAccess.file_exists("/usr/bin/apt-get"): command = "sudo apt-get install ffmpeg"
			elif FileAccess.file_exists("/usr/bin/pacman"): command = "sudo pacman -S ffmpeg"
			return {"command": command, "url": "https://ffmpeg.org/download.html#build-linux"}
	return {"command": "Install FFmpeg for your platform.", "url": "https://ffmpeg.org/download.html"}

func has_encoder(name: String) -> bool:
	return RegEx.create_from_string("(?m)^ [A-Z.]{6}\\s+" + name + "\\s").search(_encoders) != null

func probe(path: String) -> Dictionary:
	var response: Array = []
	var arguments := PackedStringArray(["-v", "error", "-protocol_whitelist", "file,pipe", "-format_whitelist", FORMATS, "-show_entries", "format=duration:stream=codec_type,codec_name,width,height,channels,sample_rate,duration", "-of", "json", path])
	var status := OS.execute(ffprobe, arguments, response, false, false)
	var result = JSON.parse_string("\n".join(response)) if status == 0 else null
	return result if result is Dictionary else {"error": "FFprobe could not read the media."}

func convert(source: String, target: String, audio_only := false) -> Dictionary:
	var error := ensure(not audio_only)
	if not error.is_empty(): return {"error": error}
	if FileAccess.file_exists(target): return {"error": "Prepared media already exists: " + target}
	var vorbis := "libvorbis" if has_encoder("libvorbis") else "vorbis"
	var info := probe(source)
	if info.has("error"): return info
	var streams: Array = info.get("streams", [])
	var video: Array = streams.filter(func(stream): return stream.get("codec_type") == "video")
	var audio: Array = streams.filter(func(stream): return stream.get("codec_type") == "audio")
	if audio.size() > 1 or not audio_only and video.size() != 1 or audio_only and audio.size() != 1:
		return {"error": "Media requires an explicit track selection: expected one video and at most one audio stream, or one audio stream for an audio asset."}
	if not audio.is_empty() and int(audio[0].get("channels", 0)) not in [1, 2]:
		return {"error": "Multichannel audio requires an explicit downmix before import."}
	var pending := target + (".pending.wav" if audio_only else ".pending.ogg")
	if FileAccess.file_exists(pending): return {"error": "An interrupted conversion remains at " + pending + ". Preserve or remove it before retrying."}
	var args := PackedStringArray(["-nostdin", "-hide_banner", "-v", "error", "-xerror", "-n", "-protocol_whitelist", "file,pipe", "-format_whitelist", FORMATS, "-i", source, "-map_metadata", "-1", "-map_chapters", "-1"])
	if audio_only: args.append_array(["-vn", "-map", "0:a:0"])
	else: args.append_array(["-map", "0:v:0", "-map", "0:a:0?", "-c:v", "libtheora", "-q:v", "10", "-pix_fmt", "yuv420p"])
	if audio_only: args.append_array(["-c:a", "pcm_s16le", "-f", "wav", pending])
	else:
		args.append_array(["-c:a", vorbis, "-q:a", "8"])
		if vorbis == "vorbis": args.append_array(["-strict", "experimental"])
		args.append_array(["-f", "ogg", pending])
	var response: Array = []
	var status := OS.execute(ffmpeg, args, response, true, false)
	if status != 0:
		if FileAccess.file_exists(pending): DirAccess.remove_absolute(pending)
		return {"error": "FFmpeg conversion failed (" + str(status) + "): " + "\n".join(response).left(2048)}
	var output := probe(pending)
	var output_streams: Array = output.get("streams", [])
	var duration := float(output.get("format", {}).get("duration", 0))
	var valid := not output.has("error") and duration > 0 and is_finite(duration) and not output_streams.is_empty()
	var output_video: Array = output_streams.filter(func(stream): return stream.get("codec_type") == "video")
	var output_audio: Array = output_streams.filter(func(stream): return stream.get("codec_type") == "audio")
	valid = valid and output_video.size() == (0 if audio_only else 1) and output_audio.size() == audio.size()
	if not output_video.is_empty() and not video.is_empty():
		valid = valid and output_video[0].get("width") == video[0].get("width") and output_video[0].get("height") == video[0].get("height")
	if not output_audio.is_empty() and not audio.is_empty():
		valid = valid and output_audio[0].get("channels") == audio[0].get("channels") and output_audio[0].get("sample_rate") == audio[0].get("sample_rate")
	for stream in output_streams:
		if stream.get("codec_type") == "audio": valid = valid and stream.get("codec_name") == ("pcm_s16le" if audio_only else "vorbis")
		elif stream.get("codec_type") == "video": valid = valid and not audio_only and stream.get("codec_name") == "theora"
		else: valid = false
	var original_duration := float(info.get("format", {}).get("duration", 0))
	if original_duration > 0: valid = valid and absf(duration - original_duration) <= maxf(0.5, original_duration * 0.01)
	if not valid:
		DirAccess.remove_absolute(pending)
		return {"error": "Converted stream count, dimensions, audio format or duration differs from the source. Review track selection, rotation and resampling before retrying."}
	if FileAccess.file_exists(target) or DirAccess.rename_absolute(pending, target) != OK:
		DirAccess.remove_absolute(pending)
		return {"error": "Cannot publish converted media: " + target}
	return {}
