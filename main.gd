extends Node3D
## 雪藏 · Snow Night —— 雪夜里拾起散落的诗句，集齐八句，读完一首诗。
## 操作：WASD 移动，鼠标转视角，Shift 跑，Esc 释放鼠标。

const LINES := [
	"粉红色的霞光", "将它最后的温柔", "洒向这个充满喧嚣的世界", "那束光",
	"清洗了人世间所有的罪恶", "它使这个世界显得不真实", "天空在那一刻便成了主角", "晚霞是这个世界上最清纯的东西",
]
const WORLD := 90.0

var player: CharacterBody3D
var camera: Camera3D
var yaw := 0.0
var pitch := -0.32
var got := 0
var frags: Array = []
var hud: Label
var toast: Label
var toast_time := 0.0
var end_panel: PanelContainer
var rng := RandomNumberGenerator.new()

func mat(c: Color, emission := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m

func box(parent: Node3D, pos: Vector3, size: Vector3, c: Color, emission := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat(c, emission)
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi

func _ready() -> void:
	rng.randomize()
	_build_world()
	_build_player()
	_build_ui()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.22, 0.45)
	sky_mat.sky_horizon_color = Color(0.98, 0.55, 0.38)
	sky_mat.sky_curve = 0.09
	sky_mat.ground_bottom_color = Color(0.20, 0.16, 0.24)
	sky_mat.ground_horizon_color = Color(0.92, 0.52, 0.40)
	sky_mat.sun_angle_max = 18.0
	sky_mat.sun_curve = 0.06
	sky.sky_material = sky_mat
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.75
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.glow_enabled = true
	e.fog_enabled = true
	e.fog_light_color = Color(0.85, 0.52, 0.45)
	e.fog_density = 0.008
	env.environment = e
	add_child(env)

	var moon := DirectionalLight3D.new()
	moon.light_color = Color(1.0, 0.58, 0.34)
	moon.light_energy = 1.6
	moon.rotation_degrees = Vector3(-9, 178, 0)
	moon.shadow_enabled = true
	add_child(moon)

	# 雪地
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(WORLD * 2, WORLD * 2)
	plane.material = mat(Color(0.90, 0.80, 0.82))
	ground.mesh = plane
	add_child(ground)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var boundary := WorldBoundaryShape3D.new()
	shape.shape = boundary
	body.add_child(shape)
	add_child(body)

	_build_temple(Vector3(0, 0, -58))
	_build_forest()
	_build_lamps()
	_build_snow()
	_build_fragments()

func _build_temple(at: Vector3) -> void:
	var t := Node3D.new()
	t.position = at
	add_child(t)
	var wall := Color(0.16, 0.13, 0.12)
	var roof := Color(0.10, 0.12, 0.18)
	var snow_c := Color(0.88, 0.90, 0.96)
	box(t, Vector3(0, 3, 0), Vector3(30, 6, 12), wall)
	box(t, Vector3(0, 8.2, 0), Vector3(22, 4.4, 10), wall)
	var r1 := box(t, Vector3(0, 6.6, 0), Vector3(36, 0.7, 17), roof)
	r1.rotation_degrees.z = 0
	box(t, Vector3(0, 7.05, 0), Vector3(36.2, 0.25, 17.2), snow_c)
	box(t, Vector3(0, 11.2, 0), Vector3(27, 0.7, 14), roof)
	box(t, Vector3(0, 11.65, 0), Vector3(27.2, 0.25, 14.2), snow_c)
	box(t, Vector3(0, 13.2, 0), Vector3(0.5, 3.4, 0.5), roof)
	# 暖窗
	for i in range(-2, 3):
		box(t, Vector3(i * 5.4, 3.1, 6.06), Vector3(2.4, 3.2, 0.1), Color(1.0, 0.72, 0.38), 1.6)
	box(t, Vector3(0, 8.4, 5.06), Vector3(2.2, 2.6, 0.1), Color(1.0, 0.72, 0.38), 1.6)
	# 台阶
	for i in range(3):
		box(t, Vector3(0, 0.25 + i * 0.28, 8.6 - i * 0.9), Vector3(9, 0.5, 1.6), Color(0.55, 0.58, 0.66))

func _build_forest() -> void:
	for i in range(110):
		var x := rng.randf_range(-WORLD, WORLD)
		var z := rng.randf_range(-WORLD, WORLD)
		if abs(x) < 9 and z > -70:  # 留出通往古寺的路
			continue
		if Vector2(x, z).length() < 7:
			continue
		_pine(Vector3(x, 0, z), rng.randf_range(0.8, 1.7))

func _pine(at: Vector3, s: float) -> void:
	var t := Node3D.new()
	t.position = at
	t.scale = Vector3.ONE * s
	add_child(t)
	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.24
	cyl.height = 1.6
	cyl.material = mat(Color(0.16, 0.11, 0.08))
	trunk.mesh = cyl
	trunk.position.y = 0.8
	t.add_child(trunk)
	for i in range(3):
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 1.9 - i * 0.45
		cm.height = 2.6
		cm.material = mat(Color(0.07, 0.16, 0.14))
		cone.mesh = cm
		cone.position.y = 2.4 + i * 1.5
		t.add_child(cone)
	var cap := MeshInstance3D.new()
	var capm := CylinderMesh.new()
	capm.top_radius = 0.02
	capm.bottom_radius = 0.55
	capm.height = 1.1
	capm.material = mat(Color(0.90, 0.92, 0.97))
	cap.mesh = capm
	cap.position.y = 6.15
	t.add_child(cap)

func _build_lamps() -> void:
	for i in range(9):
		var z := 34.0 - i * 10.0
		for side in [-1, 1]:
			var at := Vector3(side * 5.2, 0, z)
			box(self, at + Vector3(0, 1.5, 0), Vector3(0.22, 3.0, 0.22), Color(0.10, 0.10, 0.12))
			box(self, at + Vector3(0, 3.25, 0), Vector3(0.62, 0.72, 0.62), Color(1.0, 0.76, 0.42), 2.2)
			box(self, at + Vector3(0, 3.78, 0), Vector3(0.95, 0.18, 0.95), Color(0.88, 0.90, 0.96))
			var light := OmniLight3D.new()
			light.position = at + Vector3(0, 3.25, 0)
			light.light_color = Color(1.0, 0.74, 0.42)
			light.light_energy = 1.1
			light.omni_range = 11.0
			add_child(light)

func _build_snow() -> void:
	var p := GPUParticles3D.new()
	p.amount = 1400
	p.lifetime = 7.0
	p.preprocess = 7.0
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.25, -1, 0.1)
	pm.spread = 12.0
	pm.initial_velocity_min = 2.2
	pm.initial_velocity_max = 4.2
	pm.gravity = Vector3.ZERO
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(55, 1, 55)
	pm.scale_min = 0.6
	pm.scale_max = 1.5
	p.process_material = pm
	var flake := QuadMesh.new()
	flake.size = Vector2(0.09, 0.09)
	var fm := mat(Color(1, 1, 1, 0.9))
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flake.material = fm
	p.draw_pass_1 = flake
	p.position = Vector3(0, 26, 0)
	add_child(p)

func _build_fragments() -> void:
	for i in LINES.size():
		var at := Vector3(rng.randf_range(-62, 62), 1.5, rng.randf_range(-72, 52))
		if abs(at.x) < 8 and at.z > -70:
			at.x += 16.0 * sign(at.x + 0.1)
		var node := Node3D.new()
		node.position = at
		add_child(node)
		var orb := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.22
		sphere.height = 0.44
		sphere.material = mat(Color(1.0, 0.85, 0.55), 2.6)
		orb.mesh = sphere
		node.add_child(orb)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.82, 0.5)
		light.light_energy = 0.9
		light.omni_range = 6.5
		node.add_child(light)
		var label := Label3D.new()
		label.text = LINES[i]
		label.font_size = 64
		label.pixel_size = 0.006
		label.modulate = Color(0.96, 0.92, 0.84)
		label.outline_size = 8
		label.outline_modulate = Color(0.05, 0.08, 0.14)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 0.85
		node.add_child(label)
		frags.append({"node": node, "text": LINES[i], "got": false, "base_y": at.y, "phase": rng.randf_range(0, 6.28)})

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, 1.2, 44)
	add_child(player)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.7
	shape.shape = capsule
	shape.position.y = 0.85
	player.add_child(shape)
	# 身体：深色大衣 + 红围巾
	var coat := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.34
	cm.bottom_radius = 0.52
	cm.height = 1.15
	cm.material = mat(Color(0.13, 0.19, 0.30))
	coat.mesh = cm
	coat.position.y = 0.78
	player.add_child(coat)
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.27
	hm.height = 0.54
	hm.material = mat(Color(0.91, 0.82, 0.70))
	head.mesh = hm
	head.position.y = 1.62
	player.add_child(head)
	var hair := MeshInstance3D.new()
	var hairm := SphereMesh.new()
	hairm.radius = 0.29
	hairm.height = 0.5
	hairm.material = mat(Color(0.10, 0.10, 0.13))
	hair.mesh = hairm
	hair.position = Vector3(0, 1.72, 0.03)
	player.add_child(hair)
	var scarf := MeshInstance3D.new()
	var sm := TorusMesh.new()
	sm.inner_radius = 0.20
	sm.outer_radius = 0.34
	sm.material = mat(Color(0.78, 0.27, 0.17))
	scarf.mesh = sm
	scarf.position.y = 1.38
	scarf.rotation_degrees.x = 90
	player.add_child(scarf)
	# 手提灯
	box(player, Vector3(0.55, 0.95, -0.15), Vector3(0.24, 0.34, 0.24), Color(1.0, 0.78, 0.44), 2.4)
	var lantern := OmniLight3D.new()
	lantern.position = Vector3(0.55, 1.05, -0.15)
	lantern.light_color = Color(1.0, 0.76, 0.44)
	lantern.light_energy = 1.5
	lantern.omni_range = 13.0
	player.add_child(lantern)

	camera = Camera3D.new()
	camera.fov = 62
	add_child(camera)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.text = "诗句 0 / 8"
	hud.add_theme_font_size_override("font_size", 22)
	hud.position = Vector2(24, 18)
	layer.add_child(hud)
	var title := Label.new()
	title.text = "晚 霞"
	title.add_theme_font_size_override("font_size", 26)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.position = Vector2(-40, 14)
	layer.add_child(title)
	toast = Label.new()
	toast.add_theme_font_size_override("font_size", 30)
	toast.set_anchors_preset(Control.PRESET_CENTER)
	toast.position = Vector2(-260, -190)
	toast.size = Vector2(520, 50)
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.modulate.a = 0
	layer.add_child(toast)
	var hint := Label.new()
	hint.text = "WASD 移动 · 鼠标转视角 · Shift 跑 · 走近发光的诗句拾起它"
	hint.add_theme_font_size_override("font_size", 15)
	hint.modulate = Color(0.62, 0.68, 0.78)
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position = Vector2(-230, -42)
	layer.add_child(hint)

	end_panel = PanelContainer.new()
	end_panel.set_anchors_preset(Control.PRESET_CENTER)
	end_panel.position = Vector2(-250, -190)
	end_panel.size = Vector2(500, 380)
	end_panel.visible = false
	layer.add_child(end_panel)
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	end_panel.add_child(vbox)
	var poem := Label.new()
	poem.text = "晚 霞\n\n粉红色的霞光，\n将它最后的温柔洒向这个充满喧嚣的世界，\n天空在那一刻便成了主角，\n它在人们的叹惋中离去，直到黑夜。\n\n晚霞是这个世界上最清纯的东西\n\n书华"
	poem.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	poem.add_theme_font_size_override("font_size", 24)
	vbox.add_child(poem)
	var again := Button.new()
	again.text = "再看一次晚霞"
	again.pressed.connect(func() -> void: get_tree().reload_current_scene())
	vbox.add_child(again)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.0026
		pitch = clamp(pitch - event.relative.y * 0.0026, -1.1, 0.45)
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if not end_panel.visible:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): input_dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): input_dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): input_dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): input_dir.y += 1
	var speed := 9.5 if Input.is_key_pressed(KEY_SHIFT) else 5.6
	var basis_yaw := Basis(Vector3.UP, yaw)
	var dir := (basis_yaw * Vector3(input_dir.x, 0, input_dir.y))
	if dir.length() > 0:
		dir = dir.normalized()
		player.rotation.y = lerp_angle(player.rotation.y, atan2(-dir.x, -dir.z), delta * 10.0)
	player.velocity.x = dir.x * speed
	player.velocity.z = dir.z * speed
	player.velocity.y = -9.8 if not player.is_on_floor() else -0.5
	player.move_and_slide()
	player.position.x = clamp(player.position.x, -WORLD, WORLD)
	player.position.z = clamp(player.position.z, -WORLD, WORLD)

	# 第三人称相机
	var pivot := player.position + Vector3(0, 2.1, 0)
	var offset := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Vector3(0, 0, 8.5)
	camera.position = pivot + offset
	camera.look_at(pivot, Vector3.UP)

	var t := Time.get_ticks_msec() / 1000.0
	for f in frags:
		if f.got:
			continue
		var node: Node3D = f.node
		node.position.y = f.base_y + sin(t * 1.7 + f.phase) * 0.22
		node.rotation.y += delta * 0.8
		if node.position.distance_to(player.position + Vector3(0, 1.2, 0)) < 2.1:
			f.got = true
			node.visible = false
			got += 1
			hud.text = "诗句 %d / 8" % got
			toast.text = "「" + f.text + "」"
			toast.modulate.a = 1.0
			toast_time = 2.6
			if got == LINES.size():
				await get_tree().create_timer(1.6).timeout
				end_panel.visible = true
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if toast_time > 0:
		toast_time -= delta
		if toast_time <= 0:
			toast.modulate.a = 0
