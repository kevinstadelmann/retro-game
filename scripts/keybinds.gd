class_name Keybinds
extends RefCounted
## Rebindable hotkeys. Every action has one key; the arrow keys always pan too, and
## Backspace always demolishes, as fixed extras. Saved in user://settings.cfg under [keys].
## The number keys are reserved for control groups (Ctrl+1 sets, 1 selects, 1 twice jumps).

const ORDER := ["attack_move", "pan_up", "pan_down", "pan_left", "pan_right", "pause", "speed", "all_troops", "hero", "hero_burst", "hero_rally", "idle", "repair", "demolish",
	"cancel", "music", "grid", "fps", "god", "bars"]
const LABELS := {
	"attack_move": "Attack-move (then click)", "pan_up": "Camera up", "pan_down": "Camera down", "pan_left": "Camera left", "pan_right": "Camera right",
	"pause": "Pause", "speed": "Game speed", "all_troops": "Select all troops", "hero": "Select hero (twice: jump to)",
	"hero_burst": "Hero: Emberburst", "hero_rally": "Hero: Rallying Cry", "idle": "Select idle troops", "repair": "Repair building", "demolish": "Demolish",
	"cancel": "Cancel / deselect", "music": "Music on/off", "grid": "Tile grid", "fps": "FPS counter", "god": "Admin: show the whole map", "bars": "Enemy health bars on/off (or hold Alt)",
}

static var keys := {}
const VERSION := 5   # 2: buildings moved off the number keys; 3: G builds gates, the grid moved to F2;
					 # 4: A is attack-move (WC3/Dota style); the camera pans with the arrows, screen edges and a held mouse wheel; 5: god mode moved off F4 (Alt+F4)


static func defaults() -> Dictionary:
	var d := {
		"attack_move": KEY_A, "pan_up": KEY_NONE, "pan_down": KEY_NONE, "pan_left": KEY_NONE, "pan_right": KEY_NONE,
		"pause": KEY_SPACE, "speed": KEY_F, "all_troops": KEY_Q, "hero": KEY_H, "hero_burst": KEY_E, "hero_rally": KEY_C, "idle": KEY_I, "repair": KEY_R, "demolish": KEY_DELETE,
		"cancel": KEY_ESCAPE, "music": KEY_M, "grid": KEY_F2, "fps": KEY_F3, "god": KEY_F6, "bars": KEY_F5,
	}
	for t in Defs.BUILD_ORDER:
		d["build_" + t] = OS.find_keycode_from_string(Defs.BUILDINGS[t].key)
	return d


## Every action in display order: the general ones, then one per building.
static func actions() -> Array:
	var a := ORDER.duplicate()
	for t in Defs.BUILD_ORDER:
		a.append("build_" + t)
	return a


static func label(action: String) -> String:
	if action.begins_with("build_"):
		return "Build " + Defs.BUILDINGS[action.substr(6)].name
	return LABELS.get(action, action)


static func reset() -> void:
	keys = defaults()


static func key_of(action: String) -> int:
	if keys.is_empty():
		reset()
	return keys.get(action, KEY_NONE)


static func action_for(keycode: int) -> String:
	if keys.is_empty():
		reset()
	for a in keys:
		if keys[a] == keycode:
			return a
	return ""


static func key_name(keycode: int) -> String:
	if keycode == KEY_NONE:
		return "—"
	return OS.get_keycode_string(keycode)


## Binds a key; if another action had it, that action takes this one's old key (a swap).
static func bind(action: String, keycode: int) -> void:
	if keys.is_empty():
		reset()
	if keycode >= KEY_0 and keycode <= KEY_9:
		return  # reserved for control groups
	var other := action_for(keycode)
	if other != "" and other != action:
		keys[other] = keys[action]
	keys[action] = keycode


static func load_from(cfg: ConfigFile) -> void:
	reset()
	var ver := int(cfg.get_value("keys", "_version", 1))
	var old := ver < 2
	for a in keys.keys():
		if old and (a.begins_with("build_") or a == "repair"):
			continue  # older saves had buildings on 1-0; those keys now belong to control groups
		if ver < 3 and a == "grid":
			continue  # G now builds gates
		if ver < 4 and (a.begins_with("pan_") or a == "attack_move"):
			continue  # A is attack-move now; WASD no longer pan by default
		if ver < 5 and a == "god":
			continue  # Alt shows health bars, so F4 right next to it would close the window
		var k := int(cfg.get_value("keys", a, keys[a]))
		if k >= KEY_0 and k <= KEY_9:
			continue
		keys[a] = k


static func save_to(cfg: ConfigFile) -> void:
	cfg.set_value("keys", "_version", VERSION)
	for a in keys:
		cfg.set_value("keys", a, keys[a])
