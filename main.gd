extends Node3D

const SAVE = "user://save.cfg"
var state = "load"
var level = 1
var unlocked = 1
var sound = true
var count = 1
var dist = 0.0
var target_x = 0.0
var t = 0.0
var step_t = 0.0
var kill_acc = 0.0
var events = []
var world: Node3D
var army: MultiMeshInstance3D
var cam: Camera3D
var ui: Control
var hud: Label
var music: AudioStreamPlayer
var sfx = {}
var soldier_blue: Mesh
var soldier_red: Mesh

func _ready():
	var cfg = ConfigFile.new()
	if cfg.load(SAVE) == OK:
		unlocked = cfg.get_value("game", "unlocked", 1)
		sound = cfg.get_value("game", "sound", true)
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.72, 0.95)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.ambient_light_energy = 0.6
	var we = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	cam = Camera3D.new()
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.fov = 55
	add_child(cam)
	soldier_blue = make_soldier(Color(0.1, 0.4, 1.0))
	soldier_red = make_soldier(Color(0.9, 0.15, 0.1))
	var layer = CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	make_sounds()
	build_level(1)
	show_loading()

# ---------- audio (synthesised, so no files needed) ----------
func tone(notes, dur, vol, loop = false) -> AudioStreamWAV:
	var rate = 22050
	var n = int(dur * rate)
	var data = PackedByteArray()
	data.resize(n * notes.size() * 2)
	var i = 0
	for f in notes:
		for s in n:
			var fade = 1.0 - float(s) / n
			var v = sin(TAU * f * s / rate) * fade * vol
			data.encode_s16(i, int(v * 32767))
			i += 2
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n * notes.size()
	return w

func make_sounds():
	var list = {
		"click": tone([700], 0.06, 0.4), "step": tone([90], 0.05, 0.3),
		"gate": tone([520, 660, 880], 0.07, 0.4), "hit": tone([160, 90], 0.09, 0.6),
		"win": tone([523, 659, 784, 1047], 0.18, 0.5), "lose": tone([330, 262, 196], 0.25, 0.5)}
	for k in list:
		var p = AudioStreamPlayer.new()
		p.stream = list[k]
		add_child(p)
		sfx[k] = p
	music = AudioStreamPlayer.new()
	music.stream = tone([220, 277, 330, 277, 196, 247, 294, 247], 0.28, 0.15, true)
	add_child(music)
	if sound:
		music.play()

func play(k):
	if sound:
		sfx[k].play()

func save_game():
	var cfg = ConfigFile.new()
	cfg.set_value("game", "unlocked", unlocked)
	cfg.set_value("game", "sound", sound)
	cfg.save(SAVE)

# ---------- 3D ----------
func mat(c: Color) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func box(parent, size, pos, c) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var b = BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat(c)
	mi.position = pos
	parent.add_child(mi)
	return mi

func make_soldier(c: Color) -> ArrayMesh:
	var mesh = ArrayMesh.new()
	var body = CapsuleMesh.new()
	body.radius = 0.17
	body.height = 0.6
	var head = SphereMesh.new()
	head.radius = 0.15
	head.height = 0.3
	var helmet = SphereMesh.new()
	helmet.radius = 0.18
	helmet.height = 0.18
	helmet.is_hemisphere = true
	var gun = BoxMesh.new()
	gun.size = Vector3(0.08, 0.1, 0.5)
	var parts = [[body, Vector3(0, 0.35, 0), c], [head, Vector3(0, 0.75, 0), Color(0.95, 0.75, 0.6)],
		[helmet, Vector3(0, 0.8, 0), c.darkened(0.4)], [gun, Vector3(0.18, 0.42, -0.15), Color(0.15, 0.15, 0.15)]]
	for p in parts:
		var st = SurfaceTool.new()
		st.append_from(p[0], 0, Transform3D(Basis(), p[1]))
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat(p[2]))
	return mesh

func crowd(parent, mesh) -> MultiMeshInstance3D:
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = 150
	mm.visible_instance_count = 0
	var node = MultiMeshInstance3D.new()
	node.multimesh = mm
	parent.add_child(node)
	return node

func arrange(node, n, moving):
	var shown = min(n, 150)
	node.multimesh.visible_instance_count = shown
	for i in shown:
		var r = 0.27 * sqrt(i)
		var a = i * 2.39996
		var p = Vector3(cos(a) * min(r, 2.0), 0, sin(a) * r)
		var lean = 0.0
		if moving:
			p.y = abs(sin(t * 12.0 + i)) * 0.14
			lean = -0.18
		node.multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.RIGHT, lean), p))

func label3d(parent, text, pos, size = 160) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = 32
	l.pixel_size = 0.007
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos
	parent.add_child(l)
	return l

func burst(pos, c):
	var p = CPUParticles3D.new()
	var b = BoxMesh.new()
	b.size = Vector3.ONE * 0.15
	var m = mat(c)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	b.material = m
	p.mesh = b
	p.amount = 40
	p.one_shot = true
	p.explosiveness = 0.95
	p.spread = 180
	p.initial_velocity_min = 3
	p.initial_velocity_max = 7
	p.position = pos
	world.add_child(p)
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(func():
		if is_instance_valid(p): p.queue_free())

# ---------- level ----------
func apply(n, g) -> int:
	return min(n * g[1] if g[0] == "x" else n + g[1], 9999)

func build_level(l):
	level = l
	if world:
		world.queue_free()
	world = Node3D.new()
	add_child(world)
	events = []
	count = 1
	dist = 0.0
	target_x = 0.0
	var rng = RandomNumberGenerator.new()
	rng.seed = l * 977
	var adds = [1, 2, 5, 10, 99]
	var muls = [2, 3, 5, 10]
	var best = 1
	var d = 14.0
	for s in 3 + int(l / 2.0):
		var a = ["+", adds[rng.randi_range(0, min(1 + l / 2, 4))]]
		var b = ["x", muls[rng.randi_range(0, min(l / 3, 3))]]
		if s == 0:
			a = ["+", 10]
			b = ["+", 5]
		var pair = [a, b]
		if rng.randf() < 0.5:
			pair.reverse()
		var nodes = []
		for side in 2:
			var g = pair[side]
			var x = -2.0 if side == 0 else 2.0
			var c = Color(0.1, 0.8, 0.3, 0.55) if g[0] == "+" else Color(0.7, 0.2, 1.0, 0.55)
			var panel = box(world, Vector3(3.7, 2.4, 0.15), Vector3(x, 1.2, -d), c)
			label3d(panel, g[0] + str(g[1]), Vector3(0, 0.2, 0.3))
			nodes.append(panel)
		events.append({"type": "gate", "d": d, "pair": pair, "nodes": nodes})
		best = max(apply(best, a), apply(best, b))
		d += 13.0
		if l >= 2 and s % 2 == 1:
			var side = -2.0 if rng.randf() < 0.5 else 2.0
			var block = box(world, Vector3(3.0, 1.0, 0.8), Vector3(side, 0.5, -d), Color(1.0, 0.55, 0.0))
			events.append({"type": "block", "d": d, "node": block, "move": l >= 4})
			d += 12.0
		if s % 2 == 0 and s > 0:
			var n = max(1, int(best * min(0.2 + 0.02 * l, 0.4)))
			best -= n
			add_enemy(d, n, false)
			d += 13.0
	add_enemy(d + 4.0, max(1, int(best * min(0.4 + 0.035 * l, 0.75))), true)
	var length = d + 30.0
	box(world, Vector3(8.4, 0.5, length), Vector3(0, -0.26, 10 - length / 2), Color(0.82, 0.82, 0.86))
	var ground = [Color(0.25, 0.65, 0.3), Color(0.85, 0.7, 0.4), Color(0.85, 0.9, 0.95)][(l - 1) % 3]
	box(world, Vector3(60, 0.2, length + 40), Vector3(0, -1.2, 10 - length / 2), ground)
	for i in int(length / 5):
		for x in [-4.3, 4.3]:
			box(world, Vector3(0.25, 0.6, 2.5), Vector3(x, 0.3, -i * 5.0), Color(0.9, 0.2, 0.2) if i % 2 else Color.WHITE)
		var tx = (7.0 + rng.randf() * 5.0) * (1 if i % 2 else -1)
		box(world, Vector3(0.4, 1.4, 0.4), Vector3(tx, -0.4, -i * 5.0), Color(0.45, 0.28, 0.15))
		box(world, Vector3(1.6, 1.8, 1.6), Vector3(tx, 1.1, -i * 5.0), ground.darkened(0.35))
	army = crowd(world, soldier_blue)
	update_army(false)

func add_enemy(d, n, boss):
	var e = crowd(world, soldier_red)
	e.position.z = -d
	e.rotation.y = PI
	arrange(e, n, false)
	var lab = label3d(e, str(n), Vector3(0, 2.0, 0), 200)
	lab.modulate = Color(1, 0.5, 0.4)
	if boss:
		for x in [-3.6, 3.6]:
			box(world, Vector3(1.0, 4.0, 1.0), Vector3(x, 2.0, -d - 4), Color(0.35, 0.3, 0.4))
		box(world, Vector3(8.2, 0.8, 0.8), Vector3(0, 4.2, -d - 4), Color(0.6, 0.1, 0.1))
	events.append({"type": "enemy", "d": d, "n": n, "node": e, "label": lab, "boss": boss})

func update_army(moving):
	army.position.z = -dist
	arrange(army, count, moving)
	if hud:
		hud.text = "LEVEL %d\n%d" % [level, count]

# ---------- game loop ----------
func _process(delta):
	t += delta
	var fighting = false
	if state == "play":
		army.position.x = lerp(army.position.x, target_x, min(1.0, delta * 12.0))
		var x = army.position.x
		for e in events:
			if e.type == "block" and e.move:
				e.node.position.x = sin(t * 1.8 + e.d) * 2.0
		if events.size() > 0:
			var e = events[0]
			if e.type == "enemy" and dist >= e.d - 2.5:
				fighting = true
				fight(e, delta)
			elif e.type != "enemy" and dist >= e.d:
				events.pop_front()
				if e.type == "gate":
					var side = 0 if x < 0 else 1
					count = apply(count, e.pair[side])
					play("gate")
					burst(Vector3(x, 1, -dist), Color.YELLOW)
					e.nodes[side].visible = false
				elif abs(x - e.node.position.x) < 2.2:
					count -= max(1, int(count * min(0.15 + 0.02 * level, 0.35)))
					play("hit")
					burst(Vector3(x, 1, -dist), Color.ORANGE)
					if count <= 0:
						finish(false)
		if state == "play" and not fighting:
			dist += delta * (7.0 + level * 0.25)
			step_t -= delta
			if step_t <= 0:
				step_t = 0.28
				play("step")
		update_army(state == "play")
	var z = -dist
	cam.position = Vector3(0, 8.5, z + 9.5)
	cam.look_at(Vector3(0, 0, z - 5.0))

func fight(e, delta):
	kill_acc += delta * max(12.0, e.n * 0.8)
	var k = min(int(kill_acc), min(count, e.n))
	if k <= 0:
		return
	kill_acc -= k
	count -= k
	e.n -= k
	e.label.text = str(e.n)
	arrange(e.node, e.n, true)
	if not sfx.hit.playing:
		play("hit")
		burst(Vector3(army.position.x, 0.6, -e.d + 1), Color.RED)
	if count <= 0:
		finish(false)
	elif e.n <= 0:
		events.pop_front()
		e.node.visible = false
		kill_acc = 0.0
		if e.boss:
			finish(true)

func finish(won):
	state = "end"
	update_army(false)
	play("win" if won else "lose")
	if won:
		unlocked = max(unlocked, min(level + 1, 10))
		save_game()
		for i in 5:
			burst(Vector3(i - 2, 2 + i % 2, -dist - 2), Color.from_hsv(i / 5.0, 0.8, 1))
		var opts = []
		if level < 10:
			opts.append(["NEXT LEVEL", func(): start(level + 1)])
		opts.append(["RESTART", func(): start(level)])
		opts.append(["MAIN MENU", show_menu])
		screen("LEVEL COMPLETE!" if level < 10 else "YOU WON THE WAR!", opts)
	else:
		screen("GAME OVER", [["RESTART", func(): start(level)], ["MAIN MENU", show_menu]])

func _unhandled_input(ev):
	if state == "play" and ev is InputEventMouseMotion and ev.button_mask & MOUSE_BUTTON_MASK_LEFT:
		target_x = clamp(target_x + ev.relative.x * 0.014, -2.6, 2.6)

func _notification(what):
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if state == "play":
			pause()
		elif state == "menu":
			get_tree().quit()
		else:
			show_menu()
	elif what == NOTIFICATION_APPLICATION_PAUSED and state == "play":
		pause()

# ---------- screens ----------
func clear_ui():
	hud = null
	for c in ui.get_children():
		ui.remove_child(c)
		c.queue_free()

func text(parent, s, size) -> Label:
	var l = Label.new()
	l.text = s
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 14)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.08, 0.2))
	parent.add_child(l)
	return l

func button(parent, s, action) -> Button:
	var b = Button.new()
	b.text = s
	b.custom_minimum_size = Vector2(420, 96)
	b.add_theme_font_size_override("font_size", 40)
	b.pressed.connect(func():
		play("click")
		action.call())
	parent.add_child(b)
	return b

func column() -> VBoxContainer:
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(center)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 22)
	center.add_child(v)
	return v

func screen(title, options):
	clear_ui()
	var v = column()
	text(v, title, 62)
	for o in options:
		button(v, o[0], o[1])

func show_loading():
	clear_ui()
	var v = column()
	text(v, "HARDIK\nWAR GAME", 100)
	var bar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(460, 36)
	v.add_child(bar)
	var tw = create_tween()
	tw.tween_property(bar, "value", 100.0, 1.6)
	tw.tween_callback(show_menu)

func show_menu():
	state = "menu"
	build_level(min(unlocked, 10))
	screen("HARDIK\nWAR GAME", [["PLAY", func(): start(min(unlocked, 10))], ["LEVELS", show_levels],
		["SOUND: " + ("ON" if sound else "OFF"), toggle_sound]])

func toggle_sound():
	sound = not sound
	if sound:
		music.play()
	else:
		music.stop()
	save_game()
	if state == "pause":
		pause()
	else:
		show_menu()

func show_levels():
	state = "levels"
	clear_ui()
	var v = column()
	text(v, "SELECT LEVEL", 62)
	var grid = GridContainer.new()
	grid.columns = 2
	v.add_child(grid)
	for i in range(1, 11):
		var b = button(grid, str(i) if i <= unlocked else "LOCKED", func(): start(i))
		b.custom_minimum_size = Vector2(230, 100)
		b.disabled = i > unlocked
	button(v, "BACK", show_menu)

func start(l):
	build_level(l)
	show_hud()

func show_hud():
	state = "play"
	clear_ui()
	hud = text(ui, "", 58)
	hud.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hud.offset_top = 80
	var p = button(ui, "II", pause)
	p.custom_minimum_size = Vector2(90, 90)
	p.position = Vector2(24, 70)
	update_army(false)

func pause():
	state = "pause"
	screen("PAUSED", [["RESUME", show_hud], ["RESTART", func(): start(level)],
		["SOUND: " + ("ON" if sound else "OFF"), toggle_sound], ["MAIN MENU", show_menu]])
