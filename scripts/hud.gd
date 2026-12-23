extends CanvasLayer
## The whole HUD, built in code: resource bar, clock, build bar, info panel, minimap, messages, title screen.

signal build_pressed(type: String)
signal train_pressed(type: String)
signal research_pressed(id: String)
signal tech_cancel_pressed(idx: int)
signal keys_changed
signal resume_pressed
signal menu_requested
signal god_pressed
signal hero_clicked
signal ability_pressed(id: String)
signal abandon_pressed
signal quit_pressed
signal demolish_pressed
signal repair_pressed
signal revive_pressed
signal continue_pressed
signal begin_pressed
signal save_quit_pressed
signal cancel_pressed(building_id: int, index: int)
signal selection_cell_clicked(index: int, shift: bool, ctrl: bool)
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
var info_buttons: HFlowContainer
var info_hp: ProgressBar
var queue_box: VBoxContainer
var boss_name: Label
var boss_bar: ProgressBar
var queue_label: Label
var queue_slots: HBoxContainer
var queue_bar: ProgressBar
var _queue_key := ""
var info_hp_fill: StyleBoxFlat
var build_buttons := {}
var build_grid: GridContainer
var tab_buttons: Array[Button] = []
var build_tab := 0
var boss_mark: Control
var _last_placing := ""
var sel_grid: HFlowContainer
var _sel_key := ""
const SEL_MAX := 36   # portraits shown for a big selection; the rest is a "+N" cell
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
var intro_row: HBoxContainer
var ach_panel: AchView
var best_stats := {}
var page := "menu"
var has_save := false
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

	top = _rich(root, "top", 760)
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

	# build menu: bottom right, next to the minimap, one tab per kind of building
	var bar_panel := _panel(root, "bar")
	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 4)
	bar_panel.add_child(bvb)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 3)
	bvb.add_child(tabs)
	var group := ButtonGroup.new()
	for i in Defs.BUILD_TABS.size():
		var tb := Button.new()
		tb.text = Defs.BUILD_TABS[i][0]
		tb.toggle_mode = true
		tb.button_group = group
		tb.button_pressed = i == 0
		tb.focus_mode = Control.FOCUS_NONE
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.add_theme_font_size_override("font_size", 13)
		tb.pressed.connect(func(): show_build_tab(i))
		tabs.add_child(tb)
		tab_buttons.append(tb)
	build_grid = GridContainer.new()
	build_grid.columns = 4
	build_grid.add_theme_constant_override("h_separation", 2)
	build_grid.add_theme_constant_override("v_separation", 2)
	bvb.add_child(build_grid)
	var bw := 60.0
	for t in Defs.BUILD_ORDER:
		var d: Dictionary = Defs.BUILDINGS[t]
		# wide enough for the longest word, so names never break mid-word ("Woodcut-ter")
		for word in ("%s %s" % [d.key, d.name]).split(" "):
			bw = maxf(bw, ceilf(body_font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x) + 16.0)
	for t in Defs.BUILD_ORDER:
		var d: Dictionary = Defs.BUILDINGS[t]
		var b := Button.new()
		b.text = "%s %s\n%s" % [d.key, d.name, _cost_str(d.cost)]
		b.autowrap_mode = TextServer.AUTOWRAP_WORD
		b.custom_minimum_size = Vector2(bw, 66)
		b.tooltip_text = d.desc + ("\nNeeds the %s." % Defs.AGE_NAMES[d.age] if d.get("age", 1) > 1 else "")
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func(): build_pressed.emit(t))
		build_buttons[t] = b
	# the grid is two rows tall whatever the tab, so the panel never jumps
	var rows := 1
	for tab in Defs.BUILD_TABS:
		rows = maxi(rows, ceili(tab[1].size() / float(build_grid.columns)))
	# fixed size whatever the tab, so the panel never jumps
	build_grid.custom_minimum_size = Vector2(build_grid.columns * bw + (build_grid.columns - 1) * 2, rows * 66 + (rows - 1) * 2)
	show_build_tab(0)

	# boss bar
	var bp := _panel(root, "boss")
	bp.add_theme_stylebox_override("panel", _box(Color(0.06, 0.08, 0.04, 0.94), Color("#7aa83a")))
	var bv := VBoxContainer.new()
	bp.add_child(bv)
	boss_name = Label.new()
	boss_name.add_theme_font_override("font", title_font)
	boss_name.add_theme_font_size_override("font_size", 18)
	boss_name.add_theme_color_override("font_color", Color("#c6ff6a"))
	boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(boss_name)
	boss_bar = ProgressBar.new()
	boss_bar.show_percentage = false
	boss_bar.custom_minimum_size = Vector2(520, 14)
	var bbg := StyleBoxFlat.new()
	bbg.bg_color = Color("#141a0e")
	var bfill := StyleBoxFlat.new()
	bfill.bg_color = Color("#8ad43a")
	boss_bar.add_theme_stylebox_override("background", bbg)
	boss_bar.add_theme_stylebox_override("fill", bfill)
	bv.add_child(boss_bar)
	bp.visible = false

	# hero portrait strip: click to select, double-press H to jump
	hero_text = _rich(root, "hero", 218)
	hero_text.add_theme_font_size_override("normal_font_size", 13)
	panels.hero.tooltip_text = "Ember Warden: click to select (H). E: Emberburst, C: Rallying Cry."
	panels.hero.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT: hero_clicked.emit())

	# info panel
	# selection / command panel: bottom centre, above the build bar, big enough to read at a glance
	var info_panel := _panel(root, "info")
	info_panel.add_theme_stylebox_override("panel", _box(Color(0.07, 0.065, 0.06, 0.94), Color("#8a6e48")))
	info_panel.custom_minimum_size = Vector2(580, 0)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 6)
	info_panel.add_child(iv)
	info_text = RichTextLabel.new()
	info_text.bbcode_enabled = true
	info_text.fit_content = true
	info_text.scroll_active = false
	info_text.custom_minimum_size = Vector2(564, 0)
	info_text.add_theme_font_size_override("normal_font_size", 16)
	info_text.add_theme_font_size_override("bold_font_size", 20)
	iv.add_child(info_text)
	# a portrait per selected unit with its health, like the big RTS games
	sel_grid = HFlowContainer.new()
	sel_grid.add_theme_constant_override("h_separation", 3)
	sel_grid.add_theme_constant_override("v_separation", 3)
	sel_grid.visible = false
	iv.add_child(sel_grid)
	info_hp = ProgressBar.new()
	info_hp.show_percentage = false
	info_hp.custom_minimum_size = Vector2(564, 10)
	var hb := StyleBoxFlat.new()
	hb.bg_color = Color("#1a1512")
	hb.set_corner_radius_all(3)
	info_hp.add_theme_stylebox_override("background", hb)
	info_hp_fill = StyleBoxFlat.new()
	info_hp_fill.bg_color = Color("#7bea5a")
	info_hp_fill.set_corner_radius_all(3)
	info_hp.add_theme_stylebox_override("fill", info_hp_fill)
	iv.add_child(info_hp)
	queue_box = VBoxContainer.new()
	queue_box.add_theme_constant_override("separation", 4)
	queue_label = Label.new()
	queue_label.add_theme_font_size_override("font_size", 14)
	queue_label.add_theme_color_override("font_color", Color("#c9b48a"))
	queue_box.add_child(queue_label)
	queue_slots = HBoxContainer.new()
	queue_slots.add_theme_constant_override("separation", 6)
	queue_box.add_child(queue_slots)
	queue_box.visible = false
	iv.add_child(queue_box)
	info_buttons = HFlowContainer.new()
	info_buttons.add_theme_constant_override("h_separation", 6)
	info_buttons.add_theme_constant_override("v_separation", 6)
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
	# a skull where the Gloamtide's boss is, fog or not (drawn over the map, not into it)
	boss_mark = Control.new()
	boss_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_mark.size = Vector2(18, 18)
	boss_mark.visible = false
	boss_mark.draw.connect(func():
		var c := Vector2(9, 8)
		boss_mark.draw_circle(c, 8.5, Color(0, 0, 0, 0.75))
		boss_mark.draw_circle(c + Vector2(0, -1), 6.5, Color("#f2ead8"))
		boss_mark.draw_rect(Rect2(c.x - 4, c.y + 3, 8, 4), Color("#f2ead8"))
		boss_mark.draw_circle(c + Vector2(-2.6, -1), 1.9, Color("#1a0a0a"))
		boss_mark.draw_circle(c + Vector2(2.6, -1), 1.9, Color("#1a0a0a"))
		boss_mark.draw_rect(Rect2(c.x - 0.8, c.y + 2, 1.6, 1.6), Color("#1a0a0a"))
		for k in 3:
			boss_mark.draw_line(Vector2(c.x - 2.5 + k * 2.5, c.y + 4.5), Vector2(c.x - 2.5 + k * 2.5, c.y + 7), Color("#1a0a0a"), 1.0))
	mini_rect.add_child(boss_mark)

	# title / end overlay
	overlay = ColorRect.new()
	overlay.color = Color(0.03, 0.02, 0.05, 0.7)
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
	world_row.add_theme_constant_override("separation", 12)
	ov.add_child(world_row)
	for id in Defs.WORLD_ORDER:
		world_row.add_child(_world_card(id))
	world_info = _world_info_panel(ov)
	world_desc = _label(ov, 20, Color("#d8c8a4"))
	world_desc.text = ""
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
	intro_row = _button_row(ov, [["Back", func(): show_play()], ["Begin", func(): begin_pressed.emit()]])
	end_play = end_row.get_child(0)
	menu_box = VBoxContainer.new()
	menu_box.alignment = BoxContainer.ALIGNMENT_CENTER
	menu_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	menu_box.add_theme_constant_override("separation", 10)
	ov.add_child(menu_box)
	_build_settings(root)
	_build_achievements(root)
	show_title()
	_layout()
	get_viewport().size_changed.connect(_layout)


## Places every panel by hand from the viewport size (robust at any window size).
## Shows one tab of the build menu.
func show_build_tab(i: int) -> void:
	build_tab = i
	for c in build_grid.get_children():
		build_grid.remove_child(c)
	for t in Defs.BUILD_TABS[i][1]:
		build_grid.add_child(build_buttons[t])
	for j in tab_buttons.size():
		tab_buttons[j].set_pressed_no_signal(j == i)


func _tab_of(t: String) -> int:
	for i in Defs.BUILD_TABS.size():
		if t in Defs.BUILD_TABS[i][1]:
			return i
	return -1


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
			"boss": p.position = Vector2((vs.x - sz.x) / 2, 50)
			"clock": p.position = Vector2(vs.x - sz.x - 6, 6)
			"help": p.position = Vector2(6, 44)
			"goal": p.position = Vector2(6, 44 + panels.help.get_combined_minimum_size().y + 6)
			"bar": p.position = Vector2(vs.x - 6 - panels.mini.get_combined_minimum_size().x - 6 - sz.x, vs.y - sz.y - 6)
			"hero": p.position = Vector2(6, vs.y - sz.y - 6)
			"mini": p.position = Vector2(vs.x - sz.x - 6, vs.y - sz.y - 6)
			"settings": p.position = ((vs - sz) / 2).floor()
			"overlay_box": p.position = (vs - sz) / 2
			"ach": p.position = (vs - sz) / 2
			"menu_btn": p.position = Vector2(vs.x - sz.x - 6, 6 + panels.clock.get_combined_minimum_size().y + 6)
			"god_btn": p.position = Vector2(vs.x - sz.x - 6 - panels.menu_btn.get_combined_minimum_size().x - 6, 6 + panels.clock.get_combined_minimum_size().y + 6)
	# the selection panel fills the bottom left, between the hero portrait and the build menu
	var ip: Control = panels.info
	var left: float = 6 + panels.hero.get_combined_minimum_size().x + 6
	var room: float = panels.bar.position.x - 6 - left
	var w := clampf(room - 16, 380, 564)
	if absf(info_text.custom_minimum_size.x - w) > 0.5:
		info_text.custom_minimum_size.x = w
		info_hp.custom_minimum_size.x = w
		ip.custom_minimum_size.x = w + 16
		ip.reset_size()
	var isz := ip.get_combined_minimum_size()
	ip.position = Vector2(left, vs.y - isz.y - 6).floor()
	log_box.position = Vector2((vs.x - 600) / 2, 56 + (64 if panels.boss.visible else 0))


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
	b.custom_minimum_size = Vector2(300, 48)
	b.add_theme_font_override("font", title_font)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(cb)
	return b


## Shows one overlay page: "menu" (main menu), "play" (world picker), "pause", "end".
var quit_confirm := false   # the pause menu is asking "really quit?"
func _show_page(p: String) -> void:
	if p != "pause":
		quit_confirm = false
	page = p
	overlay.visible = true
	overlay_body.visible = p != "menu" and p != "pause"
	intro_row.visible = p == "intro"
	world_row.visible = p == "play"
	world_desc.visible = p == "menu"
	world_info.visible = p == "play"
	diff_row.visible = p == "play"
	play_row.visible = p == "play"
	end_row.visible = p == "end"
	menu_box.visible = p == "menu" or p == "pause"
	overlay_go.visible = p == "menu"
	for c in menu_box.get_children():
		c.queue_free()
	var items := []
	if p == "menu":
		items = [["Continue", func(): continue_pressed.emit()]] if has_save else []
		items += [["New run" if has_save else "Play", func(): show_play()], ["Achievements", func(): show_achievements()],
			["Settings", func(): settings_panel.visible = not settings_panel.visible], ["Quit", func(): quit_pressed.emit()]]
	elif p == "pause" and quit_confirm:
		overlay_title.text = "Quit Emberhold?"
		overlay_body.text = "Your run is saved first: pick Continue in the main menu to carry on."
		overlay_body.visible = true
		items = [["Save and quit", func(): quit_confirm = false; quit_pressed.emit()],
			["Back", func(): quit_confirm = false; show_pause()]]
	elif p == "pause":
		items = [["Resume", func(): resume_pressed.emit()], ["Achievements", func(): show_achievements()],
			["Settings", func(): settings_panel.visible = not settings_panel.visible], ["Save and quit to menu", func(): save_quit_pressed.emit()],
			["Abandon run", func(): abandon_pressed.emit()],
			["Quit game", func(): quit_confirm = true; _show_page("pause")]]
	for it in items:
		menu_box.add_child(_big_button(it[0], it[1]))
	_set_game_hud(p == "pause")
	call_deferred("_layout")


## A chapter's opening card: its title, the story so far, and what this land asks of you.
func show_intro(world_id: String) -> void:
	var ch: Dictionary = Defs.CAMPAIGN.get(world_id, {})
	if ch.is_empty():
		begin_pressed.emit()
		return
	overlay_title.text = ch.title
	overlay_title.add_theme_color_override("font_color", Color("#c9a868"))
	var bonus: String = ch.bonus.text % ch.bonus.goal if ch.bonus.text.contains("%d") else ch.bonus.text
	overlay_body.text = "%s  ·  %s\n\n%s\n\nObjective: survive until the Gloamtide breaks.\nChapter bonus: %s." % [
		ch.chapter.to_upper(), Defs.WORLDS[world_id].name, ch.intro, bonus]
	_show_page("intro")


func show_pause() -> void:
	overlay_title.text = "Paused"
	overlay_title.add_theme_color_override("font_color", Color("#c9a868"))
	_show_page("pause")


const STORY := "The Gloam came up out of the salt marshes and swallowed the river towns. Your caravan carries the last Ember-Hearth. Light it, raise a stockade, and gather an order of swordsmen, paladins, archers, mages and clerics. Every few minutes the Gloam marches on the light. When the Gloamtide rolls in, everything left out there comes at once.\n\nBuild only inside the hearth's warm glow (Lanterns spread it). Cottages house colonists who pay taxes and staff your work-sheds. Farms on fertile grass and Fisher's Huts by the water feed them. Busy buildings and fighting make noise that draws the Gloam. Research at a Lorehall to reach the Age of Stone and then the Age of Arcana, where magic awaits. Gloam Nests glow green in the wilds: raze them for plunder, but they spit out defenders while you attack. If the Gloam breaks into a Cottage, the people inside rise as more of it. Survive to unlock the next world."


func show_play() -> void:
	overlay_title.text = "Choose your land"
	overlay_body.text = "Light the last Ember-Hearth and hold it until the Gloamtide breaks. Survive a land to open the next."
	_show_page("play")
	_show_world_info(world_pick)


func show_title() -> void:
	overlay.visible = true
	overlay_title.add_theme_color_override("font_color", Color("#c9a868"))
	_show_page("menu")
	overlay_go.text = "%d / %d achievement points" % [Achievements.points(unlocked_ach), Achievements.total_points()]
	overlay_title.text = "Emberhold"
	world_desc.text = "Hold the last light against the endless Gloam"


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
		if r.has("bonus"):
			t += "\nChapter bonus: %s %s" % ["[x]" if r.bonus[0] >= r.bonus[1] else "[  ]", r.bonus[2]]
		if win and Defs.CAMPAIGN.has(sim.map.world):
			t = Defs.CAMPAIGN[sim.map.world].outro + "\n\n" + t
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
	_set_game_hud(true)


const GAME_PANELS := ["top", "clock", "help", "goal", "bar", "info", "mini", "hero", "menu_btn", "god_btn"]


## The in-game panels hide behind the main menu, world picker and end screen (not the pause menu).
var _game_hud := false
var god_btn: Button


func started_hud() -> bool:
	return _game_hud


func _set_game_hud(on: bool) -> void:
	_game_hud = on
	_last_info = ""
	for k in GAME_PANELS:
		if panels.has(k):
			panels[k].visible = on
	log_box.visible = on


# ---------------------------------------------------------------- messages

func say(text: String, col := INK) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_font_override("font", title_font)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color.BLACK)
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_box.add_child(l)
	log_box.move_child(l, 0)
	while log_box.get_child_count() > 3:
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
	if god_btn != null:
		god_btn.set_pressed_no_signal(sim.sees_all())
		god_btn.tooltip_text = "God mode: show the whole map (%s). Click again to bring the fog back." % Keybinds.key_name(Keybinds.key_of("god"))
	_refresh_boss()
	var s := sim.stats()
	var r := sim.res
	var free_w: int = s.workers - s.used
	var free_f: int = s.food - s.eat
	var cap := sim.storage()
	top.text = "Gold %s   Wood %s   Stone %s   Mana %s   Colonists [color=#ffcf6a]%d[/color]   Workers [color=%s]%d/%d[/color]   Food [color=%s]%d/%d[/color]   Noise [color=%s]%d[/color]" % [
		_stock(r.gold, cap.gold), _stock(r.wood, cap.wood), _stock(r.stone, cap.stone), _stock(int(r.mana), cap.mana, "#b98cff"), s.pop, "#ff6a5a" if free_w <= 0 else "#ffcf6a", free_w, s.workers,
		"#ff6a5a" if free_f <= 0 else "#ffcf6a", free_f, s.food, _noise_col(sim.colony_noise()), sim.colony_noise()]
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
		b.button_pressed = main.placing == t or Defs.BUILDINGS[main.placing].get("turned_of", "") == t if main.placing != "" else false
	# picking a building (hotkey) shows its tab once; after that the player may browse other tabs
	var pl: String = Defs.BUILDINGS[main.placing].get("turned_of", main.placing) if main.placing != "" else ""
	if pl != _last_placing and pl != "" and _tab_of(pl) not in [-1, build_tab]:
		show_build_tab(_tab_of(pl))
	_last_placing = pl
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
	if not h.alive and sim.hero_dead_t <= 0.0:
		hero_text.text = "[color=#ffcf6a][b]Ember Warden[/b][/color]  Lv %d" % sim.hero_lvl
		return
	if not h.alive:
		hero_text.text = "[color=#ffcf6a][b]Ember Warden[/b][/color]  Lv %d\n[color=#ff6a5a]Fallen. Rises in %d s[/color] · revive now at the Hearth (%dg)" % [sim.hero_lvl, ceili(sim.hero_dead_t), sim.revive_cost()]
		return
	var nx := sim.hero_xp_next()
	var xp := ("XP %d/%d" % [sim.hero_xp, nx]) if nx > 0 else "max level"
	var ab := func(id: String, key: String, name: String) -> String:
		var why := sim.why_not_ability(id)
		var a: Dictionary = Defs.BURST if id == "burst" else Defs.RALLY
		var cd: float = sim.burst_cd if id == "burst" else sim.rally_cd
		var tail := (" %ds" % ceili(cd)) if cd > 0 else (" Lv%d" % a.level if sim.hero_lvl < a.get("level", 1) else "")
		var txt := "%s %s [color=#9fc4ff]%d[/color]%s" % [k.call(key), name, a.mana, tail]
		return ("[color=#ffd36a]%s[/color]" % txt) if why == "" else ("[color=#7e7462]%s[/color]" % txt)
	# the Warden casts from the colony's mana pool (Mana Wells fill it); he heals slowly by himself
	var regen: float = h.d.get("regen", 0.0)
	hero_text.text = "[color=#ffcf6a][b]Ember Warden[/b][/color]  Lv %d · %s\nHP %d/%d [color=#7bea5a]+%d/s[/color] · [color=#9fc4ff]Mana %d[/color]\n%s   %s" % [
		sim.hero_lvl, xp, ceili(h.hp), ceili(h.max_hp), roundi(regen), sim.res.mana,
		ab.call("burst", "hero_burst", "Burst"), ab.call("rally", "hero_rally", "Rally")]


static func _noise_col(n: int) -> String:
	return "#9dd06a" if n < 12 else ("#ffcf6a" if n < 28 else "#ff6a5a")


func _refresh_goal() -> void:
	if overlay.visible and page != "pause":
		panels.goal.visible = false
		return
	panels.goal.visible = true
	var t := ""
	if sim.objective < Defs.OBJECTIVES.size():
		var o: Dictionary = Defs.OBJECTIVES[sim.objective]
		var rw := _cost_str(o.reward) if not o.reward.is_empty() else "victory"
		t = "[color=#c9a868]GOAL %d/%d[/color]  %s\n[color=#b9a888]Reward: %s[/color]" % [sim.objective + 1, Defs.OBJECTIVES.size(), o.text, rw]
	var cb := sim.chapter_bonus()
	if cb[1] > 0:
		var ch: Dictionary = Defs.CAMPAIGN[sim.map.world]
		t += ("\n" if t != "" else "") + "[color=#c9a868]%s[/color]  %s  [color=%s]%d/%d[/color]" % [ch.chapter.to_upper(), cb[2], "#9fdc7a" if cb[0] >= cb[1] else "#b9a888", cb[0], cb[1]]
	goal.text = t


func _refresh_info() -> void:
	var html := ""
	var buttons := []
	var sel: Array = main.selected
	if main.placing != "":
		var d: Dictionary = Defs.BUILDINGS[main.placing]
		var why := sim.why_not(main.placing)
		html = "[color=#ffcf6a][b]%s[/b][/color]\n%s\n[i]%s[/i]" % [d.name, d.desc, why if why != "" else "Click inside the warm glow."]
		if d.has("gate"):
			html += "\n[color=#9fd0ff]Tab, R or middle click: turn the gate[/color]"
		var nz: int = Defs.NOISE.get(main.placing, 0)
		if nz > 0:
			html += "\n[color=#ff8a6a]Noise %d: draws Gloam from %d tiles[/color]" % [nz, int(Defs.noise_radius(nz))]
	elif sel.size() == 1 and sel[0] is Sim.Building:
		var b: Sim.Building = sel[0]
		html = "[color=#ffcf6a][b]%s[/b][/color]\nHP %d/%d\n%s" % [b.d.name, ceili(b.hp), b.max_hp, b.d.desc]
		if Defs.NOISE.get(b.type, 0) > 0:
			html += "\n[color=#ff8a6a]Noise %d[/color]" % Defs.NOISE[b.type]
		if b.d.has("gather") and b.d.res == "food":
			html += "\nFeeds +%d food (from the water around it)" % b.yield_amt
		elif b.d.has("gather"):
			html += "\nYield +%d %s / %ds" % [b.yield_amt, b.d.res, int(Defs.ECON_TICK)]
		if b.d.has("field"):
			html += "\nFeeds +%d food (from its fertile grass)" % b.yield_amt
		if b.type == "hearth" or b.d.get("store", false):
			var st := sim.storage()
			html += "\nThe colony can store %d gold, %d wood, %d stone, %d mana" % [st.gold, st.wood, st.stone, st.mana]
		if b.d.get("ley", false):
			html += "\nDraws +%d mana from the ley line" % sim.mana_of(b)
		if not b.built():
			html += "\n[color=#9fd0ff]Under construction: %d%% · %ds left[/color]\nDoes nothing until it's finished, and takes extra damage." % [int(b.progress() * 100), ceili(b.build_left)]
		elif b.d.has("trains"):
			for t in b.d.trains:
				var why_t := sim.why_not(t)
				buttons.append(["%s\n%s" % [Defs.UNITS[t].name, _cost_str(Defs.UNITS[t].cost)], t,
					Defs.UNITS[t].desc + ("\n" + why_t if why_t != "" else ""), why_t != ""])
		if b.d.get("research", false) and b.built():
			if b.tech != "":
				var t: Dictionary = Defs.TECHS[b.tech]
				html += "\nResearching: %s (%d%%)" % [t.name, int(b.tech_t / t.time * 100)]
				if not b.tech_queue.is_empty():
					html += "\n[color=#b9a888]Next: %s[/color]" % ", ".join(b.tech_queue.map(func(q): return Defs.TECHS[q].name))
			else:
				html += "\nNow in the %s." % Defs.AGE_NAMES[sim.age]
			var plan: int = sim.planned_age()
			for id in Defs.TECH_ORDER:
				var t: Dictionary = Defs.TECHS[id]
				if sim.techs.has(id) or sim.researching(id) or (t.has("to_age") and t.to_age != plan + 1):
					continue
				var why := sim.why_not_tech(b, id)
				buttons.append(["%s %s" % [t.name, _cost_str(t.cost)], "__tech:" + id, t.desc + ("\n" + why if why != "" else "")])
			var all: Array = ([b.tech] if b.tech != "" else []) + Array(b.tech_queue)
			for i in all.size():
				buttons.append(["Cancel %s" % Defs.TECHS[all[i]].name, "__tcancel:%d" % i, "Cancel this research for a full refund."])
		if not b.built():
			pass
		elif b.repairing:
			html += "\n[color=#9fdc7a]Repairing… (%d%%)[/color]" % int(b.hp / b.max_hp * 100)
			buttons.append(["Stop repair (%s)" % Keybinds.key_name(Keybinds.key_of("repair")), "__repair", "Stop the repairs."])
		elif b.hp < b.max_hp - 0.5:
			var why := sim.why_not_repair(b)
			buttons.append(["Repair (%s) %s" % [Keybinds.key_name(Keybinds.key_of("repair")), _cost_str(sim.repair_cost(b))], "__repair",
				"Builders patch it back to full health over %ds. Pauses while it's under attack.%s" % [int(Defs.REPAIR_TIME), ("\n" + why) if why != "" else ""]])
		if b.type == "hearth" and sim.hero != null and not sim.hero.alive:
			var why_r := sim.why_not_revive()
			buttons.append(["Revive Warden %dg" % sim.revive_cost(), "__revive",
				"Bring the Ember Warden back now instead of waiting %ds.%s" % [ceili(sim.hero_dead_t), ("\n" + why_r) if why_r != "" else ""]])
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
	elif sel.size() > 1 and sel.all(func(x): return x is Sim.Building):
		_multi_building_info(sel, buttons)
		html = _multi_html
	# a group of units: the portraits say it all (see _refresh_sel_grid)
	_refresh_sel_grid(sel if sel.size() > 1 and main.placing == "" and not sel.all(func(x): return x is Sim.Building) else [])
	var hp_f := -1.0
	if sel.size() == 1 and main.placing == "":
		hp_f = sel[0].hp / maxf(sel[0].max_hp, 1.0)
	var show := html != "" or sel_grid.visible
	if panels.info.visible != (show and started_hud()):
		panels.info.visible = show and started_hud()
	info_hp.visible = hp_f >= 0.0
	if hp_f >= 0.0:
		info_hp.value = hp_f * 100.0
		info_hp_fill.bg_color = Color("#7bea5a") if hp_f > 0.5 else (Color("#ffcf6a") if hp_f > 0.25 else Color("#ff4a3a"))
	var qb: Sim.Building = sel[0] if sel.size() == 1 and sel[0] is Sim.Building and sel[0].d.has("trains") and sel[0].built() and main.placing == "" else null
	_refresh_queue(qb)
	# Only rebuild the buttons when the set of buttons changes. A research percentage or a
	# tooltip that ticks along just updates in place, so the panel doesn't jump up and down.
	var bkey := []
	for bt in buttons:
		bkey.append([bt[0], bt[1], bt.size() > 3 and bt[3]])
	var key := str(bkey) + str(hp_f >= 0.0)
	if info_text.text != html:
		var relayout := info_text.text.count("\n") != html.count("\n") or (info_text.text == "") != (html == "")
		info_text.text = html
		info_text.visible = html != ""
		if relayout:
			_layout.call_deferred()
	if key == _last_info:
		var kids := info_buttons.get_children()
		for i in mini(kids.size(), buttons.size()):
			if kids[i].tooltip_text != buttons[i][2]:
				kids[i].tooltip_text = buttons[i][2]
		return
	_last_info = key
	for c in info_buttons.get_children():
		info_buttons.remove_child(c)   # out at once, so old and new buttons never stack for a frame
		c.queue_free()
	for bt in buttons:
		var btn := Button.new()
		btn.text = bt[0]
		btn.tooltip_text = bt[2]
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 40)
		btn.add_theme_font_size_override("font_size", 15)
		var id: String = bt[1]
		if not id.begins_with("__") and Defs.UNITS.has(id):   # a troop to train: portrait on top
			btn.icon = _unit_icon(id)
			btn.expand_icon = false
			btn.add_theme_constant_override("icon_max_width", 46)
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			btn.custom_minimum_size = Vector2(96, 92)
			btn.add_theme_font_size_override("font_size", 13)
			if bt.size() > 3 and bt[3]:
				btn.modulate = Color(1, 1, 1, 0.55)
		if id == "__repair":
			btn.pressed.connect(func(): repair_pressed.emit())
			info_buttons.add_child(btn)
			continue
		if id == "__revive":
			btn.pressed.connect(func(): revive_pressed.emit())
			info_buttons.add_child(btn)
			continue
		if id.begins_with("__ab:"):
			btn.pressed.connect(func(): ability_pressed.emit(id.substr(5)))
		elif id.begins_with("__tech:"):
			btn.pressed.connect(func(): research_pressed.emit(id.substr(7)))
		elif id.begins_with("__tcancel:"):
			btn.pressed.connect(func(): tech_cancel_pressed.emit(int(id.substr(10))))
		else:
			btn.pressed.connect(func():
				if id == "__demolish":
					demolish_pressed.emit()
				else:
					train_pressed.emit(id))
		info_buttons.add_child(btn)
	_layout.call_deferred()


var _multi_html := ""
## Several buildings selected (double-click one): totals, plus the actions they share:
## train (spread across barracks), repair all with the total cost, demolish all.
func _multi_building_info(sel: Array, buttons: Array) -> void:
	var c := {}
	var hp := 0.0
	var mx := 0.0
	var queued := 0
	for b in sel:
		c[b.d.name] = c.get(b.d.name, 0) + 1
		hp += b.hp
		mx += b.max_hp
		queued += b.queue.size()
	var lines := []
	for k in c:
		lines.append("%d× %s" % [c[k], k])
	_multi_html = "[color=#ffcf6a][b]%s[/b][/color]\nHP %d/%d in total" % ["  ·  ".join(lines), ceili(hp), int(mx)]
	var trains := []
	for b in sel:
		for t in b.d.get("trains", []):
			if not t in trains:
				trains.append(t)
	if not trains.is_empty():
		var n_tr := sel.filter(func(b): return b.d.has("trains")).size()
		_multi_html += "\nTraining %d · new troops go to the barracks with the shortest queue (%d buildings)" % [queued, n_tr]
		for t in trains:
			var why_t := sim.why_not(t)
			buttons.append(["%s\n%s" % [Defs.UNITS[t].name, _cost_str(Defs.UNITS[t].cost)], t,
				Defs.UNITS[t].desc + ("\n" + why_t if why_t != "" else ""), why_t != ""])
	var damaged := sel.filter(func(b): return b.hp < b.max_hp - 0.5)
	var rkey := Keybinds.key_name(Keybinds.key_of("repair"))
	if not damaged.is_empty():
		if damaged.all(func(b): return b.repairing):
			_multi_html += "\n[color=#9fdc7a]Repairing %d…[/color]" % damaged.size()
			buttons.append(["Stop repairs (%s)" % rkey, "__repair", "Stop repairing all of them."])
		else:
			var total := {}
			for b in damaged:
				if b.repairing:
					continue
				var rc: Dictionary = sim.repair_cost(b)
				for k in rc:
					total[k] = total.get(k, 0) + rc[k]
			var short := ""
			for k in total:
				if sim.res.get(k, 0) < total[k]:
					short = "\nNot enough %s for all of them: as many as you can afford get repaired." % k
			buttons.append(["Repair %d (%s) %s" % [damaged.size(), rkey, _cost_str(total)], "__repair",
				"Builders patch every damaged one back to full health over %ds.%s" % [int(Defs.REPAIR_TIME), short]])
	else:
		_multi_html += "\nAll at full health."
	if not sel.any(func(b): return b.type == "hearth"):
		buttons.append(["Demolish %d" % sel.size(), "__demolish", "Tear them all down. Refunds half the cost of each."])


## The boss bar: the final horde's leader, its name and health, across the top of the screen.
func _refresh_boss() -> void:
	var b = sim.boss
	var on: bool = b != null and b.alive and _game_hud
	if panels.boss.visible != on:
		panels.boss.visible = on
		_layout.call_deferred()
	if on:
		boss_name.text = "%s   %d / %d" % [sim.boss_name(), ceili(b.hp), ceili(b.max_hp)]
		boss_bar.value = b.hp / b.max_hp * 100.0


var _icons := {}
## One portrait per selected unit, with a health bar under it. Click: select only that one;
## Shift-click: drop it; Ctrl-click: keep only that type.
func _refresh_sel_grid(sel: Array) -> void:
	sel_grid.visible = not sel.is_empty()
	var key := ""
	for x in sel:
		key += str(x.get_instance_id()) + ","
	if key != _sel_key:
		_sel_key = key
		for c in sel_grid.get_children():
			c.queue_free()
		for i in mini(sel.size(), SEL_MAX):
			sel_grid.add_child(_sel_cell(sel[i], i))
		if sel.size() > SEL_MAX:
			var more := Label.new()
			more.text = "+%d" % (sel.size() - SEL_MAX)
			more.custom_minimum_size = Vector2(44, 52)
			more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			more.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			more.add_theme_color_override("font_color", Color("#c9b48a"))
			sel_grid.add_child(more)
	# health changes every tick: only the bars are updated
	var cells := sel_grid.get_children()
	for i in mini(sel.size(), SEL_MAX):
		if i >= cells.size() or not cells[i].has_meta("bar"):
			break
		var f: float = sel[i].hp / maxf(sel[i].max_hp, 1.0)
		var bar: ProgressBar = cells[i].get_meta("bar")
		bar.value = f * 100.0
		var fill: StyleBoxFlat = bar.get_theme_stylebox("fill")
		fill.bg_color = Color("#7bea5a") if f > 0.5 else (Color("#ffcf6a") if f > 0.25 else Color("#ff4a3a"))


func _sel_cell(x, i: int) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(44, 52)
	b.focus_mode = Control.FOCUS_NONE
	var icon: Texture2D = _unit_icon(x.type)
	if icon:
		b.icon = icon
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 36)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	else:
		b.text = x.d.name.substr(0, 2)
		b.add_theme_font_size_override("font_size", 14)
	var rank: int = x.rank if x is Sim.Unit else 0
	b.tooltip_text = x.d.name + ((" (%s)" % Defs.RANKS[rank].name) if rank > 0 else "")
	if rank > 0:
		b.add_theme_color_override("font_color", Color("#ffd36a"))
		b.add_theme_stylebox_override("normal", _box(Color(0.16, 0.12, 0.06, 0.95), Color("#c9a040")))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size = Vector2(0, 5)
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_left = 4
	bar.offset_right = -4
	bar.offset_top = -9
	bar.offset_bottom = -4
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#1a1512")
	bar.add_theme_stylebox_override("background", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#7bea5a")
	bar.add_theme_stylebox_override("fill", fill)
	b.add_child(bar)
	b.set_meta("bar", bar)
	b.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			selection_cell_clicked.emit(i, e.shift_pressed, e.ctrl_pressed))
	return b


func _unit_icon(t: String) -> Texture2D:
	if not _icons.has(t):
		var path := "res://art/units/%s.png" % t
		_icons[t] = load(path) if ResourceLoader.exists(path) else null
	return _icons[t]


## The training queue: five slots with portraits; the first shows its progress. Click a slot to
## cancel it and get the full price back.
func _refresh_queue(b: Sim.Building) -> void:
	queue_box.visible = b != null
	if b == null:
		_queue_key = ""
		return
	var key := "%d:%s" % [b.id, ",".join(b.queue)]
	if key != _queue_key:
		_queue_key = key
		for c in queue_slots.get_children():
			c.queue_free()
		queue_bar = null
		for i in Defs.QUEUE_MAX:
			var slot := Button.new()
			slot.focus_mode = Control.FOCUS_NONE
			slot.custom_minimum_size = Vector2(58, 58)
			slot.expand_icon = true
			if i < b.queue.size():
				var t: String = b.queue[i]
				slot.icon = _unit_icon(t)
				slot.tooltip_text = "%s%s\nClick to cancel (full refund)." % [Defs.UNITS[t].name, " (training)" if i == 0 else ""]
				var bid := b.id
				var idx := i
				slot.pressed.connect(func(): cancel_pressed.emit(bid, idx))
				if i == 0:
					var pb := ProgressBar.new()
					pb.show_percentage = false
					pb.custom_minimum_size = Vector2(50, 6)
					pb.position = Vector2(4, 48)
					pb.size = Vector2(50, 6)
					pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
					var bg := StyleBoxFlat.new()
					bg.bg_color = Color(0, 0, 0, 0.6)
					var fill := StyleBoxFlat.new()
					fill.bg_color = GOLD
					pb.add_theme_stylebox_override("background", bg)
					pb.add_theme_stylebox_override("fill", fill)
					slot.add_child(pb)
					queue_bar = pb
			else:
				slot.disabled = true
				slot.modulate = Color(1, 1, 1, 0.35)
			queue_slots.add_child(slot)
		queue_label.text = "Training queue  %d/%d" % [b.queue.size(), Defs.QUEUE_MAX] if b.queue.size() > 0 else "Training queue: empty. Pick a troop below."
		_layout.call_deferred()
	if queue_bar != null and not b.queue.is_empty():
		queue_bar.value = b.qt / Defs.train_time(b.queue[0]) * 100.0


## A stock in the top bar with its limit behind it; red once the stores are full.
func _stock(n: int, cap: int, col := "#ffcf6a") -> String:
	return "[color=%s]%d[/color][font_size=12][color=#8f8370]/%d[/color][/font_size]" % ["#ff6a5a" if n >= cap else col, n, cap]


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
	var bo: Sim.Unit = sim.boss
	boss_mark.visible = bo != null and bo.alive
	if boss_mark.visible:
		var f := Vector2(bo.pos.x / Defs.T / Defs.MW, bo.pos.y / Defs.T / Defs.MH)
		boss_mark.position = f * mini_rect.size - boss_mark.size / 2
		boss_mark.modulate.a = 0.75 + 0.25 * sin(Time.get_ticks_msec() / 200.0)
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
var hq_check: CheckBox
var aa_pick: OptionButton
var settings_panel: PanelContainer
var help: RichTextLabel
var goal: RichTextLabel
var diff_row: HBoxContainer
var hero_text: RichTextLabel
var world_info: PanelContainer
var wi_name: Label
var wi_lore: Label
var wi_traits: HBoxContainer
var wi_threat: RichTextLabel
var world_pick := "vale"


## The help box always lists the keys as currently bound.
func help_refresh() -> void:
	if help == null:
		return
	var k := func(a): return Keybinds.key_name(Keybinds.key_of(a))
	var pan := ""
	if Keybinds.key_of("pan_up") != KEY_NONE or Keybinds.key_of("pan_left") != KEY_NONE:
		pan = " · " + k.call("pan_up") + k.call("pan_left") + k.call("pan_down") + k.call("pan_right")
	help.text = "[color=#b9a888]Arrows/edges, or hold the wheel and drag: pan%s · wheel: zoom\nL-drag: select (shift adds) · double-click: all of a type\nR-click: move (or attack a Gloam) · %s then click: attack-move\nCtrl/Shift+R-click: add a waypoint\nCtrl+1–9: set group · 1–9: select · twice: jump\nBuild keys on each button · shift: keep building\n%s: all troops · %s: repair · %s: demolish · %s: cancel\n%s: pause · %s: speed · %s: music · %s: grid · %s: fps · F11: window/fullscreen\n%s: hero · %s / %s: hero abilities · %s: idle troops\nHold Alt: enemy health bars (%s: always)[/color]" % [
		pan, k.call("attack_move"), k.call("all_troops"), k.call("repair"), k.call("demolish"), k.call("cancel"), k.call("pause"),
		k.call("speed"), k.call("music"), k.call("grid"), k.call("fps"),
		k.call("hero"), k.call("hero_burst"), k.call("hero_rally"), k.call("idle"), k.call("bars")]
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


## Escape in the menus: closes Settings or Achievements first, otherwise steps back a page
## (world picker -> main menu). The pause menu is resumed by the game itself.
func _on_escape() -> void:
	if settings_panel.visible:
		settings_panel.visible = false
	elif ach_panel.visible:
		ach_panel.visible = false
	elif overlay.visible and page == "play":
		show_title()
	elif overlay.visible and page == "intro":
		begin_pressed.emit()   # skip the chapter card and start
	else:
		return
	get_viewport().set_input_as_handled()


## Grabs the next key press while rebinding, before the game sees it.
func _input(e: InputEvent) -> void:
	if capturing == "" and e is InputEventKey and e.pressed and not e.echo and (e.keycode == KEY_ESCAPE or Keybinds.action_for(e.keycode) == "cancel"):
		_on_escape()
		return
	if capturing == "" or not e is InputEventKey or not e.pressed or e.echo:
		return
	get_viewport().set_input_as_handled()
	if e.keycode != KEY_ESCAPE:
		Keybinds.bind(capturing, e.keycode)
		keys_changed.emit()
	capturing = ""
	_refresh_keys()


## The achievements screen lives in AchView (scripts/ach_view.gd).
func _build_achievements(parent: Control) -> void:
	ach_panel = AchView.new()
	parent.add_child(ach_panel)
	ach_panel.setup(title_font, body_font)


func show_achievements() -> void:
	settings_panel.visible = false
	ach_panel.open(unlocked_ach, best_stats)


## A short gold banner when an achievement unlocks mid-game.
func achievement_toast(id: String) -> void:
	var a := Achievements.by_id(id)
	say("Achievement unlocked: %s (+%d pts)" % [a.name, a.pts], Color("#ffd36a"))


func _build_settings(parent: Control) -> void:
	# settings open from the main and pause menus (no corner button)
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
	var gh := Control.new()
	god_btn = Button.new()
	god_btn.text = "Admin"
	god_btn.toggle_mode = true
	god_btn.focus_mode = Control.FOCUS_NONE
	god_btn.pressed.connect(func(): god_pressed.emit())
	gh.add_child(god_btn)
	gh.custom_minimum_size = god_btn.get_combined_minimum_size()
	parent.add_child(gh)
	panels["god_btn"] = gh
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
	hq_check = CheckBox.new()
	hq_check.text = "Soft, detailed shadows"
	hq_check.tooltip_text = "Sharper, softer-edged sun shadows. Turn off if the game runs slowly."
	hq_check.focus_mode = Control.FOCUS_NONE
	hq_check.toggled.connect(func(on): setting_changed.emit("soft_shadows", on))
	v.add_child(hq_check)
	var aa_row := HBoxContainer.new()
	var aa_l := Label.new()
	aa_l.text = "Edge smoothing"
	aa_l.tooltip_text = "Smooths jagged edges (MSAA). The biggest cost on slower graphics cards."
	aa_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aa_row.add_child(aa_l)
	aa_pick = OptionButton.new()
	aa_pick.focus_mode = Control.FOCUS_NONE
	for t in ["Off (fastest)", "2x", "4x (prettiest)"]:
		aa_pick.add_item(t)
	aa_pick.item_selected.connect(func(i): setting_changed.emit("msaa", i))
	aa_row.add_child(aa_pick)
	v.add_child(aa_row)
	var kt := Label.new()
	kt.text = "Key bindings"
	kt.add_theme_font_override("font", title_font)
	kt.add_theme_font_size_override("font_size", 15)
	kt.add_theme_color_override("font_color", GOLD)
	v.add_child(kt)
	var hint := Label.new()
	hint.text = "Click a key, then press the new one (Esc cancels).\nArrow keys always pan; Backspace always demolishes.\nNumber keys 1–9 are kept for control groups."
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color("#b9a888"))
	v.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(420, 380)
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


func set_settings(s: Dictionary) -> void:
	grid_check.set_pressed_no_signal(s.get("always_grid", false))
	hq_check.set_pressed_no_signal(s.get("soft_shadows", true))
	aa_pick.select(clampi(int(s.get("msaa", 1)), 0, 2))
	set_worlds_unlocked(int(s.get("worlds_unlocked", 1)))
	select_difficulty(s.get("difficulty", "normal"))
	_refresh_keys()


## A world card: picture, name, and your marks and best score; locked worlds are dimmed.
func _world_card(id: String) -> Button:
	var wd: Dictionary = Defs.WORLDS[id]
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(232, 196)
	b.set_meta("world", id)
	var v := VBoxContainer.new()
	v.name = "v"
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.position = Vector2(8, 8)
	v.add_theme_constant_override("separation", 3)
	b.add_child(v)
	var pic := TextureRect.new()
	pic.texture = load("res://art/worlds/%s.jpg" % id)
	pic.custom_minimum_size = Vector2(216, 122)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.name = "pic"
	v.add_child(pic)
	var nm := Label.new()
	nm.name = "name"
	nm.text = wd.name
	nm.add_theme_font_override("font", title_font)
	nm.add_theme_font_size_override("font_size", 16)
	nm.add_theme_color_override("font_color", GOLD)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(nm)
	var st := Label.new()
	st.name = "stats"
	st.add_theme_font_size_override("font_size", 13)
	st.add_theme_color_override("font_color", Color("#b9a888"))
	st.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(st)
	b.pressed.connect(func():
		select_world(id)
		world_selected.emit(id))
	b.mouse_entered.connect(func(): _show_world_info(id))
	b.mouse_exited.connect(func(): _show_world_info(world_pick))
	return b


## The panel under the cards: story, resource ratings, threat and a tip for one world.
func _world_info_panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(Color(0.07, 0.06, 0.05, 0.9), Color("#5a4a36")))
	p.custom_minimum_size = Vector2(964, 0)
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	wi_name = Label.new()
	wi_name.add_theme_font_override("font", title_font)
	wi_name.add_theme_font_size_override("font_size", 24)
	wi_name.add_theme_color_override("font_color", GOLD)
	v.add_child(wi_name)
	wi_lore = Label.new()
	wi_lore.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wi_lore.custom_minimum_size = Vector2(940, 0)
	wi_lore.add_theme_font_size_override("font_size", 16)
	wi_lore.add_theme_color_override("font_color", Color("#e6d6b4"))
	v.add_child(wi_lore)
	wi_traits = HBoxContainer.new()
	wi_traits.add_theme_constant_override("separation", 26)
	v.add_child(wi_traits)
	wi_threat = RichTextLabel.new()
	wi_threat.bbcode_enabled = true
	wi_threat.fit_content = true
	wi_threat.scroll_active = false
	wi_threat.custom_minimum_size = Vector2(940, 0)
	wi_threat.add_theme_font_size_override("normal_font_size", 15)
	v.add_child(wi_threat)
	# one fixed size for every world: reserve the longest lore and the longest threat/tip text
	# (with the "to unlock" line), so the box doesn't jump when you click through the worlds
	var lore_h := 0.0
	var threat_h := 0.0
	for id in Defs.WORLD_ORDER:
		var wd: Dictionary = Defs.WORLDS[id]
		lore_h = maxf(lore_h, body_font.get_multiline_string_size(wd.lore, HORIZONTAL_ALIGNMENT_LEFT, 940, 16).y)
		var plain := "Threat: %s\nTip: %s\nSurvive the Gloamtide in %s to unlock." % [wd.threat, wd.tip, "Deepforge Hollow"]
		threat_h = maxf(threat_h, body_font.get_multiline_string_size(plain, HORIZONTAL_ALIGNMENT_LEFT, 936, 15).y)
	wi_lore.custom_minimum_size.y = ceilf(lore_h) + 4
	wi_lore.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	wi_threat.custom_minimum_size.y = ceilf(threat_h) + 6
	wi_traits.custom_minimum_size.y = 26
	return p


func _show_world_info(id: String) -> void:
	if wi_name == null:
		return
	var wd: Dictionary = Defs.WORLDS[id]
	var idx := Defs.WORLD_ORDER.find(id)
	var open := idx < int(main.settings.get("worlds_unlocked", 1)) if main else idx == 0
	wi_name.text = wd.name + ("" if open else "   (locked)")
	wi_lore.text = wd.lore
	for c in wi_traits.get_children():
		c.queue_free()
	for tr in wd.traits:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 4)
		var l := Label.new()
		l.text = tr[0] + "  "
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", Color("#b9a888"))
		h.add_child(l)
		for k in 3:
			var pip := Panel.new()
			pip.custom_minimum_size = Vector2(14, 10)
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color("#ffb050") if k < tr[1] else Color(0.18, 0.15, 0.12)
			sb.set_corner_radius_all(3)
			pip.add_theme_stylebox_override("panel", sb)
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(pip)
		wi_traits.add_child(h)
	var unlock := ""
	if not open:
		unlock = "\n[color=#ff8a6a]Survive the Gloamtide in %s to unlock.[/color]" % Defs.WORLDS[Defs.WORLD_ORDER[idx - 1]].name
	wi_threat.text = "[color=#ff8a6a]Threat:[/color] [color=#e6d6b4]%s[/color]\n[color=#9dd06a]Tip:[/color] [color=#e6d6b4]%s[/color]%s" % [wd.threat, wd.tip, unlock]


## Worlds open one by one: locked cards are dimmed and can't be picked.
func set_worlds_unlocked(n: int) -> void:
	for b in world_row.get_children():
		var id: String = b.get_meta("world")
		var k := Defs.WORLD_ORDER.find(id)
		var open := k < n
		var rec: Dictionary = main.settings.records.get(id, {}) if main else {}
		var marks: int = rec.get("marks", []).count(true)
		b.disabled = not open
		b.modulate = Color.WHITE if open else Color(0.78, 0.76, 0.8)
		b.get_node("v/pic").modulate = Color.WHITE if open else Color(0.5, 0.5, 0.55)
		b.get_node("v/name").add_theme_color_override("font_color", GOLD if open else Color("#d8c8a8"))
		b.get_node("v/stats").text = ("Marks %d/3 · Best %d" % [marks, rec.get("score", 0)]) if open else "Locked"
		b.tooltip_text = "" if open else "Survive the Gloamtide in %s to unlock." % Defs.WORLDS[Defs.WORLD_ORDER[k - 1]].name
		if not open and id == world_pick:
			world_pick = "vale"
	select_world(world_pick)


func select_world(id: String) -> void:
	world_pick = id
	for c in world_row.get_children():
		c.set_pressed_no_signal(c.get_meta("world") == id)
	_show_world_info(id)


func select_difficulty(id: String) -> void:
	for c in diff_row.get_children():
		c.set_pressed_no_signal(c.get_index() == Defs.DIFF_ORDER.find(id))



func _exit_tree() -> void:
	# build buttons of the hidden tabs are out of the tree: free them with the HUD
	for b in build_buttons.values():
		if is_instance_valid(b) and b.get_parent() == null:
			b.free()
