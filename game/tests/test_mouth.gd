extends SceneTree

const WANTED := {
	"Hey Gusto!": "hˈA ɡˈʌstO!",
	"13 of 217 things": "θˌɜɹtˈin ʌv tˈu hˈʌndɹəd sˌɛvəntˈin θˈɪŋz",
	"brb": "bˈi ˈɑɹ bˈi",
	"comming": "kˈɑmɪŋ",
	"Vis": "vˈɪs",
	"Zyglorp": "zˈiɡlɔɹp",
	"Labas, kaip sekasi?": "lˈæbæs, kˈAp sˈɛkæsi?",
	"čia šalta": "ʧˈiə ʃˈæltə",
	"<<[]>> \\ | {": "",
	"???": "",
}

var failures := 0


func _init() -> void:
	run.call_deferred()


func check(what: String, ok: bool, detail: Variant) -> void:
	print("%s  %s  (%s)" % ["PASS" if ok else "FAIL", what, detail])
	failures += 0 if ok else 1


func run() -> void:
	var folder := OS.get_environment("GLASSWORKS_MOUTH")
	check("the word book opens", Phonemes.read(folder.path_join("lexicon.txt")), Phonemes.book.size())
	check("the word book is in order", Phonemes.look_up("zoo") != "" and Phonemes.look_up("aardvark") != "" and Phonemes.look_up("don't") != "" and Phonemes.look_up("zzzz") == "", Phonemes.look_up("zoo"))
	for text: String in WANTED:
		var got := Phonemes.of(text)
		check("says \"%s\"" % text, got == WANTED[text], got)
	var long := Phonemes.of("wait for me ".repeat(60))
	check("very long text is cut", long.length() <= 480, long.length())
	Mouth.wake(root)
	while not is_instance_valid(Mouth.one) or Mouth.one.state in ["asleep", "loading"]:
		await process_frame
	check("the voice wakes up", Mouth.ready_to_speak(), Mouth.one.state)
	Mouth.one.slow = -1000
	for voice: int in [Voice.HEART, Voice.EMMA, Voice.GEORGE]:
		var path := OS.get_user_data_dir().path_join("mouth-test-%d.wav" % voice)
		var got := [null, null]
		Mouth.one.ask(voice, "Hey Vis, there are 13 of 217 things. lol, comming!", path, func(fine: bool) -> void:
			got[1] = AudioStreamWAV.load_from_file(path) if fine else null
			if fine and OS.get_environment("KEEP"):
				DirAccess.copy_absolute(path, OS.get_environment("KEEP").path_join("%d.wav" % voice))
			got[0] = fine)
		while got[0] == null:
			await process_frame
		var stream: AudioStreamWAV = got[1]
		check("voice %d speaks" % voice, stream != null and stream.get_length() > 2.0, "%.1f s of speech in %.1f s" % [stream.get_length() if stream else 0.0, Mouth.one.took])
	print("MOUTH %s" % ("PASSED" if failures == 0 else "FAILED"))
	quit(mini(failures, 1))
