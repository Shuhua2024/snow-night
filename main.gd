extends Node3D
## 晚霞 · Sunset Snow —— 雨后的晚霞，第一人称散步。
## WASD 移动，鼠标转视角，Shift 跑，Esc 释放鼠标。

const WORLD := 90.0
var player: CharacterBody3D
var camera: Camera3D
var yaw := 0.0
var pitch := -0.06
var bob := 0.0
var ripples: Array = []
var train: Node3D
var train_t := 0.0
var rng := RandomNumberGenerator.new()
var fps_label: Label

func mat(c: Color, emission := 0.0, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m

func box(parent: Node3D, pos: Vector3, size: Vector3, c: Color, emission := 0.0, rough := 0.9) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat(c, emission, rough)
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
	var s := ProceduralSkyMaterial.new()
	s.sky_top_color = Color(0.24, 0.26, 0.46)
	s.sky_horizon_color = Color(1.0, 0.52, 0.34)
	s.sky_curve = 0.055
	s.sky_energy_multiplier = 1.25
	s.ground_bottom_color = Color(0.16, 0.13, 0.20)
	s.ground_horizon_color = Color(0.95, 0.50, 0.38)
	s.sun_angle_max = 14.0
	s.sun_curve = 0.035
	sky.sky_material = s
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.8
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.08
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.fog_enabled = true
	e.fog_light_color = Color(0.88, 0.55, 0.46)
	e.fog_density = 0.006
	e.volumetric_fog_enabled = false
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.56, 0.32)
	sun.light_energy = 1.9
	sun.rotation_degrees = Vector3(-7, 180, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	add_child(sun)

	# 地面分区：草地（右）/ 沙滩（左）/ 沿海路
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(WORLD * 2, WORLD * 2)
	plane.material = mat(Color(0.16, 0.24, 0.18), 0, 0.55, 0.08)
	ground.mesh = plane
	ground.position = Vector3(28, -0.02, 0)
	add_child(ground)
	var beach := MeshInstance3D.new()
	var bp := PlaneMesh.new()
	bp.size = Vector2(26, WORLD * 2)
	bp.material = mat(Color(0.44, 0.36, 0.34), 0, 0.34, 0.15)
	beach.mesh = bp
	beach.position = Vector3(-17, 0.0, 0)
	add_child(beach)
	var road := MeshInstance3D.new()
	var rp := PlaneMesh.new()
	rp.size = Vector2(7.5, 150)
	rp.material = mat(Color(0.17, 0.16, 0.19), 0, 0.22, 0.35)
	road.mesh = rp
	road.position = Vector3(0, 0.03, -8)
	add_child(road)
	# 路面白线（虚线）
	for i in range(26):
		box(self, Vector3(0, 0.055, 52 - i * 5.2), Vector3(0.16, 0.012, 2.2), Color(0.85, 0.83, 0.78), 0.08, 0.4)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	body.add_child(shape)
	add_child(body)

	_build_clouds()
	_build_sea()
	_build_mountains()
	_build_railway()
	_build_houses()
	_build_forest()
	_build_lamps()
	_build_puddles()
	_build_drips()

func _build_clouds() -> void:
	# 雨后云层：压扁的粉紫云团，边缘透晚霞
	for i in range(46):
		var c := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = rng.randf_range(6, 16)
		sm.height = sm.radius * 2
		var warm := rng.randf()
		var col := Color(0.96, 0.52 + warm * 0.16, 0.46, 0.82).lerp(Color(0.36, 0.31, 0.50, 0.82), rng.randf() * 0.8)
		var m := mat(col, 0.35)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.material = m
		c.mesh = sm
		var ang := rng.randf_range(-1.25, 1.25)
		var dist := rng.randf_range(95, 165)
		c.position = Vector3(sin(ang) * dist, rng.randf_range(30, 62), -cos(ang) * dist)
		c.scale = Vector3(rng.randf_range(1.8, 3.4), rng.randf_range(0.07, 0.14), 1.0)
		add_child(c)

func _house(at: Vector3, w: float, h: float, d: float, wall_c: Color, flip: float) -> void:
	var t := Node3D.new()
	t.position = at
	t.rotation.y = flip + rng.randf_range(-0.035, 0.035)
	add_child(t)
	box(t, Vector3(0, h / 2, 0), Vector3(w, h, d), wall_c, 0, 0.55)
	# 一楼店面/玄关凸出（随机）
	if rng.randf() < 0.55:
		box(t, Vector3(rng.randf_range(-w/4, w/4), 1.35, d/2 + 0.55), Vector3(w * rng.randf_range(0.45, 0.7), 2.7, 1.1), wall_c.darkened(0.12), 0, 0.5)
		box(t, Vector3(0, 2.85, d/2 + 0.7), Vector3(w * 0.75, 0.14, 1.6), Color(0.14, 0.14, 0.18), 0, 0.3)
	# 坡屋顶：倾角、颜色随机，湿瓦反光
	var roof_c: Color = [Color(0.13,0.13,0.18), Color(0.20,0.14,0.12), Color(0.12,0.16,0.16), Color(0.24,0.16,0.13)][rng.randi_range(0,3)]
	var tilt := rng.randf_range(19, 33)
	for side in [-1, 1]:
		var r := box(t, Vector3(0, h + d * 0.16, side * d * 0.27), Vector3(w + rng.randf_range(0.8, 1.8), 0.2, d * 0.68), roof_c, 0, 0.26)
		r.rotation_degrees.x = side * tilt
	box(t, Vector3(0, h + d * 0.34, 0), Vector3(w + 1.0, 0.26, 0.45), roof_c.darkened(0.15), 0, 0.3)
	# 窗：位置大小不一，有的暗着
	var cols := maxi(2, int(w / rng.randf_range(2.0, 3.0)))
	for i in range(cols):
		var x := -w / 2 + (i + 0.5) * (w / cols) + rng.randf_range(-0.25, 0.25)
		var floors := int(h / 2.7)
		for f in range(floors):
			if rng.randf() < 0.24:
				box(t, Vector3(x, 1.55 + f * 2.65, d/2 + 0.04), Vector3(1.05, 1.35, 0.07), Color(0.10, 0.12, 0.18), 0, 0.15)
			else:
				box(t, Vector3(x, 1.55 + f * 2.65, d/2 + 0.04), Vector3(rng.randf_range(0.95, 1.35), rng.randf_range(1.2, 1.6), 0.07), Color(1.0, rng.randf_range(0.66, 0.78), 0.38), rng.randf_range(1.2, 2.0))
				box(t, Vector3(x, 1.55 + f * 2.65, d/2 + 0.09), Vector3(0.07, 1.4, 0.03), Color(0.16, 0.12, 0.10))
	# 门 + 暖帘/招牌小灯
	var door_x := rng.randf_range(-w/3, w/3)
	box(t, Vector3(door_x, 1.2, d/2 + 0.05), Vector3(1.15, 2.4, 0.09), Color(0.19, 0.12, 0.08))
	if rng.randf() < 0.5:
		var sign_c: Color = [Color(1.0,0.45,0.35), Color(0.45,0.75,1.0), Color(1.0,0.80,0.40)][rng.randi_range(0,2)]
		box(t, Vector3(door_x + 1.15, 2.35, d/2 + 0.28), Vector3(0.42, 1.15, 0.16), sign_c, 2.0)
		var sl := OmniLight3D.new()
		sl.position = Vector3(door_x + 1.15, 2.3, d/2 + 0.8)
		sl.light_color = sign_c
		sl.light_energy = 0.55
		sl.omni_range = 5.5
		t.add_child(sl)
	# 空调外机/杂物
	if rng.randf() < 0.6:
		box(t, Vector3(rng.randf_range(-w/3, w/3), 0.42, d/2 + 0.45), Vector3(0.85, 0.65, 0.35), Color(0.62, 0.64, 0.66), 0, 0.4)

func _build_houses() -> void:
	var palette := [Color(0.46,0.40,0.36), Color(0.38,0.37,0.42), Color(0.52,0.44,0.36), Color(0.35,0.39,0.38), Color(0.50,0.42,0.40)]
	# 几座小房子散在路右侧山脚，不排队
	var spots := [
		[13.5, 30.0], [16.0, 14.0], [12.5, 2.0], [18.5, -12.0],
		[14.0, -26.0], [20.0, -38.0], [13.0, -46.0], [24.0, 24.0], [26.0, -20.0],
	]
	for sp in spots:
		_house(Vector3(sp[0] + rng.randf_range(-1.5, 1.5), 0, sp[1] + rng.randf_range(-2, 2)),
			rng.randf_range(6.0, 9.5), rng.randf_range(3.6, 6.4), rng.randf_range(5.5, 8.0),
			palette[rng.randi_range(0, palette.size() - 1)], -PI / 2 + rng.randf_range(-0.22, 0.22))
	_build_poles()
	_build_vending()

func _build_poles() -> void:
	# 电线杆 + 垂线
	var tops: Array = []
	for i in range(7):
		var z := 40.0 - i * 14.5
		var x := 7.6 if i % 2 == 0 else -7.6
		box(self, Vector3(x, 4.4, z), Vector3(0.24, 8.8, 0.24), Color(0.16, 0.14, 0.13), 0, 0.5)
		box(self, Vector3(x, 8.15, z), Vector3(2.3, 0.16, 0.16), Color(0.16, 0.14, 0.13))
		box(self, Vector3(x, 7.45, z), Vector3(1.7, 0.14, 0.14), Color(0.16, 0.14, 0.13))
		tops.append(Vector3(x, 8.2, z))
	for i in range(tops.size() - 1):
		for off in [-0.95, 0.0, 0.95]:
			var a: Vector3 = tops[i] + Vector3(off, 0, 0)
			var b: Vector3 = tops[i + 1] + Vector3(off, 0, 0)
			var prev := a
			for k in range(1, 9):
				var t := k / 8.0
				var p := a.lerp(b, t)
				p.y -= sin(t * PI) * 1.15
				_wire(prev, p)
				prev = p

func _wire(a: Vector3, b: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.022
	cm.bottom_radius = 0.022
	cm.height = a.distance_to(b)
	cm.material = mat(Color(0.05, 0.05, 0.07))
	mi.mesh = cm
	mi.position = (a + b) / 2
	add_child(mi)
	mi.look_at(b, Vector3.UP)
	mi.rotate_object_local(Vector3.RIGHT, PI / 2)

func _build_vending() -> void:
	# 路边自动售货机，雨后亮着
	for at in [Vector3(6.8, 0, 18), Vector3(6.8, 0, -8), Vector3(6.8, 0, -30)]:
		var flip := 1.0 if at.x < 0 else -1.0
		box(self, at + Vector3(0, 1.0, 0), Vector3(0.75, 2.0, 1.15), Color(0.72, 0.16, 0.14), 0, 0.35)
		box(self, at + Vector3(flip * 0.4, 1.25, 0), Vector3(0.06, 1.25, 0.85), Color(0.85, 0.93, 1.0), 2.4)
		var l := OmniLight3D.new()
		l.position = at + Vector3(flip * 1.1, 1.3, 0)
		l.light_color = Color(0.75, 0.86, 1.0)
		l.light_energy = 0.8
		l.omni_range = 6.0
		add_child(l)

func _build_sea() -> void:
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(150, 320)
	pm.subdivide_width = 48
	pm.subdivide_depth = 48
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec4 deep : source_color = vec4(0.04, 0.11, 0.24, 1.0);
uniform vec4 sunset : source_color = vec4(1.0, 0.52, 0.32, 1.0);
void vertex() {
	VERTEX.y += sin(VERTEX.x * 0.22 + TIME * 0.9) * 0.14 + cos(VERTEX.z * 0.16 + TIME * 0.7) * 0.12;
}
void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float sparkle = sin(UV.x * 420.0 + TIME * 2.2) * sin(UV.y * 380.0 - TIME * 1.7);
	vec3 col = mix(deep.rgb, sunset.rgb, clamp(fres * 1.15 + sparkle * 0.06, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.06;
	METALLIC = 0.75;
	SPECULAR = 1.0;
	EMISSION = sunset.rgb * fres * 0.12;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = shader
	pm.material = sm
	sea.mesh = pm
	sea.position = Vector3(-102, 0.12, -10)
	add_child(sea)
	# 浪花线：靠岸的白色泡沫带，缓慢涨落（在 _physics_process 里动）
	for i in range(3):
		var foam := MeshInstance3D.new()
		var fp := PlaneMesh.new()
		fp.size = Vector2(1.6 - i * 0.35, 300)
		var m := mat(Color(0.96, 0.90, 0.88, 0.55 - i * 0.13), 0.25, 0.3)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fp.material = m
		foam.mesh = fp
		foam.position = Vector3(-28.5 - i * 1.7, 0.09 + i * 0.012, -10)
		foam.name = "foam%d" % i
		add_child(foam)

func _build_mountains() -> void:
	# 右侧与远处山体：紫绿剪影，晚霞镶边
	var peaks := [
		[78.0, -70.0, 55.0, 34.0], [92.0, -18.0, 68.0, 42.0], [84.0, 38.0, 58.0, 30.0],
		[30.0, -118.0, 80.0, 38.0], [-38.0, -128.0, 70.0, 30.0], [105.0, 78.0, 75.0, 36.0],
	]
	for p in peaks:
		var m := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = p[2] * 0.06
		cm.bottom_radius = p[2]
		cm.height = p[3]
		cm.radial_segments = 9
		cm.material = mat(Color(0.14, 0.20, 0.24), 0, 0.85)
		m.mesh = cm
		m.position = Vector3(p[0], p[3] / 2 - 1.5, p[1])
		m.rotation.y = rng.randf_range(0, 3.14)
		add_child(m)
		# 山腰雾带
		var fog_band := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.top_radius = p[2] * 0.52
		fm.bottom_radius = p[2] * 0.66
		fm.height = 2.6
		fm.radial_segments = 24
		var fmat := mat(Color(0.95, 0.62, 0.52, 0.20), 0.3)
		fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fm.material = fmat
		fog_band.mesh = fm
		fog_band.position = Vector3(p[0], p[3] * 0.42, p[1])
		add_child(fog_band)

func _build_railway() -> void:
	# 沿海单线铁道：路左侧，枕木 + 双轨 + 道砟
	var ballast := MeshInstance3D.new()
	var bp := PlaneMesh.new()
	bp.size = Vector2(3.6, 190)
	bp.material = mat(Color(0.24, 0.22, 0.23), 0, 0.5, 0.1)
	ballast.mesh = bp
	ballast.position = Vector3(-6.2, 0.045, -12)
	add_child(ballast)
	for i in range(120):
		box(self, Vector3(-6.2, 0.09, 62 - i * 1.45), Vector3(2.3, 0.09, 0.42), Color(0.20, 0.15, 0.11), 0, 0.6)
	for side in [-0.72, 0.72]:
		var rail := box(self, Vector3(-6.2 + side, 0.20, -12), Vector3(0.09, 0.14, 190), Color(0.75, 0.72, 0.72), 0.12, 0.12)
		rail.material_override = mat(Color(0.78, 0.74, 0.74), 0.1, 0.1, 0.9)
	# 道口信号灯（红灯闪烁在 _physics_process）
	for cz in [24.0, -34.0]:
		box(self, Vector3(-4.2, 1.6, cz), Vector3(0.16, 3.2, 0.16), Color(0.85, 0.83, 0.80))
		box(self, Vector3(-4.2, 3.35, cz), Vector3(0.95, 0.42, 0.2), Color(0.10, 0.10, 0.12))
		for k in [-0.24, 0.24]:
			var lamp := MeshInstance3D.new()
			var sm2 := SphereMesh.new()
			sm2.radius = 0.13
			sm2.height = 0.26
			sm2.material = mat(Color(1.0, 0.16, 0.12), 2.4)
			lamp.mesh = sm2
			lamp.position = Vector3(-4.2 + k, 3.35, cz + 0.14)
			lamp.name = "crossing_lamp"
			add_child(lamp)
	# 列车：两节车厢，定时驶过
	train = Node3D.new()
	add_child(train)
	for c in range(2):
		var car := Node3D.new()
		car.position.z = c * 13.5
		train.add_child(car)
		box(car, Vector3(0, 1.85, 0), Vector3(2.7, 2.9, 12.6), Color(0.82, 0.84, 0.86), 0, 0.3)
		box(car, Vector3(0, 1.05, 0), Vector3(2.74, 0.65, 12.65), Color(0.16, 0.42, 0.62), 0, 0.35)
		box(car, Vector3(0, 3.42, 0), Vector3(2.45, 0.28, 12.2), Color(0.45, 0.46, 0.50), 0, 0.4)
		for wi in range(6):
			box(car, Vector3(1.37, 2.35, -5.0 + wi * 2.0), Vector3(0.05, 0.95, 1.45), Color(1.0, 0.78, 0.46), 1.9)
			box(car, Vector3(-1.37, 2.35, -5.0 + wi * 2.0), Vector3(0.05, 0.95, 1.45), Color(1.0, 0.78, 0.46), 1.9)
		for wz in [-4.6, 4.6]:
			box(car, Vector3(0, 0.38, wz), Vector3(2.1, 0.75, 2.6), Color(0.10, 0.10, 0.12))
	var head := OmniLight3D.new()
	head.position = Vector3(0, 1.6, -7.2)
	head.light_color = Color(1.0, 0.86, 0.60)
	head.light_energy = 2.2
	head.omni_range = 16.0
	train.add_child(head)
	box(train, Vector3(0, 1.6, -6.42), Vector3(0.5, 0.4, 0.08), Color(1.0, 0.90, 0.66), 3.2)
	train.position = Vector3(-6.2, 0.18, 130)


func _build_temple(at: Vector3) -> void:
	var t := Node3D.new()
	t.position = at
	add_child(t)
	var wall := Color(0.20, 0.16, 0.14)
	var roof := Color(0.11, 0.12, 0.17)
	box(t, Vector3(0, 3, 0), Vector3(30, 6, 12), wall, 0, 0.5)
	box(t, Vector3(0, 8.2, 0), Vector3(22, 4.4, 10), wall, 0, 0.5)
	for side in [-1, 1]:
		var r1 := box(t, Vector3(0, 7.15, side * 4.1), Vector3(36, 0.32, 9.6), roof, 0, 0.25)
		r1.rotation_degrees.x = side * 17
		var r2 := box(t, Vector3(0, 11.7, side * 3.3), Vector3(27, 0.32, 8.0), roof, 0, 0.25)
		r2.rotation_degrees.x = side * 17
	box(t, Vector3(0, 8.55, 0), Vector3(36, 0.35, 0.6), roof, 0, 0.25)
	box(t, Vector3(0, 12.9, 0), Vector3(27, 0.35, 0.6), roof, 0, 0.25)
	for i in range(-2, 3):
		box(t, Vector3(i * 5.4, 3.1, 6.06), Vector3(2.4, 3.2, 0.1), Color(1.0, 0.72, 0.38), 1.8)
	box(t, Vector3(0, 8.4, 5.06), Vector3(2.2, 2.6, 0.1), Color(1.0, 0.72, 0.38), 1.8)
	for i in range(3):
		box(t, Vector3(0, 0.25 + i * 0.28, 8.6 - i * 0.9), Vector3(9, 0.5, 1.6), Color(0.30, 0.30, 0.34), 0, 0.3)

func _build_forest() -> void:
	# 右侧山脚丛林
	for i in range(240):
		var x := rng.randf_range(17, 88)
		var z := rng.randf_range(-88, 70)
		var y := maxf(0.0, (x - 34.0) * 0.16) * rng.randf_range(0.4, 1.0)
		_pine(Vector3(x, y, z), rng.randf_range(1.0, 2.3))
	# 路边与海边零星松树
	for i in range(36):
		var x := rng.randf_range(-9.5, -6.0) if i % 2 == 0 else rng.randf_range(6.5, 11.0)
		_pine(Vector3(x, 0, rng.randf_range(-70, 55)), rng.randf_range(0.8, 1.5))
	# 远山轮廓上的树影
	for i in range(60):
		_pine(Vector3(rng.randf_range(45, 95), rng.randf_range(4, 16), rng.randf_range(-95, 60)), rng.randf_range(1.8, 3.0))

func _pine(at: Vector3, s: float) -> void:
	var t := Node3D.new()
	t.position = at
	t.scale = Vector3.ONE * s
	add_child(t)
	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.26
	cyl.height = 1.7
	cyl.material = mat(Color(0.14, 0.10, 0.08), 0, 0.45)
	trunk.mesh = cyl
	trunk.position.y = 0.85
	t.add_child(trunk)
	for i in range(3):
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 2.0 - i * 0.48
		cm.height = 2.8
		cm.material = mat(Color(0.05, 0.13, 0.11), 0, 0.5)
		cone.mesh = cm
		cone.position.y = 2.6 + i * 1.6
		t.add_child(cone)

func _build_lamps() -> void:
	for i in range(9):
		var z := 36.0 - i * 11.0
		for side in [-1, 1]:
			var at := Vector3(side * 5.4, 0, z)
			box(self, at + Vector3(0, 1.7, 0), Vector3(0.18, 3.4, 0.18), Color(0.09, 0.09, 0.11), 0, 0.35)
			box(self, at + Vector3(-side * 0.55, 3.42, 0), Vector3(1.25, 0.14, 0.16), Color(0.09, 0.09, 0.11), 0, 0.35)
			box(self, at + Vector3(-side * 1.05, 3.28, 0), Vector3(0.55, 0.22, 0.55), Color(1.0, 0.74, 0.40), 2.6)
			var light := OmniLight3D.new()
			light.position = at + Vector3(-side * 1.05, 3.2, 0)
			light.light_color = Color(1.0, 0.72, 0.40)
			light.light_energy = 1.25
			light.omni_range = 12.0
			add_child(light)

func _build_puddles() -> void:
	# 积水：不规则叠片 + 菲涅尔反射晚霞，涟漪扰动
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, specular_schlick_ggx;
uniform vec4 deep : source_color = vec4(0.10, 0.09, 0.14, 0.88);
uniform vec4 sky_reflect : source_color = vec4(0.82, 0.44, 0.36, 1.0);
uniform float time_scale = 1.0;
void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float ripple = sin(UV.x * 90.0 + TIME * 1.6 * time_scale) * sin(UV.y * 80.0 - TIME * 1.3 * time_scale);
	vec3 col = mix(deep.rgb, sky_reflect.rgb, clamp(0.12 + fres * 0.80 + ripple * 0.05, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = deep.a;
	ROUGHNESS = 0.05;
	METALLIC = 0.85;
	SPECULAR = 1.0;
	EMISSION = sky_reflect.rgb * fres * 0.10;
}
"""
	for i in range(40):
		var on_road := i < 26
		var cx := rng.randf_range(-3.4, 3.4) if on_road else rng.randf_range(-8.2, 8.2)
		var cz := rng.randf_range(-52, 44)
		var base_r := rng.randf_range(0.9, 2.3)
		var blobs := rng.randi_range(3, 5)
		for b in range(blobs):
			var p := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			var r := base_r * rng.randf_range(0.45, 0.95)
			cm.top_radius = r
			cm.bottom_radius = r
			cm.height = 0.012
			cm.radial_segments = 28
			var sm := ShaderMaterial.new()
			sm.shader = shader
			sm.set_shader_parameter("time_scale", rng.randf_range(0.7, 1.4))
			cm.material = sm
			p.mesh = cm
			p.position = Vector3(cx + rng.randf_range(-base_r, base_r) * 0.75, 0.032 + b * 0.0012, cz + rng.randf_range(-base_r, base_r) * 0.5)
			p.scale = Vector3(rng.randf_range(0.8, 1.35), 1, rng.randf_range(0.4, 0.75))
			p.rotation.y = rng.randf_range(0, 3.14)
			add_child(p)
		ripples.append({"pos": Vector3(cx, 0.055, cz), "r": base_r, "phase": rng.randf_range(0, 6.28)})
	for rp in ripples:
		for k in range(2):
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.97
			tm.outer_radius = 1.0
			var m := mat(Color(1.0, 0.82, 0.72, 0.4), 0.35)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			tm.material = m
			ring.mesh = tm
			ring.position = rp.pos
			ring.scale = Vector3(0.2, 0.015, 0.2)
			add_child(ring)
			rp["ring%d" % k] = ring

func _build_drips() -> void:
	# 雨停后的细雾 + 屋檐水汽
	var p := GPUParticles3D.new()
	p.amount = 500
	p.lifetime = 9.0
	p.preprocess = 9.0
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.4, -0.25, 0.1)
	pm.spread = 20.0
	pm.initial_velocity_min = 0.35
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3.ZERO
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30, 5, 60)
	pm.scale_min = 1.4
	pm.scale_max = 3.2
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.35)
	var m := mat(Color(1.0, 0.78, 0.70, 0.10), 0.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = m
	p.draw_pass_1 = q
	p.position = Vector3(0, 3.5, -10)
	add_child(p)

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, 0.1, 42)
	add_child(player)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.72
	shape.shape = capsule
	shape.position.y = 0.88
	player.add_child(shape)
	camera = Camera3D.new()
	camera.fov = 68
	camera.position = Vector3(0, 1.62, 0)
	player.add_child(camera)
	# 第一人称手提灯（右下角）
	var lamp := box(camera, Vector3(0.42, -0.38, -0.72), Vector3(0.13, 0.19, 0.13), Color(1.0, 0.76, 0.42), 2.2)
	lamp.rotation_degrees = Vector3(4, 12, 0)
	box(camera, Vector3(0.42, -0.26, -0.72), Vector3(0.17, 0.035, 0.17), Color(0.10, 0.09, 0.10))
	var light := OmniLight3D.new()
	light.position = Vector3(0.42, -0.32, -0.75)
	light.light_color = Color(1.0, 0.74, 0.42)
	light.light_energy = 1.15
	light.omni_range = 10.0
	camera.add_child(light)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var title := Label.new()
	title.text = "晚 霞 · 雨 后"
	title.add_theme_font_size_override("font_size", 24)
	title.modulate = Color(1, 0.92, 0.86, 0.92)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.position = Vector2(-72, 16)
	layer.add_child(title)
	var hint := Label.new()
	hint.text = "WASD 移动 · 鼠标转视角 · Shift 跑 · 沿着路，走到古寺"
	hint.add_theme_font_size_override("font_size", 15)
	hint.modulate = Color(0.88, 0.80, 0.78, 0.85)
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position = Vector2(-185, -42)
	layer.add_child(hint)
	fps_label = Label.new()
	fps_label.add_theme_font_size_override("font_size", 16)
	fps_label.position = Vector2(18, 14)
	fps_label.modulate = Color(1, 0.95, 0.88, 0.9)
	layer.add_child(fps_label)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.0024
		pitch = clamp(pitch - event.relative.y * 0.0024, -1.25, 1.25)
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): input_dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): input_dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): input_dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): input_dir.y += 1
	var running := Input.is_key_pressed(KEY_SHIFT)
	var speed := 8.6 if running else 4.9
	var dir := Basis(Vector3.UP, yaw) * Vector3(input_dir.x, 0, input_dir.y)
	if dir.length() > 0:
		dir = dir.normalized()
	player.velocity.x = dir.x * speed
	player.velocity.z = dir.z * speed
	player.velocity.y = -9.8 if not player.is_on_floor() else -0.5
	player.move_and_slide()
	player.position.x = clamp(player.position.x, -WORLD, WORLD)
	player.position.z = clamp(player.position.z, -WORLD, WORLD)
	player.rotation.y = yaw
	# 走路头部起伏 + 灯晃
	if input_dir.length() > 0:
		bob += delta * (11.0 if running else 7.5)
	camera.position.y = 1.62 + sin(bob) * 0.045
	camera.rotation.x = pitch
	camera.rotation.z = sin(bob * 0.5) * 0.006
	# 列车驶过（约每 26 秒一趟）
	train_t += delta
	var cycle := fmod(train_t, 26.0)
	if cycle < 9.0:
		train.position.z = lerpf(125.0, -150.0, cycle / 9.0)
	else:
		train.position.z = 400.0
	# 浪花涨落
	var tt := Time.get_ticks_msec() / 1000.0
	for i in range(3):
		var foam := get_node_or_null("foam%d" % i) as MeshInstance3D
		if foam:
			foam.position.x = -28.5 - i * 1.7 + sin(tt * 0.55 - i * 0.7) * 0.85
	# 道口红灯交替闪
	var blink := int(tt * 1.6) % 2 == 0
	for lamp in get_tree().get_nodes_in_group("crossing"):
		pass
	for child in get_children():
		if child.name == "crossing_lamp":
			(child as MeshInstance3D).visible = blink if child.position.x < -4.2 else not blink
	fps_label.text = "FPS %d" % Engine.get_frames_per_second()
	# 涟漪扩散
	var t := Time.get_ticks_msec() / 1000.0
	for rp in ripples:
		for k in range(2):
			var ring: MeshInstance3D = rp["ring%d" % k]
			var ph := fmod(t * 0.45 + rp.phase + k * 0.5, 1.0)
			var sc: float = lerpf(0.15, rp.r * 0.85, ph)
			ring.scale = Vector3(sc, 0.02, sc * 0.62)
			var m := ring.mesh.material as StandardMaterial3D
			m.albedo_color.a = 0.45 * (1.0 - ph)
