## PortWatch - original code, GPL-3.0-or-later.
##
## Freeze watchdog (Android). A background thread checks that the game's main loop still runs; when it has not run for
## STALL seconds, the log gets one line per thread of this app: its name, state and the system call it waits in
## (android/java/port/perf/ThreadDump.java reads /proc/self/task; Godot's file access cannot read /proc on Android), so
## a freeze inside native code (a library call that never returns) shows what it waits for. Read only; nothing here
## changes the game. At most MAX_DUMPS per run; a freeze that lasts gets a second dump after AGAIN seconds.
## Test: a file named "watch_test" in the settings folder makes the main loop sleep 7 s once, 3 s after start.
extends Node

const STALL := 5.0
const AGAIN := 10.0
const MAX_DUMPS := 6

var _beat_ms := 0
var _stop := false
var _thread: Thread
var _java = null
var _main_tid := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.get_name() != "Android" or not ClassDB.class_exists("JavaClassWrapper"):
		return
	_java = JavaClassWrapper.wrap("port.perf.ThreadDump")
	if _java == null:
		return
	_main_tid = int(_java.myTid())
	_beat_ms = Time.get_ticks_msec()
	_thread = Thread.new()
	_thread.start(_watch)
	print("[port] watch: freeze watchdog on (game thread %d)" % _main_tid)
	var s := get_node_or_null(^"/root/PortSettings")
	if s and FileAccess.file_exists(str(s.config_dir).path_join("watch_test")):
		DirAccess.remove_absolute(str(s.config_dir).path_join("watch_test"))
		print("[port] watch: test, the main loop sleeps 7 s")
		get_tree().create_timer(3.0, true, false, true).timeout.connect(func() -> void: OS.delay_msec(7000))


func _process(_delta: float) -> void:
	_beat_ms = Time.get_ticks_msec()


func _exit_tree() -> void:
	_stop = true
	if _thread and _thread.is_started():
		_thread.wait_to_finish()


func _watch() -> void:
	var dumps := 0
	var dumped_at := -1.0        # freeze length at the last dump of this freeze, -1 while the game runs
	while not _stop:
		OS.delay_msec(500)
		var age := (Time.get_ticks_msec() - _beat_ms) / 1000.0
		if age < STALL:
			if dumped_at >= 0.0:
				print("[port] watch: the game runs again (it stopped for more than %.0f s)" % dumped_at)
			dumped_at = -1.0
			continue
		if dumps < MAX_DUMPS and (dumped_at < 0.0 or age - dumped_at >= AGAIN):
			dumped_at = age
			dumps += 1
			print("[port] watch: the game has not run for %.0f s; threads (id name state waiting-in):\n%s" % [age,
					str(_java.dump(_main_tid)).strip_edges(false, true)])
