extends CanvasLayer
## The whole HUD, built in code: resource bar, clock, build bar, info panel, minimap, messages, title screen.

signal build_pressed(type: String)
signal train_pressed(type: String)
signal research_pressed(id: String)
signal keys_changed
signal resume_pressed
signal menu_requested
signal hero_clicked
signal ability_pressed(id: String)
signal abandon_pressed
signal quit_pressed
signal demolish_pressed
signal minimap_clicked(world_pos: Vector2)
signal start_pressed
signal world_selected(id: String)
signal setting_changed(key: String, value)

const GOLD := Color("#c9a868")
const INK := Color("#d6cbb4")

var sim: Sim
var main
var title_font: Font = load("res://fonts/Cinzel.ttf")
var body_font: Font = load("res://fonts/AlegreyaSans-Regular.ttf")
var bold_font: Font = load("res://fonts/AlegreyaSans-Bold.ttf")
var vignette: ColorRect
var top: RichTextLabel
var clock: RichTextLabel
var info_text: RichTextLabel
var info_buttons: HBoxContainer
var build_buttons := {}
var log_box: VBoxContainer
var mini_rect: TextureRect
var mini_tex: ImageTexture
var mini_base: Image
var _mini_tick := 0
var overlay: Control
var overlay_title: Label
var overlay_body: Label
var overlay_go: Label
var menu_box: VBoxContainer       # main menu / pause menu buttons
var play_row: HBoxContainer       # Back + Light the Hearth under the world picker
var end_row: HBoxContainer        # Play again / Main menu after a game
var end_play: Button
var ach_panel: PanelContainer
var ach_list: VBoxContainer
var ach_head: Label
var page := "menu"
var unlocked_ach := {}
var world_row: HBoxContainer
var world_desc: Label
var _ui_timer := 0.0
var root: Control
var panels := {}
var _last_info := ""


func _ready() -> void:
	layer = 5
	var theme := Theme.new()
	theme.default_font = body_font
	theme.default_font_size = 15
	theme.set_font("bold_font", "RichTextLabel", bold_font)
	theme.set_color("font_color", "Label", INK)
	theme.set_color("default_color", "RichTextLabel", INK)
	theme.set_stylebox("normal", "Button", _box(Color("#26221e"), Color("#5a4a36"), Color("#16130f")))
	theme.set_stylebox("hover", "Button", _box(Color("#34302a"), Color("#9a8058"), Color("#1c1915")))
	theme.set_stylebox("pressed", "Button", _box(Color("#4a3a26"), GOLD, Color("#2a2016")))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_stylebox("disabled", "Button", _box(Color("#221c2a"), Color("#3a3028"), Color("#1a1520")))
	theme.set_color("font_color", "Button", INK)
	theme.set_color("font_disabled_color", "Button", Color("#7a6e5a"))
	theme.set_font_size("font_size", "Button", 12)
	theme.set_font("font", "TooltipLabel", body_font)
	root = Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette = ColorRect.new()
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vm := ShaderMaterial.new()
	vm.shader = load("res://shaders/vignette.gdshader")
	vignette.material = vm
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme
	add_child(root)
	root.add_child(vignette)

	top = _rich(root, "top", 660)
	clock = _rich(root, "clock", 230)
	goal = _rich(root, "goal", 300)
	panels.goal.visible = false
	help = _rich(root, "help", 300)
	help.add_theme_font_size_override("normal_font_size", 12)
	help_refresh()

	log_box = VBoxContainer.new()
	log_box.custom_minimum_size = Vector2(600, 0)
	log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(log_box)

	# build bar
	var bar_panel := _panel(root, "bar")
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	bar_panel.add_child(bar)
	for t in Defs.BUILD_ORDER:
		var d: Dictionary = Defs.BUILDINGS[t]
		var b := Button.new()
		b.custom_minimum_size = Vector2(60, 58)
		b.text = "%s %s\n%s" % [d.key, d.name, _cost_str(d.cost)]
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(66, 66)
		b.tooltip_text = d.desc + ("\nNeeds the %s." % Defs.AGE_NAMES[d.age] if d.get("age", 1) > 1 else "")
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func(): build_pressed.emit(t))
		bar.add_child(b)
		build_buttons[t] = b

	# hero portrait strip: click to select, double-press H to jump
	hero_text = _rich(root, "hero", 218)
	hero_text.add_theme_font_size_override("normal_font_size", 13)
	panels.hero.tooltip_text = "Ember Warden: click to select (H). E: Emberburst, C: Rallying Cry."
	panels.hero.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT: hero_clicked.emit())

	# info panel
	var info_panel := _panel(root, "info")
	info_panel.custom_minimum_size = Vector2(230, 70)
	var iv := VBoxContainer.new()
	info_panel.add_child(iv)
	info_text = RichTextLabel.new()
	info_text.bbcode_enabled = true
	info_text.fit_content = true
	info_text.custom_minimum_size = Vector2(220, 0)
	info_text.add_theme_font_size_override("normal_font_size", 12)
	iv.add_child(info_text)
	info_buttons = HBoxContainer.new()
	iv.add_child(info_buttons)

	# minimap
	var mp := _panel(root, "mini")
	mini_rect = TextureRect.new()
	mini_rect.custom_minimum_size = Vector2(176, 176)
	mini_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mini_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var mm := ShaderMaterial.new()
	mm.shader = load("res://shaders/minimap.gdshader")
	mini_rect.material = mm
	mini_rect.gui_input.connect(_on_mini_input)
	mp.add_child(mini_rect)

	# title / end overlay
	overlay = ColorRect.new()
	overlay.color = Color(0.03, 0.02, 0.05, 0.78)
	root.add_child(overlay)
	var ov := VBoxContainer.new()
	panels["overlay_box"] = ov
	ov.alignment = BoxContainer.ALIGNMENT_CENTER
	ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(ov)
	overlay_title = _label(ov, 84, Color("#c9a868"))
	overlay_title.add_theme_font_override("font", title_font)
	overlay_title.add_theme_color_override("font_shadow_color", Color("#1a0e0a"))
	overlay_title.add_theme_constant_override("shadow_offset_x", 4)
	overlay_title.add_theme_constant_override("shadow_offset_y", 4)
	overlay_body = _label(ov, 18, Color("#e6d6b4"))
	overlay_body.custom_minimum_size = Vector2(640, 0)
	overlay_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	world_row = HBoxContainer.new()
	world_row.alignment = BoxContainer.ALIGNMENT_CENTER
	world_row.add_theme_constant_override("separation", 10)
	ov.add_child(world_row)
	for id in Defs.WORLD_ORDER:
		var wd: Dictionary = Defs.WORLDS[id]
		var b := Button.new()
		b.text = wd.name
		b.tooltip_text = wd.desc
		b.toggle_mode = true
		b.button_pressed = id == "vale"
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(170, 52)
		b.pressed.connect(func():
			for c in world_row.get_children():
				c.button_pressed = c == b
			world_desc.text = wd.desc
			world_selected.emit(id))
		world_row.add_child(b)
	world_desc = _label(ov, 16, Color("#b9a888"))
	world_desc.text = Defs.WORLDS.vale.desc
	diff_row = HBoxContainer.new()
	diff_row.alignment = BoxContainer.ALIGNMENT_CENTER
	diff_row.add_theme_constant_override("separation", 8)
	ov.add_child(diff_row)
	for id in Defs.DIFF_ORDER:
		var dd: Dictionary = Defs.DIFFICULTY[id]
		var b := Button.new()
		b.text = dd.name
		b.tooltip_text = dd.desc
		b.toggle_mode = true
		b.button_pressed = id == "normal"
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(110, 32)
		b.pressed.connect(func():
			select_difficulty(id)
			setting_changed.emit("difficulty", id))
		diff_row.add_child(b)
	overlay_go = _label(ov, 22, GOLD)
	overlay_go.add_theme_font_override("font", title_font)
	play_row = _button_row(ov, [["Back", func(): show_title()], ["Light the Hearth", func(): start_pressed.emit()]])
	end_row = _button_row(ov, [["Play again", func(): start_pressed.emit()], ["Main menu", func(): abandon_pressed.emit()]])
	end_play = end_row.get_child(0)
	menu_box = VBoxContainer.new()
	menu_box.alignment = BoxContainer.ALIGNMENT_CENTER
	menu_box.add_theme_constant_override("separation", 10)
	ov.add_child(menu_box)
	_build_settings(root)
	_build_achievements(root)
	show_title()
	_layout()
	get_viewport().size_changed.connect(_layout)


## Places every panel by hand from the viewport size (robust at any window size).
func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	root.position = Vector2.ZERO
	root.size = vs
	vignette.position = Vector2.ZERO
	vignette.size = vs
	overlay.position = Vector2.ZERO
	overlay.size = vs
	for k in panels:
		var p: Control = panels[k]
		p.reset_size()
		var sz := p.get_combined_minimum_size()
		match k:
			"top": p.position = Vector2((vs.x - sz.x) / 2, 6)
			"clock": p.position = Vector2(vs.x - sz.x - 6, 6)
			"help": p.position = Vector2(6, 44)
			"goal": p.position = Vector2(6, 44 + panels.help.get_combined_minimum_size().y + 6)
			"bar":
				var left: float = 6 + panels.info.get_combined_minimum_size().x + 6
				var right: float = vs.x - 6 - panels.mini.get_combined_minimum_size().x - 6
				p.position = Vector2(maxf(left, left + (right - left - sz.x) / 2), vs.y - sz.y - 6)
			"info": p.position = Vector2(6, vs.y - sz.y - 6)
			"hero": p.position = Vector2(6, vs.y - panels.info.get_combined_minimum_size().y - 6 - sz.y - 6)
			"mini": p.position = Vector2(vs.x - sz.x - 6, vs.y - sz.y - 6)
			"overlay_box": p.position = (vs - sz) / 2
			"ach": p.position = (vs - sz) / 2
			"settings_btn": p.position = Vector2(vs.x - sz.x - 6, 6 + panels.clock.get_combined_minimum_size().y + 6)
			"menu_btn": p.position = Vector2(vs.x - sz.x - 6 - panels.settings_btn.get_combined_minimum_size().x - 6, 6 + panels.clock.get_combined_minimum_size().y + 6)
			"settings": p.position = Vector2(vs.x - sz.x - 6, 6 + panels.clock.get_combined_minimum_size().y + 50)
	log_box.position = Vector2((vs.x - 600) / 2, 56)


func _box(bg: Color, border: Color, bottom = null) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(2)
	s.set_corner_radius_all(6)
	s.set_content_margin_all(6)
	s.shadow_color = Color(0, 0, 0, 0.45)
	s.shadow_size = 4
	s.anti_aliasing = true
	if bottom != null:
		s.border_width_bottom = 3
	return s


func _panel(parent: Control, key: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(Color(0.07, 0.065, 0.06, 0.92), Color("#5a4a36")))
	parent.add_child(p)
	panels[key] = p
	return p


func _rich(parent: Control, key: String, width: float) -> RichTextLabel:
	var p := _panel(parent, key)
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size = Vector2(width, 0)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(r)
	return r


func _label(parent: Control, size: int, col: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	parent.add_child(l)
	return l


static func _cost_str(c: Dictionary) -> String:
	var parts := []
	for k in c:
		parts.append("%d%s" % [c[k], Defs.RES_SHORT[k]])
	return " ".join(parts)


static func _fmt(t: float) -> String:
	var s := maxi(0, int(t))
	return "%d:%02d" % [s / 60, s % 60]


# ---------------------------------------------------------------- overlay

func _button_row(parent: Control, items: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	parent.add_child(row)
	for it in items:
		row.add_child(_big_button(it[0], it[1]))
	return row


func _big_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(240, 46)
	b.add_theme_font_override("font", title_font)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(cb)
	return b


## Shows one overlay page: "menu" (main menu), "play" (world picker), "pause", "end".
func _show_page(p: String) -> void:
	page = p
	overlay.visible = true
	overlay_body.visible = p != "menu" and p != "pause"
	world_row.visible = p == "play"
	world_desc.visible = p == "play"
	diff_row.visible = p == "play"
	play_row.visible = p == "play"
	end_row.visible = p == "end"
	menu_box.visible = p == "menu" or p == "pause"
	overlay_go.visible = p == "menu"
	for c in menu_box.get_children():
		c.queue_free()
	var items := []
	if p == "menu":
		items = [["Play", func(): show_play()], ["Achievements", func(): show_achievements()],
			["Settings", func(): settings_panel.visible = not settings_panel.visible], ["Quit", func(): quit_pressed.emit()]]
	elif p == "pause":
		items = [["Resume", func(): resume_pressed.emit()], ["Achievements", func(): show_achievements()],
			["Settings", func(): settings_panel.visible = not settings_panel.visible], ["Abandon run", func(): abandon_pressed.emit()],
			["Quit", func(): quit_pressed.emit()]]
	for it in items:
		menu_box.add_child(_big_button(it[0], it[1]))
	call_deferred("_layout")


func show_pause() -> void:
	overlay_title.text = "Paused"
	overlay_title.add_theme_color_override("font_color", Color("#c9a868"))
	_show_page("pause")


const STORY := "The Gloam came up out of the salt marshes and swallowed the river towns. Your caravan carries the last Ember-Hearth. Light it, raise a stockade, and gather an order of swordsmen, paladins, archers, mages and clerics. Every few minutes the Gloam marches on the light. When the Gloamtide rolls in, everything left out there comes at once.\n\nBuild only inside the hearth's warm glow (Lanterns spread it). Cottages house colonists who pay taxes and staff your work-sheds. Farms on fertile grass feed them. Research at a Lorehall to reach the Age of Stone and then the Age of Arcana, where magic awaits. Gloam Nests glow green in the wilds: raze them for plunder, but they spit out defenders while you attack. If the Gloam breaks into a Cottage, the people inside rise as more of it. Survive to unlock the next world."


func show_play() -> void:
	overlay_title.text = "Choose your land"
	overlay_body.text = STORY
	_show_page("play")


func show_title() -> void:
	overlay.visible = true
	overlay_title.add_theme_color_override("font_color", Color("#c9a868"))
	_show_page("menu")
	overlay_go.text = "%d / %d achievement points" % [Achievements.points(unlocked_ach), Achievements.total_points()]
	overlay_title.text = "Emberhold"


const MARK_NAMES := ["Survive the Gloamtide", "Lose no Cottage", "Reach the Age of Arcana"]


func show_end(win: bool, r: Dictionary = {}) -> void:
	_show_page("end")
	overlay_title.text = "Dawn" if win else "The Ember Dies"
	overlay_title.add_theme_color_override("font_color", Color("#c9a868") if win else Color("#8e2a22"))
	var t := ("The Gloamtide broke against your walls and drained back into the marsh. The Ember-Hearth still burns. Survived %s with %d colonists." % [_fmt(sim.game_time), sim.stats().pop]) if win \
		else "The Gloam smothered the Hearth after %s, in the %s." % [_fmt(sim.game_time), Defs.AGE_NAMES[sim.age]]
	if not r.is_empty():
		t += "\n\nGloam slain: %d    Score: %d%s    Best: %d" % [sim.kills, r.score, "  (new best!)" if r.new_best and r.score > 0 else "", r.best]
		var m := []
		for k in 3:
			m.append(("[x] " if r.marks[k] else "[  ] ") + MARK_NAMES[k])
		t += "\nMarks of honour (%d/3):  %s" % [r.marks.count(true), "   ".join(m)]
		if r.new_marks > 0:
			t += "\n%d new mark%s earned!" % [r.new_marks, "s" if r.new_marks > 1 else ""]
		if r.unlocked != "":
			t += "\n\nNew world unlocked: %s! Click to march on." % Defs.WORLDS[r.unlocked].name
		elif not win:
			t += "\n\nThe next horde would have come in %s." % _next_wave_text()
	if not r.get("achievements", []).is_empty():
		var names := []
		for id in r.achievements:
			var a := Achievements.by_id(id)
			names.append("%s (+%d)" % [a.name, a.pts])
		t += "\n\nAchievements: " + ", ".join(names)
	overlay_body.text = t
	end_play.text = "March on" if r.get("unlocked", "") != "" else ("Play again" if win else "Try again")


func _next_wave_text() -> String:
	if sim.wave_idx >= Defs.WAVES.size():
		return "no time at all: only the Gloamtide was left"
	return _fmt(Defs.WAVES[sim.wave_idx].t - sim.game_time)


func hide_overlay() -> void:
	overlay.visible = false


# ---------------------------------------------------------------- messages

func say(text: String, col := INK) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_font_override("font", title_font)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color.BLACK)
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_box.add_child(l)
	log_box.move_child(l, 0)
	while log_box.get_child_count() > 4:
		log_box.get_child(log_box.get_child_count() - 1).free()
	var tw := l.create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)


# ---------------------------------------------------------------- per-frame refresh

func _process(dt: float) -> void:
	if sim == null:
		return
	_ui_timer += dt
	if _ui_timer < 0.2:
		return
	_ui_timer = 0.0
	refresh()


func refresh() -> void:
	var s := sim.stats()
	var r := sim.res
	var free_w: int = s.workers - s.used
	var free_f: int = s.food - s.eat
	top.text = "Gold [color=#ffcf6a]%d[/color]   Wood [color=#ffcf6a]%d[/color]   Stone [color=#ffcf6a]%d[/color]   Mana [color=#b98cff]%d[/color]   Colonists [color=#ffcf6a]%d[/color]   Workers [color=%s]%d/%d[/color]   Food [color=%s]%d/%d[/color]" % [
		r.gold, r.wood, r.stone, int(r.mana), s.pop, "#ff6a5a" if free_w <= 0 else "#ffcf6a", free_w, s.workers,
		"#ff6a5a" if free_f <= 0 else "#ffcf6a", free_f, s.food]
	var ct := "[right]%s · Day %d · %s%s\n" % [Defs.AGE_NAMES[sim.age], 1 + int(sim.game_time / 120), _fmt(sim.game_time), (" · x%d" % main.speed) if main.speed > 1 else ""]
	if sim.wave_idx < Defs.WAVES.size():
		var w: Dictionary = Defs.WAVES[sim.wave_idx]
		var left: float = w.t - sim.game_time
		var name := "Gloamtide" if w.get("final", false) else "Horde %d" % (sim.wave_idx + 1)
		ct += ("[color=#ff6a5a]%s in %s[/color]" if left < 25 else "%s in %s") % [name, _fmt(left)]
	else:
		ct += "[color=#ff6a5a]Hold the line! %d Gloam left[/color]" % sim.marching_count()
	_refresh_goal()
	_refresh_hero()
	if sim.kills > 0:
		ct += "\n[color=#b9a888]Gloam slain: %d[/color]" % sim.kills
	clock.text = ct + "[/right]"
	for t in build_buttons:
		var b: Button = build_buttons[t]
		b.modulate = Color(1, 1, 1, 0.45) if sim.why_not(t) != "" else Color.WHITE
		b.button_pressed = main.placing == t
	_refresh_info()
	_mini_tick += 1
	if _mini_tick % 3 == 0:   # the minimap walks every unit: every 0.6 s is plenty
		_refresh_minimap()
	_layout()


func _refresh_hero() -> void:
	var h: Sim.Unit = sim.hero
	if h == null:
		hero_text.text = ""
		return
	var k := func(a): return Keybinds.key_name(Keybinds.key_of(a))
	if not h.alive:
		hero_text.text = "[color=#ffcf6a][b]Ember Warden[/b][/color]  Lv %d\n[color=#ff6a5a]Fallen. Rises in %d s[/color]" % [sim.hero_lvl, ceili(sim.hero_dead_t)]
		return
	var nx := sim.hero_xp_next()
	var xp := ("XP %d/%d" % [sim.hero_xp, nx]) if nx > 0 else "max level"
	var ab := func(id: String, key: String, name: String) -> String:
		var why := sim.why_not_ability(id)
		return ("[color=#ffd36a]%s %s[/color]" % [k.call(key), name]) if why == "" else ("[color=#7e7462]%s %s[/color]" % [k.call(key), name])
	hero_text.text = "[color=#ffcf6a][b]Ember Warden[/b][/color]  Lv %d · %s\nHP %d/%d   %s   %s" % [sim.hero_lvl, xp, ceili(h.hp), ceili(h.max_hp),
		ab.call("burst", "hero_burst", "Burst"), ab.call("rally", "hero_rally", "Rally")]


func _refresh_goal() -> void:
	if sim.objective >= Defs.OBJECTIVES.size():
		panels.goal.visible = false
		return
	panels.goal.visible = true
	var o: Dictionary = Defs.OBJECTIVES[sim.objective]
	var rw := _cost_str(o.reward) if not o.reward.is_empty() else "victory"
	goal.text = "[color=#c9a868]GOAL %d/%d[/color]  %s\n[color=#b9a888]Reward: %s[/color]" % [sim.objective + 1, Defs.OBJECTIVES.size(), o.text, rw]


func _refresh_info() -> void:
	var html := ""
	var buttons := []
	var sel: Array = main.selected
	if main.placing != "":
		var d: Dictionary = Defs.BUILDINGS[main.placing]
		var why := sim.why_not(main.placing)
		html = "[color=#ffcf6a][b]%s[/b][/color]\n%s\n[i]%s[/i]" % [d.name, d.desc, why if why != "" else "Click inside the warm glow."]
	elif sel.size() == 1 and sel[0] is Sim.Building:
		var b: Sim.Building = sel[0]
		html = "[color=#ffcf6a][b]%s[/b][/color]\nHP %d/%d\n%s" % [b.d.name, ceili(b.hp), b.max_hp, b.d.desc]
		if b.d.has("gather"):
			html += "\nYield +%d %s / %ds" % [b.yield_amt, b.d.res, int(Defs.ECON_TICK)]
		if b.d.has("field"):
			html += "\nFeeds +%d food (from its fertile grass)" % b.yield_amt
		if b.d.has("trains"):
			var q := []
			for x in b.queue:
				q.append(Defs.UNITS[x].name)
			html += "\nQueue: %s%s" % [", ".join(q) if q.size() else "empty", (" (%d%%)" % int(b.qt / Defs.TRAIN_TIME * 100)) if q.size() else ""]
			for t in b.d.trains:
				buttons.append(["%s %s" % [Defs.UNITS[t].name, _cost_str(Defs.UNITS[t].cost)], t, Defs.UNITS[t].desc])
		if b.d.get("research", false):
			if b.tech != "":
				var t: Dictionary = Defs.TECHS[b.tech]
				html += "\nResearching: %s (%d%%)" % [t.name, int(b.tech_t / t.time * 100)]
			else:
				html += "\nNow in the %s." % Defs.AGE_NAMES[sim.age]
			for id in Defs.TECH_ORDER:
				var t: Dictionary = Defs.TECHS[id]
				if sim.techs.has(id) or (t.has("to_age") and t.to_age != sim.age + 1):
					continue
				var why := sim.why_not_tech(b, id)
				buttons.append(["%s %s" % [t.name, _cost_str(t.cost)], "__tech:" + id, t.desc + ("\n" + why if why != "" else "")])
		if b.type != "hearth":
			buttons.append(["Demolish", "__demolish", "Refunds half the cost."])
	elif sel.size() == 1 and sel[0] is Sim.Unit:
		var u: Sim.Unit = sel[0]
		var nxt := ""
		if u.rank + 1 < Defs.RANKS.size():
			nxt = " (%s at %d)" % [Defs.RANKS[u.rank + 1].name, Defs.RANKS[u.rank + 1].kills]
		html = "[color=#ffcf6a][b]%s[/b][/color]  [color=#ffd36a]%s[/color]\nHP %d/%d · Damage %d\nKills %d%s\n%s" % [u.d.name, Defs.RANKS[u.rank].name,
			ceili(u.hp), ceili(u.max_hp), roundi(sim.dmg_of(u)), u.kills, nxt, u.d.get("desc", "")]
		if u == sim.hero:
			html = "[color=#ffcf6a][b]Ember Warden[/b][/color]  [color=#ffd36a]Level %d[/color]\nHP %d/%d · Damage %d\nYour hero. Levels up from kills nearby." % [sim.hero_lvl,
				ceili(u.hp), ceili(u.max_hp), roundi(sim.dmg_of(u))]
			for ab in [["burst", "Burst", Defs.BURST, "hero_burst"], ["rally", "Rally", Defs.RALLY, "hero_rally"]]:
				var why := sim.why_not_ability(ab[0])
				var cd: float = sim.burst_cd if ab[0] == "burst" else sim.rally_cd
				buttons.append(["%s (%s) %dm%s" % [ab[1], Keybinds.key_name(Keybinds.key_of(ab[3])), ab[2].mana, (" · %ds" % ceili(cd)) if cd > 0 else ""],
					"__ab:" + ab[0], why if why != "" else ("Emberburst: scorch every Gloam around the Warden." if ab[0] == "burst" else "Rallying Cry: heal nearby troops and spur them to strike harder.")])
	elif sel.size() > 0:
		var c := {}
		for u in sel:
			c[u.d.name] = c.get(u.d.name, 0) + 1
		var lines := []
		for k in c:
			lines.append("%d× %s" % [c[k], k])
		var vets := sel.filter(func(x): return x is Sim.Unit and x.rank > 0).size()
		if vets > 0:
			lines.append("[color=#ffd36a]%d veteran%s[/color]" % [vets, "s" if vets > 1 else ""])
		html = "[color=#ffcf6a][b]%d selected[/b][/color]\n%s\n[i]Right-click: move (even mid-fight). Right-click an enemy: attack it. Ctrl+right-click: attack-move.[/i]" % [sel.size(), "\n".join(lines)]
	else:
		html = "[color=#ffcf6a][b]Emberhold[/b][/color]\nSelect troops with a drag, or pick a building below."
	var key := html + str(buttons)
	if key == _last_info:
		return
	_last_info = key
	info_text.text = html
	for c in info_buttons.get_children():
		c.queue_free()
	for bt in buttons:
		var btn := Button.new()
		btn.text = bt[0]
		btn.tooltip_text = bt[2]
		btn.focus_mode = Control.FOCUS_NONE
		var id: String = bt[1]
		if id.begins_with("__ab:"):
			btn.pressed.connect(func(): ability_pressed.emit(id.substr(5)))
		elif id.begins_with("__tech:"):
			btn.pressed.connect(func(): research_pressed.emit(id.substr(7)))
		else:
			btn.pressed.connect(func(): demolish_pressed.emit() if id == "__demolish" else train_pressed.emit(id))
		info_buttons.add_child(btn)


func _refresh_minimap() -> void:
	if mini_base == null:
		return
	var img := mini_base.duplicate()
	for b in sim.buildings:
		img.fill_rect(Rect2i(b.tx, b.ty, b.d.w, b.d.h), Color("#ff9a3c") if b.type == "hearth" else Color("#6c8fc4"))
	for u in sim.units:
		var x := int(u.pos.x / Defs.T)
		var y := int(u.pos.y / Defs.T)
		if u.team == Defs.Team.PLAYER:
			img.set_pixel(x, y, Color("#e8ffd0"))
		elif sim.visible_at(u.pos):
			img.set_pixel(x, y, Color("#ff3a3a"))
	for n in sim.nests:   # nests you have found stay marked, even under the fog
		if n.alive:
			var nx := int(n.pos.x / Defs.T)
			var ny := int(n.pos.y / Defs.T)
			if sim.fog_seen[ny * Defs.MW + nx] > 0:
				img.fill_rect(Rect2i(nx - 1, ny - 1, 3, 3), Color(0.6, 1.0, 0.25, 0.99))
	# fog is applied by the minimap shader from the same fog textures the 3D world uses
	# blinking horde warning on the coming side
	if sim.wave_idx < Defs.WAVES.size() and sim.wave_warned[sim.wave_idx] and int(Time.get_ticks_msec() / 300) % 2 == 0:
		var side: String = sim.wave_side[sim.wave_idx]
		var red := Color(1.0, 0.23, 0.23, 0.99)
		if side in ["north", "all"]: img.fill_rect(Rect2i(0, 0, Defs.MW, 2), red)
		if side in ["south", "all"]: img.fill_rect(Rect2i(0, Defs.MH - 2, Defs.MW, 2), red)
		if side in ["west", "all"]: img.fill_rect(Rect2i(0, 0, 2, Defs.MH), red)
		if side in ["east", "all"]: img.fill_rect(Rect2i(Defs.MW - 2, 0, 2, Defs.MH), red)
	# camera frame
	var cr: Rect2i = main.view_rect_tiles()
	_frame(img, cr, Color(1.0, 0.81, 0.42, 0.99))
	if mini_tex == null:
		mini_tex = ImageTexture.create_from_image(img)
		mini_rect.texture = mini_tex
	else:
		mini_tex.update(img)


func _frame(img: Image, r: Rect2i, c: Color) -> void:
	var b := Rect2i(0, 0, Defs.MW, Defs.MH)
	for rr in [Rect2i(r.position.x, r.position.y, r.size.x, 1), Rect2i(r.position.x, r.end.y - 1, r.size.x, 1),
			Rect2i(r.position.x, r.position.y, 1, r.size.y), Rect2i(r.end.x - 1, r.position.y, 1, r.size.y)]:
		var clipped: Rect2i = rr.intersection(b)
		if clipped.has_area():
			img.fill_rect(clipped, c)


func _on_mini_input(e: InputEvent) -> void:
	if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or \
			(e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT):
		var f: Vector2 = e.position / mini_rect.size
		minimap_clicked.emit(Vector2(f.x * Defs.MW * Defs.T, f.y * Defs.MH * Defs.T))


# ---------------------------------------------------------------- settings

var grid_check: CheckBox
var settings_panel: PanelContainer
var help: RichTextLabel
var goal: RichTextLabel
var diff_row: HBoxContainer
var hero_text: RichTextLabel


## The help box always lists the keys as currently bound.
func help_refresh() -> void:
	if help == null:
		return
	var k := func(a): return Keybinds.key_name(Keybinds.key_of(a))
	var pan: String = k.call("pan_up") + k.call("pan_left") + k.call("pan_down") + k.call("pan_right")
	help.text = "[color=#b9a888]%s/arrows/edges: pan · wheel: zoom\nL-drag: select · double-click: all of a type\nR-click: move / attack\nCtrl+R-click: attack-move\nBuild keys on each button · shift: keep building\n%s: all troops · %s: demolish · %s: cancel\n%s: pause · %s: speed · %s: music · %s: grid · %s: fps\n%s: hero · %s / %s: hero abilities · %s: idle troops[/color]" % [
		pan, k.call("all_troops"), k.call("demolish"), k.call("cancel"), k.call("pause"),
		k.call("speed"), k.call("music"), k.call("grid"), k.call("fps"),
		k.call("hero"), k.call("hero_burst"), k.call("hero_rally"), k.call("idle")]
	if grid_check:
		grid_check.text = "Always show the tile grid (%s)" % k.call("grid")
var key_buttons := {}
var capturing := ""   # action waiting for its new key


func _refresh_keys() -> void:
	for a in key_buttons:
		key_buttons[a].text = "press a key…" if a == capturing else Keybinds.key_name(Keybinds.key_of(a))
	for t in build_buttons:
		var d: Dictionary = Defs.BUILDINGS[t]
		build_buttons[t].text = "%s %s\n%s" % [Keybinds.key_name(Keybinds.key_of("build_" + t)), d.name, _cost_str(d.cost)]
	help_refresh()


## Grabs the next key press while rebinding, before the game sees it.
func _input(e: InputEvent) -> void:
	if capturing == "" or not e is InputEventKey or not e.pressed or e.echo:
		return
	get_viewport().set_input_as_handled()
	if e.keycode != KEY_ESCAPE:
		Keybinds.bind(capturing, e.keycode)
		keys_changed.emit()
	capturing = ""
	_refresh_keys()


## The achievements screen: every achievement by category, earned ones lit, with the point total.
func _build_achievements(parent: Control) -> void:
	ach_panel = _panel(parent, "ach")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	ach_panel.add_child(v)
	var title := Label.new()
	title.text = "Achievements"
	title.add_theme_font_override("font", title_font)
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", GOLD)
	v.add_child(title)
	ach_head = Label.new()
	ach_head.add_theme_color_override("font_color", Color("#e6d6b4"))
	v.add_child(ach_head)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(640, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	ach_list = VBoxContainer.new()
	ach_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(ach_list)
	var close := Button.new()
	close.text = "Back"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(160, 36)
	close.pressed.connect(func(): ach_panel.visible = false)
	v.add_child(close)
	ach_panel.visible = false


func show_achievements() -> void:
	for c in ach_list.get_children():
		c.queue_free()
	var got := 0
	for a in Achievements.LIST:
		if unlocked_ach.has(a.id):
			got += 1
	ach_head.text = "%d of %d unlocked · %d / %d points" % [got, Achievements.LIST.size(), Achievements.points(unlocked_ach), Achievements.total_points()]
	for cat in Achievements.CAT_ORDER:
		var h := Label.new()
		h.text = cat
		h.add_theme_font_override("font", title_font)
		h.add_theme_font_size_override("font_size", 17)
		h.add_theme_color_override("font_color", GOLD)
		ach_list.add_child(h)
		for a in Achievements.LIST:
			if a.cat != cat:
				continue
			var on := unlocked_ach.has(a.id)
			var row := PanelContainer.new()
			row.add_theme_stylebox_override("panel", _box(Color(0.16, 0.12, 0.06, 0.95) if on else Color(0.06, 0.055, 0.05, 0.9),
				Color("#c9a868") if on else Color("#3a3226")))
			var hb := HBoxContainer.new()
			row.add_child(hb)
			var tl := RichTextLabel.new()
			tl.bbcode_enabled = true
			tl.fit_content = true
			tl.scroll_active = false
			tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tl.text = ("[color=#ffd36a][b]%s[/b][/color]\n[color=#e6d6b4]%s[/color]" if on else "[color=#8a7e6a][b]%s[/b][/color]\n[color=#6e6658]%s[/color]") % [a.name, a.desc]
			hb.add_child(tl)
			var pl := Label.new()
			pl.text = ("%d pts" % a.pts) if on else ("%d pts · locked" % a.pts)
			pl.add_theme_color_override("font_color", Color("#ffd36a") if on else Color("#6e6658"))
			hb.add_child(pl)
			ach_list.add_child(row)
	ach_panel.visible = true
	ach_panel.move_to_front()
	call_deferred("_layout")


## A short gold banner when an achievement unlocks mid-game.
func achievement_toast(id: String) -> void:
	var a := Achievements.by_id(id)
	say("Achievement unlocked: %s (+%d pts)" % [a.name, a.pts], Color("#ffd36a"))


func _build_settings(parent: Control) -> void:
	var holder := Control.new()  # sized wrapper so the button sits in the layout like a panel
	var btn := Button.new()
	btn.text = "Settings"
	btn.focus_mode = Control.FOCUS_NONE
	holder.add_child(btn)
	holder.custom_minimum_size = btn.get_combined_minimum_size()
	parent.add_child(holder)
	panels["settings_btn"] = holder
	var mh := Control.new()
	var mb := Button.new()
	mb.text = "Menu"
	mb.tooltip_text = "Pause and open the menu (Esc with nothing selected)"
	mb.focus_mode = Control.FOCUS_NONE
	mb.pressed.connect(func(): menu_requested.emit())
	mh.add_child(mb)
	mh.custom_minimum_size = mb.get_combined_minimum_size()
	parent.add_child(mh)
	panels["menu_btn"] = mh
	settings_panel = _panel(parent, "settings")
	var v := VBoxContainer.new()
	settings_panel.add_child(v)
	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_override("font", title_font)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", GOLD)
	v.add_child(title)
	grid_check = CheckBox.new()
	grid_check.text = "Always show the tile grid (G)"
	grid_check.tooltip_text = "When off, the grid shows only while you place a building."
	grid_check.focus_mode = Control.FOCUS_NONE
	grid_check.toggled.connect(func(on): setting_changed.emit("always_grid", on))
	v.add_child(grid_check)
	var kt := Label.new()
	kt.text = "Key bindings"
	kt.add_theme_font_override("font", title_font)
	kt.add_theme_font_size_override("font_size", 15)
	kt.add_theme_color_override("font_color", GOLD)
	v.add_child(kt)
	var hint := Label.new()
	hint.text = "Click a key, then press the new one (Esc cancels).\nArrow keys always pan; Backspace always demolishes."
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color("#b9a888"))
	v.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for a in Keybinds.actions():
		var l := Label.new()
		l.text = Keybinds.label(a)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 14)
		grid.add_child(l)
		var kb := Button.new()
		kb.custom_minimum_size = Vector2(96, 0)
		kb.focus_mode = Control.FOCUS_NONE
		kb.pressed.connect(func():
			capturing = a
			_refresh_keys())
		grid.add_child(kb)
		key_buttons[a] = kb
	var row := HBoxContainer.new()
	v.add_child(row)
	var reset := Button.new()
	reset.text = "Reset keys"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func():
		Keybinds.reset()
		capturing = ""
		_refresh_keys()
		keys_changed.emit())
	row.add_child(reset)
	var close := Button.new()
	close.text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func():
		capturing = ""
		settings_panel.visible = false)
	row.add_child(close)
	settings_panel.visible = false
	_refresh_keys()
	btn.pressed.connect(func(): settings_panel.visible = not settings_panel.visible)


func set_settings(s: Dictionary) -> void:
	grid_check.set_pressed_no_signal(s.get("always_grid", false))
	set_worlds_unlocked(int(s.get("worlds_unlocked", 1)))
	select_difficulty(s.get("difficulty", "normal"))


## Worlds open one by one: a locked one says which world to win first.
func set_worlds_unlocked(n: int) -> void:
	var btns := world_row.get_children()
	for k in btns.size():
		var id: String = Defs.WORLD_ORDER[k]
		var wd: Dictionary = Defs.WORLDS[id]
		var open := k < n
		btns[k].disabled = not open
		var rec: Dictionary = main.settings.records.get(id, {}) if main else {}
		var marks: int = rec.get("marks", []).count(true)
		btns[k].text = ("%s\n%d/3 marks · best %d" % [wd.name, marks, rec.get("score", 0)]) if open else "Locked: " + wd.name
		btns[k].tooltip_text = wd.desc if open else "Survive the Gloamtide in %s to unlock." % Defs.WORLDS[Defs.WORLD_ORDER[k - 1]].name
		if not open and btns[k].button_pressed:
			select_world("vale")


func select_difficulty(id: String) -> void:
	for c in diff_row.get_children():
		c.set_pressed_no_signal(c.get_index() == Defs.DIFF_ORDER.find(id))


func select_world(id: String) -> void:
	for c in world_row.get_children():
		c.set_pressed_no_signal(c.get_index() == Defs.WORLD_ORDER.find(id))
	world_desc.text = Defs.WORLDS[id].desc
	_refresh_keys()
