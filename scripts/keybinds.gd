class_name Keybinds
extends RefCounted
## Rebindable hotkeys. Every action has one key; the arrow keys always pan too, and
## Backspace always demolishes, as fixed extras. Saved in user://settings.cfg under [keys].

const ORDER := ["pan_up", "pan_down", "pan_left", "pan_right", "pause", "speed", "all_troops", "hero", "hero_burst", "hero_rally", "idle", "demolish",
	"cancel", "music", "grid", "fps"]
const LABELS := {
	"pan_up": "Camera up", "pan_down": "Camera down", "pan_left": "Camera left", "pan_right": "Camera right",
	"pause": "Pause", "speed": "Game speed", "all_troops": "Select all troops", "hero": "Select hero (twice: jump to)",
	"hero_burst": "Hero: Emberburst", "hero_rally": "Hero: Rallying Cry", "idle": "Select idle troops", "demolish": "Demolish",
	"cancel": "Cancel / deselect", "music": "Music on/off", "grid": "Tile grid", "fps": "FPS counter",
}

static var keys := {}


static func defaults() -> Dictionary:
	var d := {
		"pan_up": KEY_W, "pan_down": KEY_S, "pan_left": KEY_A, "pan_right": KEY_D,
		"pause": KEY_SPACE, "speed": KEY_F, "all_troops": KEY_Q, "hero": KEY_H, "hero_burst": KEY_E, "hero_rally": KEY_C, "idle": KEY_I, "demolish": KEY_DELETE,
		"cancel": KEY_ESCAPE, "music": KEY_M, "grid": KEY_G, "fps": KEY_F3,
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
	var other := action_for(keycode)
	if other != "" and other != action:
		keys[other] = keys[action]
	keys[action] = keycode


static func load_from(cfg: ConfigFile) -> void:
	reset()
	for a in keys.keys():
		keys[a] = int(cfg.get_value("keys", a, keys[a]))


static func save_to(cfg: ConfigFile) -> void:
	for a in keys:
		cfg.set_value("keys", a, keys[a])
