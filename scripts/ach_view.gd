class_name AchView
extends Control
## The achievements page: a full-screen hall of honours. A header with the point total and a
## progress bar, tabs per category with their own progress, and a grid of cards. Each card has a
## drawn emblem in its category colour; locked cards are dimmed with a lock and show progress
## toward counting goals (best kills, best streak...).

const GOLD := Color("#c9a868")
const INK := Color("#e6d6b4")
const DIM := Color("#9a907c")

var title_font: Font
var body_font: Font
var unlocked := {}
var best := {}
var tab := "All"
var tabs_box: HBoxContainer
var grid: GridContainer
var head_pts: Label
var head_sub: Label
var head_bar: ProgressBar
var scroll: ScrollContainer


## An emblem medallion: a ringed disc in the category colour with a symbol drawn on it.
class Emblem extends Control:
	var cat := "Campaign"
	var on := false
	var col := Color.WHITE

	func _init(c: String, earned: bool) -> void:
		cat = c
		on = earned
		col = Achievements.CAT_COLOR.get(c, Color.WHITE)
		custom_minimum_size = Vector2(58, 58)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size / 2
		var base := col if on else Color(0.28, 0.26, 0.24)
		var ink := Color("#1a120a") if on else Color(0.14, 0.13, 0.12)
		if on:
			draw_circle(c, 29, Color(col.r, col.g, col.b, 0.25))
		draw_circle(c, 26, Color("#2a2016") if on else Color(0.1, 0.09, 0.08))
		draw_circle(c, 23, base)
		draw_arc(c, 23, 0, TAU, 32, base.lightened(0.35), 2.0, true)
		draw_arc(c, 26, 0, TAU, 32, Color("#ffd36a") if on else Color(0.3, 0.28, 0.25), 1.5, true)
		match cat:
			"Campaign":   # a flame
				var f := PackedVector2Array([c + Vector2(0, -15), c + Vector2(8, -2), c + Vector2(9, 7), c + Vector2(0, 14),
					c + Vector2(-9, 7), c + Vector2(-8, -2), c + Vector2(-3, -6)])
				draw_colored_polygon(f, ink)
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -4), c + Vector2(4, 4), c + Vector2(0, 10), c + Vector2(-4, 4)]), base.lightened(0.3))
			"Battle":     # crossed swords
				for sgn in [-1, 1]:
					var a := c + Vector2(-11 * sgn, -11)
					var b := c + Vector2(10 * sgn, 10)
					draw_line(a, b, ink, 4.0)
					var mid := c + Vector2(6 * sgn, 6)
					var perp := Vector2(1, -sgn).normalized() * 5
					draw_line(mid - perp, mid + perp, ink, 3.0)
			"Colony":     # a cottage
				draw_colored_polygon(PackedVector2Array([c + Vector2(-13, -1), c + Vector2(0, -13), c + Vector2(13, -1)]), ink)
				draw_rect(Rect2(c + Vector2(-9, -1), Vector2(18, 13)), ink)
				draw_rect(Rect2(c + Vector2(-3, 4), Vector2(6, 8)), base.lightened(0.3))
			_:            # a skull for challenges
				draw_circle(c + Vector2(0, -3), 11, ink)
				draw_rect(Rect2(c + Vector2(-6, 5), Vector2(12, 8)), ink)
				draw_circle(c + Vector2(-4, -3), 3.2, base.lightened(0.3))
				draw_circle(c + Vector2(4, -3), 3.2, base.lightened(0.3))
				for k in 3:
					draw_line(c + Vector2(-4 + k * 4, 7), c + Vector2(-4 + k * 4, 13), base, 1.5)
		if not on:    # a small padlock
			var l := c + Vector2(14, 14)
			draw_arc(l + Vector2(0, -4), 4, PI, TAU, 10, Color("#a89a80"), 2.0)
			draw_rect(Rect2(l + Vector2(-6, -4), Vector2(12, 9)), Color("#a89a80"))


func setup(tf: Font, bf: Font) -> void:
	title_font = tf
	body_font = bf
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.025, 0.04, 0.99)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var vig := TextureRect.new()   # a warm glow at the top
	var grad := Gradient.new()
	grad.set_color(0, Color(0.85, 0.5, 0.15, 0.22))
	grad.set_color(1, Color(0, 0, 0, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 512
	gt.height = 512
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.0)
	gt.fill_to = Vector2(0.5, 0.75)
	vig.texture = gt
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.stretch_mode = TextureRect.STRETCH_SCALE
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vig)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for k in ["left", "right"]:
		m.add_theme_constant_override("margin_" + k, 80)
	m.add_theme_constant_override("margin_top", 26)
	m.add_theme_constant_override("margin_bottom", 22)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)
	# header: title on the left, points on the right
	var hb := HBoxContainer.new()
	v.add_child(hb)
	var tl := Label.new()
	tl.text = "Hall of Honours"
	tl.add_theme_font_override("font", title_font)
	tl.add_theme_font_size_override("font_size", 44)
	tl.add_theme_color_override("font_color", GOLD)
	tl.add_theme_color_override("font_shadow_color", Color("#1a0e0a"))
	tl.add_theme_constant_override("shadow_offset_y", 3)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(tl)
	var pv := VBoxContainer.new()
	hb.add_child(pv)
	head_pts = Label.new()
	head_pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head_pts.add_theme_font_override("font", title_font)
	head_pts.add_theme_font_size_override("font_size", 30)
	head_pts.add_theme_color_override("font_color", Color("#ffd36a"))
	pv.add_child(head_pts)
	head_sub = Label.new()
	head_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head_sub.add_theme_color_override("font_color", INK)
	pv.add_child(head_sub)
	head_bar = _bar(Color("#ffb050"))
	head_bar.custom_minimum_size = Vector2(0, 10)
	v.add_child(head_bar)
	tabs_box = HBoxContainer.new()
	tabs_box.add_theme_constant_override("separation", 8)
	v.add_child(tabs_box)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	grid = GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	var back := Button.new()
	back.text = "Back"
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(220, 44)
	back.add_theme_font_override("font", title_font)
	back.add_theme_font_size_override("font_size", 20)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func(): visible = false)
	v.add_child(back)
	visible = false


func _bar(col: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.max_value = 1.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.1, 0.085, 0.07)
	bg.set_corner_radius_all(4)
	bg.border_color = Color("#3a3226")
	bg.set_border_width_all(1)
	var fg := StyleBoxFlat.new()
	fg.bg_color = col
	fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	return b


func open(unlocked_ids: Dictionary, best_stats: Dictionary) -> void:
	unlocked = unlocked_ids
	best = best_stats
	visible = true
	move_to_front()
	_refresh()


func _count(cat: String) -> Vector2i:
	var got := 0
	var n := 0
	for a in Achievements.LIST:
		if cat == "All" or a.cat == cat:
			n += 1
			if unlocked.has(a.id):
				got += 1
	return Vector2i(got, n)


func _refresh() -> void:
	var pts := Achievements.points(unlocked)
	var total := Achievements.total_points()
	var all := _count("All")
	head_pts.text = "%d / %d points" % [pts, total]
	head_sub.text = "%d of %d honours earned" % [all.x, all.y]
	head_bar.value = float(pts) / total
	for c in tabs_box.get_children():
		c.queue_free()
	for cat in ["All"] + Achievements.CAT_ORDER:
		var cn := _count(cat)
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = cat == tab
		b.focus_mode = Control.FOCUS_NONE
		b.text = "%s  %d/%d" % [cat, cn.x, cn.y]
		b.custom_minimum_size = Vector2(150, 38)
		b.add_theme_font_override("font", title_font)
		b.add_theme_font_size_override("font_size", 16)
		if cat != "All":
			b.add_theme_color_override("font_color", Achievements.CAT_COLOR[cat].lightened(0.2))
			b.add_theme_color_override("font_pressed_color", Achievements.CAT_COLOR[cat].lightened(0.5))
			b.tooltip_text = Achievements.CAT_DESC[cat]
		b.pressed.connect(func():
			tab = cat
			_refresh())
		tabs_box.add_child(b)
	for c in grid.get_children():
		c.queue_free()
	# earned first, then the rest; each group keeps the list order
	var items := []
	for pass_on in [true, false]:
		for a in Achievements.LIST:
			if (tab == "All" or a.cat == tab) and unlocked.has(a.id) == pass_on:
				items.append(a)
	for a in items:
		grid.add_child(_card(a))


func _card(a: Dictionary) -> Control:
	var on := unlocked.has(a.id)
	var col: Color = Achievements.CAT_COLOR[a.cat]
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size = Vector2(0, 84)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.1, 0.06, 0.97) if on else Color(0.065, 0.06, 0.055, 0.95)
	sb.border_color = col if on else Color("#2e2820")
	sb.set_border_width_all(1)
	sb.border_width_left = 5
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	if on:
		sb.shadow_color = Color(col.r, col.g, col.b, 0.25)
		sb.shadow_size = 6
	p.add_theme_stylebox_override("panel", sb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	p.add_child(hb)
	hb.add_child(Emblem.new(a.cat, on))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	hb.add_child(v)
	var name := Label.new()
	name.text = a.name
	name.add_theme_font_override("font", title_font)
	name.add_theme_font_size_override("font_size", 18)
	name.add_theme_color_override("font_color", Color("#ffd36a") if on else Color("#c4b69a"))
	v.add_child(name)
	var desc := Label.new()
	desc.text = a.desc
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", INK if on else DIM)
	v.add_child(desc)
	if not on and a.has("stat"):
		var have: int = mini(int(best.get(a.stat, 0)), a.goal)
		var row := HBoxContainer.new()
		v.add_child(row)
		var bar := _bar(col.darkened(0.15))
		bar.value = float(have) / a.goal
		bar.custom_minimum_size = Vector2(0, 7)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(bar)
		var t := Label.new()
		t.text = "  best %d / %d" % [have, a.goal]
		t.add_theme_font_size_override("font_size", 12)
		t.add_theme_color_override("font_color", Color("#a89a80"))
		row.add_child(t)
	var pts := Label.new()
	pts.text = str(a.pts)
	pts.add_theme_font_override("font", title_font)
	pts.add_theme_font_size_override("font_size", 26)
	pts.add_theme_color_override("font_color", Color("#ffd36a") if on else Color("#7a705e"))
	pts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pv := VBoxContainer.new()
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_child(pts)
	var pl := Label.new()
	pl.text = "earned" if on else "points"
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pl.add_theme_font_size_override("font_size", 11)
	pl.add_theme_color_override("font_color", col.lightened(0.3) if on else DIM)
	pv.add_child(pl)
	hb.add_child(pv)
	return p
