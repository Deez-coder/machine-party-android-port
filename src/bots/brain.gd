## Bot brain base - original code, GPL-3.0-or-later. Part of PortBots (src/bots/bots.gd).
##
## One brain per bot per minigame. It reads the minigame's state (never changes it) and presses the bot's virtual
## controller through PortBots. What makes the levels differ is here: how quickly a bot reacts to something it can see,
## how often it gets something wrong, and how fast it can press.
extends RefCounted

## per level: reaction time range (s), mistake chance per decision, presses per second at most
const LEVEL := {
	"easy": {"react": Vector2(0.45, 0.75), "mistake": 0.14, "rate": 3.5},
	"normal": {"react": Vector2(0.28, 0.45), "mistake": 0.06, "rate": 5.5},
	"hard": {"react": Vector2(0.17, 0.28), "mistake": 0.02, "rate": 8.0},
}

var bots: Node
var device: int
var level: String
var player: Node            # the bot's player node in the minigame
var game: Node              # LocalGame
var rng := RandomNumberGenerator.new()
var _wait := 0.0


func setup(_bots: Node, _device: int, _level: String, _player: Node, _game: Node) -> void:
	bots = _bots
	device = _device
	level = _level if LEVEL.has(_level) else "normal"
	player = _player
	game = _game
	rng.randomize()
	started()


## Override: once, when the brain starts.
func started() -> void:
	pass


## Called every frame while the minigame runs and the game isn't paused. Override think(delta).
func tick(delta: float) -> void:
	if _wait > 0.0:
		_wait -= delta
		return
	think(delta)


func think(_delta: float) -> void:
	pass


## A one-line result for the log when the minigame ends.
func summary() -> String:
	return ""


# --- helpers -----------------------------------------------------------------------------------------------------------
func reaction() -> float:
	var r: Vector2 = LEVEL[level].react
	return rng.randf_range(r.x, r.y)


func mistake() -> bool:
	return rng.randf() < LEVEL[level].mistake


## Time between presses at this level's pace, with some unevenness.
func press_gap() -> float:
	return (1.0 / LEVEL[level].rate) * rng.randf_range(0.85, 1.3)


## Don't think for `s` seconds.
func wait(s: float) -> void:
	_wait = maxf(_wait, s)


func tap(action: String) -> void:
	bots.tap(device, action)


func press(action: String) -> void:
	bots.press(device, action)


func release(action: String) -> void:
	bots.release(device, action)


func held(action: String) -> bool:
	return bots.is_held(device, action)


func stick(v: Vector2) -> void:
	bots.stick(device, v)


## A property of the player node, or `def` when the game has none by that name (another game version).
func pget(prop: String, def = null):
	var v = player.get(prop) if is_instance_valid(player) else null
	return def if v == null else v
