## compare_shots - builds side-by-side comparison sheets of test-driver screenshots from two engines.
## Original code, GPL-3.0-or-later. Developer tool; runs on a stock Godot editor, headless:
##
##   godot --headless --script tools/compare_shots.gd -- <shot dir> <engine A> <engine B> <out dir>
##
## For every "<name>_<A>_<t>s.png" with a matching "<name>_<B>_<t>s.png" it writes "<out>/<name>_<t>s.png": A on the
## left, B on the right, and prints the mean absolute pixel difference (0-255). Screenshots stay in .work/ and are
## never committed (they show game content).
extends SceneTree


func _init() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() < 4:
		printerr("usage: -- <shot dir> <engine A> <engine B> <out dir>")
		quit(1)
		return
	var dir := a[0]
	var ea := a[1]
	var eb := a[2]
	var out := a[3]
	DirAccess.make_dir_recursive_absolute(out)
	var names := DirAccess.get_files_at(dir)
	for f in names:
		var tag := "_" + ea + "_"
		if not f.contains(tag) or not f.ends_with(".png"):
			continue
		var g := f.replace(tag, "_" + eb + "_")
		if not names.has(g):
			continue
		var ia := Image.load_from_file(dir.path_join(f))
		var ib := Image.load_from_file(dir.path_join(g))
		if ia == null or ib == null:
			continue
		ib.resize(ia.get_width(), ia.get_height())
		ia.convert(Image.FORMAT_RGB8)
		ib.convert(Image.FORMAT_RGB8)
		var sheet := Image.create(ia.get_width() * 2 + 8, ia.get_height(), false, Image.FORMAT_RGB8)
		sheet.fill(Color.MAGENTA)
		sheet.blit_rect(ia, Rect2i(Vector2i.ZERO, ia.get_size()), Vector2i.ZERO)
		sheet.blit_rect(ib, Rect2i(Vector2i.ZERO, ib.get_size()), Vector2i(ia.get_width() + 8, 0))
		var da := ia.get_data()
		var db := ib.get_data()
		var total := 0
		for i in range(0, da.size(), 12):  # every 4th pixel, all three channels
			total += absi(da[i] - db[i]) + absi(da[i + 1] - db[i + 1]) + absi(da[i + 2] - db[i + 2])
		var mean := float(total) / (da.size() / 4.0)
		var name := f.replace(tag, "_")
		sheet.save_png(out.path_join(name))
		print("%-50s diff %.1f" % [name, mean])
	quit()
