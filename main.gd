extends Node3D
## 晚霞 · Sunset Snow —— 雨后的晚霞，第一人称散步。
## WASD 移动，鼠标转视角，Shift 跑，Esc 释放鼠标。

const WORLD := 170.0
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
var puddle_spots: Array = []
var step_acc := 0.0
var audio_players := {}
var horn_done := false
var gull_timer := 3.0
var bell_timer := 0.0
var birds: Array = []
var tex_cache := {}
var sky_mat: ShaderMaterial
var sun_light: DirectionalLight3D
var day_t := 0.72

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

func tex(name: String) -> ImageTexture:
	if tex_cache.has(name):
		return tex_cache[name]
	var b64 := ""
	for i in range(64):
		var path := "res://assets/tex_b64/%s.%02d.txt" % [name, i]
		if not FileAccess.file_exists(path):
			break
		b64 += FileAccess.open(path, FileAccess.READ).get_as_text()
	var img := Image.new()
	var raw := Marshalls.base64_to_raw(b64.replace("\n", ""))
	if img.load_jpg_from_buffer(raw) != OK:
		img.load_png_from_buffer(raw)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	tex_cache[name] = t
	return t

func mat_tex(name: String, tint: Color, rough := 0.85, uv_scale := 1.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex(name)
	m.albedo_color = tint
	m.roughness = rough
	m.metallic = metal
	m.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	if FileAccess.file_exists("res://assets/tex_b64/%s_n.00.txt" % name):
		m.normal_enabled = true
		m.normal_texture = tex(name + "_n")
		m.normal_scale = 0.85
	if FileAccess.file_exists("res://assets/tex_b64/%s_r.00.txt" % name):
		m.roughness_texture = tex(name + "_r")
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

func box_tex(parent: Node3D, pos: Vector3, size: Vector3, name: String, tint: Color, rough := 0.85, uv_scale := 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat_tex(name, tint, rough, uv_scale)
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi

func soft_dot() -> ImageTexture:
	if tex_cache.has("_dot"):
		return tex_cache["_dot"]
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			var d := Vector2(x - 64, y - 64).length() / 64.0
			img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d, 0.0, 1.0) ** 2))
	var t := ImageTexture.create_from_image(img)
	tex_cache["_dot"] = t
	return t

func collide(parent: Node3D, pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	body.position = pos
	parent.add_child(body)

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
	var s := ShaderMaterial.new()
	var sky_shader := Shader.new()
	sky_shader.code = """
shader_type sky;
uniform float day_phase = 0.72;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void sky() {
	float h = clamp(EYEDIR.y, -0.08, 1.0);
	float sun_amt = clamp(1.0 - abs(day_phase - 0.72) * 3.2, 0.0, 1.0);
	vec3 zenith = mix(vec3(0.10, 0.16, 0.34), vec3(0.22, 0.30, 0.55), sun_amt);
	vec3 horizon = mix(vec3(0.55, 0.42, 0.48), vec3(1.0, 0.55, 0.32), sun_amt);
	vec3 col = mix(horizon, zenith, pow(max(h, 0.0), 0.55));
	vec2 uv = EYEDIR.xz / (abs(EYEDIR.y) + 0.18);
	float cl = noise(uv * 1.6 + vec2(TIME * 0.008, 0.0)) * 0.6 + noise(uv * 3.8 + vec2(TIME * 0.014, 3.7)) * 0.4;
	float cloud = smoothstep(0.52, 0.78, cl) * smoothstep(0.0, 0.16, h);
	vec3 cloud_col = mix(vec3(0.42, 0.36, 0.48), vec3(1.0, 0.62, 0.48), sun_amt * (1.0 - h));
	col = mix(col, cloud_col, cloud * 0.75);
	float sun_disc = pow(max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0), 350.0);
	col += vec3(1.0, 0.55, 0.30) * sun_disc * 2.4;
	float glow = pow(max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0), 6.0);
	col += vec3(0.95, 0.45, 0.25) * glow * 0.35 * sun_amt;
	COLOR = col;
}
"""
	s.shader = sky_shader
	sky_mat = s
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
	# Forward+ 高级光照：屏幕空间反射/环境光遮蔽/间接光/体积雾
	e.ssr_enabled = true
	e.ssr_max_steps = 128
	e.ssr_fade_in = 0.15
	e.ssr_fade_out = 2.0
	e.ssao_enabled = true
	e.ssao_radius = 1.2
	e.ssao_intensity = 1.4
	e.ssil_enabled = true
	e.ssil_radius = 4.0
	e.ssil_intensity = 0.9
	e.sdfgi_enabled = true
	e.sdfgi_use_occlusion = true
	e.sdfgi_bounce_feedback = 0.6
	e.sdfgi_energy = 0.85
	e.volumetric_fog_enabled = true
	e.volumetric_fog_density = 0.012
	e.volumetric_fog_albedo = Color(0.96, 0.62, 0.50)
	e.volumetric_fog_emission = Color(0.30, 0.14, 0.10)
	e.volumetric_fog_length = 140.0
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.12
	e.adjustment_contrast = 1.04
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.56, 0.32)
	sun.light_energy = 1.9
	sun.rotation_degrees = Vector3(-7, 180, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	sun_light = sun
	add_child(sun)

	# 地面分区：草地（右）/ 沙滩（左）/ 沿海路
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(WORLD * 2, WORLD * 2)
	plane.material = mat_tex("grass", Color(0.58, 0.65, 0.58), 0.75, 70.0)
	ground.mesh = plane
	ground.position = Vector3(28, -0.02, 0)
	add_child(ground)
	var beach := MeshInstance3D.new()
	var bp := PlaneMesh.new()
	bp.size = Vector2(26, WORLD * 2)
	bp.material = mat_tex("sand", Color(0.74, 0.64, 0.62), 0.55, 1.0, 0.05)
	(bp.material as StandardMaterial3D).uv1_scale = Vector3(10.0, 70.0, 1.0)
	beach.mesh = bp
	beach.position = Vector3(-17, 0.0, 0)
	add_child(beach)
	var road := MeshInstance3D.new()
	var rp := PlaneMesh.new()
	rp.size = Vector2(7.5, 300)
	rp.material = mat_tex("asphalt", Color(0.66, 0.64, 0.70), 0.52, 1.0, 0.06)
	(rp.material as StandardMaterial3D).uv1_scale = Vector3(3.0, 60.0, 1.0)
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
	_build_station()
	_build_shrine()
	_build_lighthouse()
	_build_boats()
	_build_details()
	_build_birds()
	_build_audio()

func _build_clouds() -> void:
	# 雨后云层：多球团簇，顶面染粉、底部紫灰，有厚度感
	for i in range(30):
		var ang := rng.randf_range(-1.35, 1.35)
		var dist := rng.randf_range(100, 175)
		var center := Vector3(sin(ang) * dist, rng.randf_range(30, 58), -cos(ang) * dist)
		var puffs := rng.randi_range(5, 9)
		var base_r := rng.randf_range(5.0, 10.0)
		for k in range(puffs):
			var c := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = base_r * rng.randf_range(0.45, 1.0)
			sm.height = sm.radius * 2
			sm.radial_segments = 18
			sm.rings = 12
			var lift := rng.randf_range(-0.35, 1.0)
			var col := Color(0.38, 0.32, 0.50, 0.88).lerp(Color(1.0, 0.60, 0.47, 0.92), clampf(0.35 + lift * 0.6, 0.0, 1.0))
			var m := mat(col, 0.22)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 1.0
			sm.material = m
			c.mesh = sm
			c.position = center + Vector3(rng.randf_range(-1, 1) * base_r * 1.7, lift * base_r * 0.42, rng.randf_range(-1, 1) * base_r * 0.7)
			c.scale = Vector3(rng.randf_range(1.15, 1.7), rng.randf_range(0.55, 0.85), 1.0)
			add_child(c)
		# 云底暗面
		var under := MeshInstance3D.new()
		var um := SphereMesh.new()
		um.radius = base_r * 1.15
		um.height = um.radius * 2
		um.radial_segments = 18
		um.rings = 10
		var umat := mat(Color(0.30, 0.26, 0.42, 0.75), 0.08)
		umat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		um.material = umat
		under.mesh = um
		under.position = center + Vector3(0, -base_r * 0.34, 0)
		under.scale = Vector3(2.1, 0.30, 1.0)
		add_child(under)

func _house(at: Vector3, w: float, h: float, d: float, wall_c: Color, flip: float) -> void:
	var t := Node3D.new()
	t.position = at
	t.rotation.y = flip + rng.randf_range(-0.035, 0.035)
	add_child(t)
	box_tex(t, Vector3(0, h / 2, 0), Vector3(w, h, d), "plaster", wall_c * 1.9, 0.65, 2.2)
	collide(t, Vector3(0, h / 2, 0), Vector3(w, h, d))
	# 一楼店面/玄关凸出（随机）
	if rng.randf() < 0.55:
		box(t, Vector3(rng.randf_range(-w/4, w/4), 1.35, d/2 + 0.55), Vector3(w * rng.randf_range(0.45, 0.7), 2.7, 1.1), wall_c.darkened(0.12), 0, 0.5)
		box(t, Vector3(0, 2.85, d/2 + 0.7), Vector3(w * 0.75, 0.14, 1.6), Color(0.14, 0.14, 0.18), 0, 0.3)
	# 坡屋顶：倾角、颜色随机，湿瓦反光
	var roof_c: Color = [Color(0.13,0.13,0.18), Color(0.20,0.14,0.12), Color(0.12,0.16,0.16), Color(0.24,0.16,0.13)][rng.randi_range(0,3)]
	var tilt := rng.randf_range(19, 33)
	for side in [-1, 1]:
		var r := box_tex(t, Vector3(0, h + d * 0.16, side * d * 0.27), Vector3(w + rng.randf_range(0.8, 1.8), 0.2, d * 0.68), "roof", roof_c * 2.6, 0.30, 3.0)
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
	box_tex(t, Vector3(0, 0.28, 0), Vector3(w + 0.35, 0.56, d + 0.35), "concrete", Color(0.8, 0.78, 0.78), 0.7, 3.0)
	for px in [-w/2 + 0.35, w/2 - 0.35]:
		var pillar := MeshInstance3D.new()
		var pc := CylinderMesh.new()
		pc.top_radius = 0.09
		pc.bottom_radius = 0.11
		pc.height = 2.6
		pc.material = mat_tex("wood", Color(1, 1, 1), 0.7, 1.2)
		pillar.mesh = pc
		pillar.position = Vector3(px, 1.3, d/2 + 1.05)
		t.add_child(pillar)
	box_tex(t, Vector3(0, 2.72, d/2 + 0.55), Vector3(w + 0.4, 0.12, 1.35), "roof", Color(1.6, 1.5, 1.6), 0.45, 3.0)
	box_tex(t, Vector3(0, h - 0.06, d/2 + 0.18), Vector3(w + 0.5, 0.14, 0.16), "metal", Color(0.7, 0.7, 0.74), 0.4, 2.0)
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
		[15.0, 48.0], [13.0, 66.0], [18.0, 84.0], [14.0, -64.0], [17.0, -82.0],
		[13.5, -100.0], [19.0, -118.0], [15.0, 104.0], [22.0, 58.0], [23.0, -72.0],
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
		box_tex(self, at + Vector3(0, 1.0, 0), Vector3(0.75, 2.0, 1.15), "metal", Color(1.5, 0.42, 0.38), 0.4, 1.2)
		collide(self, at + Vector3(0, 1.0, 0), Vector3(0.85, 2.0, 1.25))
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
	pm.size = Vector2(190, 520)
	pm.subdivide_width = 48
	pm.subdivide_depth = 48
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec4 deep : source_color = vec4(0.03, 0.10, 0.22, 1.0);
uniform vec4 shallow : source_color = vec4(0.10, 0.34, 0.42, 1.0);
uniform vec4 sunset : source_color = vec4(1.0, 0.50, 0.30, 1.0);
float wave(vec2 p, vec2 dir, float freq, float speed) {
	return sin(dot(p, dir) * freq + TIME * speed);
}
void vertex() {
	VERTEX.y += sin(VERTEX.x * 0.20 + TIME * 0.85) * 0.13 + cos(VERTEX.z * 0.15 + TIME * 0.65) * 0.11;
}
void fragment() {
	vec2 p = UV * vec2(90.0, 190.0);
	float w1 = wave(p, vec2(0.8, 0.6), 1.15, 1.25);
	float w2 = wave(p, vec2(-0.5, 0.9), 2.3, 1.8);
	float w3 = wave(p, vec2(0.2, -1.0), 4.6, 2.6);
	NORMAL_MAP = normalize(vec3(w1 * 0.22 + w3 * 0.08, w2 * 0.20 - w3 * 0.06, 1.0));
	NORMAL_MAP_DEPTH = 0.85;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.6);
	float shore = smoothstep(0.62, 1.0, UV.x);
	vec3 base = mix(deep.rgb, shallow.rgb, shore * 0.75);
	vec3 col = mix(base, sunset.rgb, clamp(fres * 1.05, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.045;
	METALLIC = 0.88;
	SPECULAR = 1.0;
	float glitter = pow(max(0.0, w1 * w2), 6.0) * 1.6;
	EMISSION = sunset.rgb * (fres * 0.10 + glitter * 0.35);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = shader
	pm.material = sm
	sea.mesh = pm
	sea.position = Vector3(-122, 0.12, -10)
	add_child(sea)
	var probe := ReflectionProbe.new()
	probe.position = Vector3(-18, 6, 0)
	probe.size = Vector3(90, 24, 220)
	probe.intensity = 1.6
	probe.update_mode = ReflectionProbe.UPDATE_ALWAYS
	add_child(probe)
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
		cm.radial_segments = 42
		cm.material = mat_tex("grass", Color(0.34, 0.44, 0.42), 0.9, 14.0)
		m.mesh = cm
		m.position = Vector3(p[0], p[3] / 2 - 1.5, p[1])
		m.rotation.y = rng.randf_range(0, 3.14)
		m.scale = Vector3(1.25, 1.0, 0.82)
		add_child(m)
		for k in range(3):
			var sub := MeshInstance3D.new()
			var sc := CylinderMesh.new()
			sc.top_radius = p[2] * 0.05
			sc.bottom_radius = p[2] * rng.randf_range(0.42, 0.62)
			sc.height = p[3] * rng.randf_range(0.5, 0.75)
			sc.radial_segments = 36
			sc.material = mat_tex("ballast", Color(0.42, 0.48, 0.50), 0.92, 10.0)
			sub.mesh = sc
			sub.position = Vector3(p[0] + rng.randf_range(-1, 1) * p[2] * 0.55, sc.height / 2 - 1.5, p[1] + rng.randf_range(-1, 1) * p[2] * 0.4)
			sub.scale = Vector3(1.3, 1.0, 0.8)
			add_child(sub)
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
	bp.size = Vector2(3.6, 340)
	bp.material = mat_tex("ballast", Color(0.8,0.78,0.78), 0.7, 40.0)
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
		box_tex(car, Vector3(0, 1.85, 0), Vector3(2.7, 2.9, 12.6), "train", Color(1, 1, 1), 0.32, 1.0)
		collide(car, Vector3(0, 1.85, 0), Vector3(2.8, 3.2, 12.8))
		box(car, Vector3(0, 1.05, 0), Vector3(2.74, 0.65, 12.65), Color(0.16, 0.42, 0.62), 0, 0.35)
		box_tex(car, Vector3(0, 3.42, 0), Vector3(2.45, 0.28, 12.2), "metal", Color(0.75, 0.76, 0.80), 0.45, 3.0)
		for wi in range(6):
			box(car, Vector3(1.37, 2.35, -5.0 + wi * 2.0), Vector3(0.05, 0.95, 1.45), Color(1.0, 0.78, 0.46), 1.9)
			box(car, Vector3(-1.37, 2.35, -5.0 + wi * 2.0), Vector3(0.05, 0.95, 1.45), Color(1.0, 0.78, 0.46), 1.9)
		for wz in [-4.6, 4.6]:
			box_tex(car, Vector3(0, 0.38, wz), Vector3(2.1, 0.75, 2.6), "metal", Color(0.32, 0.32, 0.36), 0.55, 2.0)
			for wx in [-0.78, 0.78]:
				for wz2 in [-0.85, 0.85]:
					var wheel := MeshInstance3D.new()
					var wc := CylinderMesh.new()
					wc.top_radius = 0.42
					wc.bottom_radius = 0.42
					wc.height = 0.16
					wc.material = mat_tex("metal", Color(0.45, 0.45, 0.5), 0.35, 1.0)
					wheel.mesh = wc
					wheel.position = Vector3(wx, 0.42, wz + wz2)
					wheel.rotation_degrees.z = 90
					car.add_child(wheel)
		for dz in [-3.4, 3.4]:
			box_tex(car, Vector3(1.38, 1.75, dz), Vector3(0.06, 2.15, 1.25), "metal", Color(0.85, 0.88, 0.92), 0.35, 1.0)
			box_tex(car, Vector3(-1.38, 1.75, dz), Vector3(0.06, 2.15, 1.25), "metal", Color(0.85, 0.88, 0.92), 0.35, 1.0)
		if c == 0:
			for arm in [-1, 1]:
				var a1 := box_tex(car, Vector3(0, 4.05, arm * 0.55), Vector3(0.07, 1.15, 0.07), "metal", Color(0.5, 0.5, 0.55), 0.4, 1.0)
				a1.rotation_degrees.x = arm * 42
			box_tex(car, Vector3(0, 4.62, 0), Vector3(1.7, 0.08, 0.34), "metal", Color(0.4, 0.4, 0.45), 0.4, 1.0)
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
	for i in range(420):
		var x := rng.randf_range(17, 88)
		var z := rng.randf_range(-150, 130)
		var y := maxf(0.0, (x - 34.0) * 0.16) * rng.randf_range(0.4, 1.0)
		_pine(Vector3(x, y, z), rng.randf_range(1.0, 2.3))
	# 路边与海边零星松树
	for i in range(36):
		var x := rng.randf_range(-12.5, -9.8) if i % 2 == 0 else rng.randf_range(6.5, 11.0)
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
	cyl.top_radius = 0.13
	cyl.bottom_radius = 0.28
	cyl.height = 2.6
	cyl.material = mat_tex("bark", Color(0.95, 0.9, 0.85), 0.85, 2.0)
	trunk.mesh = cyl
	trunk.position.y = 1.3
	trunk.rotation_degrees.z = rng.randf_range(-4, 4)
	t.add_child(trunk)
	if at.x < 16.0:
		# 近景树：分枝 + 树叶卡片，节支分明
		collide(t, Vector3(0, 1.3, 0), Vector3(0.55, 2.6, 0.55))
		for b in range(7):
			var ang := rng.randf_range(0, TAU)
			var by := 2.1 + b * 0.55
			var branch := MeshInstance3D.new()
			var bc := CylinderMesh.new()
			bc.top_radius = 0.035
			bc.bottom_radius = 0.09
			bc.height = rng.randf_range(1.5, 2.3)
			bc.material = mat_tex("bark", Color(0.9, 0.85, 0.8), 0.85, 1.5)
			branch.mesh = bc
			branch.position = Vector3(cos(ang) * 0.75, by + 0.35, sin(ang) * 0.75)
			branch.rotation_degrees = Vector3(sin(ang) * 58, 0, -cos(ang) * 58)
			t.add_child(branch)
			for k in range(2):
				var leaf := MeshInstance3D.new()
				var q := QuadMesh.new()
				var qs := rng.randf_range(1.9, 2.8)
				q.size = Vector2(qs, qs * 0.8)
				var lm := mat_tex("leaves", Color(0.55, 0.72, 0.58), 0.9, 1.0)
				lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				lm.alpha_scissor_threshold = 0.42
				lm.cull_mode = BaseMaterial3D.CULL_DISABLED
				q.material = lm
				leaf.mesh = q
				leaf.position = Vector3(cos(ang) * rng.randf_range(1.0, 1.7), by + rng.randf_range(0.5, 1.0), sin(ang) * rng.randf_range(1.0, 1.7))
				leaf.rotation_degrees = Vector3(rng.randf_range(-24, 24), rng.randf_range(0, 180), rng.randf_range(-16, 16))
				t.add_child(leaf)
		var top_leaf := MeshInstance3D.new()
		var tq := QuadMesh.new()
		tq.size = Vector2(2.4, 2.0)
		var tm := mat_tex("leaves", Color(0.55, 0.72, 0.58), 0.9, 1.0)
		tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		tm.alpha_scissor_threshold = 0.42
		tm.cull_mode = BaseMaterial3D.CULL_DISABLED
		tq.material = tm
		top_leaf.mesh = tq
		top_leaf.position.y = 6.1
		t.add_child(top_leaf)
	else:
		for i in range(3):
			var cone := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.02
			cm.bottom_radius = 2.0 - i * 0.48
			cm.height = 2.8
			cm.material = mat_tex("leaves", Color(0.42, 0.62, 0.48), 0.9, 3.0)
			cone.mesh = cm
			cone.position.y = 2.9 + i * 1.6
			t.add_child(cone)

func _build_lamps() -> void:
	for i in range(9):
		var z := 36.0 - i * 11.0
		for side in [-1, 1]:
			var at := Vector3(side * 5.4, 0, z)
			box_tex(self, at + Vector3(0, 1.7, 0), Vector3(0.18, 3.4, 0.18), "metal", Color(0.35, 0.35, 0.4), 0.45, 1.5)
			collide(self, at + Vector3(0, 1.7, 0), Vector3(0.3, 3.4, 0.3))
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
uniform vec4 deep : source_color = vec4(0.16, 0.15, 0.20, 0.62);
uniform vec4 sky_reflect : source_color = vec4(0.82, 0.44, 0.36, 1.0);
uniform float time_scale = 1.0;
void fragment() {
	vec2 pp = UV * 24.0;
	float w1 = sin(pp.x * 2.1 + TIME * 1.5 * time_scale) * cos(pp.y * 1.7 - TIME * 1.2 * time_scale);
	float w2 = sin((pp.x + pp.y) * 3.4 - TIME * 2.1 * time_scale);
	NORMAL_MAP = normalize(vec3(w1 * 0.15 + w2 * 0.06, w2 * 0.12 - w1 * 0.05, 1.0));
	NORMAL_MAP_DEPTH = 0.6;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	vec3 col = mix(deep.rgb, sky_reflect.rgb, clamp(0.10 + fres * 0.82, 0.0, 1.0));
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
		puddle_spots.append(Vector3(cx, 0, cz))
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
	m.albedo_texture = soft_dot()
	q.material = m
	p.draw_pass_1 = q
	p.position = Vector3(0, 3.5, -10)
	add_child(p)

func _label3d(parent: Node3D, text: String, pos: Vector3, size: int, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.0042
	l.modulate = col
	l.outline_size = 6
	l.outline_modulate = Color(0.08, 0.07, 0.09)
	l.position = pos
	l.rotation.y = PI / 2
	parent.add_child(l)

func _build_station() -> void:
	# 小站台：站牌、候车棚、长椅、时刻表
	var t := Node3D.new()
	t.position = Vector3(-3.4, 0, 6)
	add_child(t)
	box_tex(t, Vector3(0, 0.28, 0), Vector3(2.6, 0.56, 20), "concrete", Color(0.88, 0.85, 0.85), 0.62, 6.0)
	collide(t, Vector3(0, 0.28, 0), Vector3(2.6, 0.56, 20))
	box(t, Vector3(1.18, 0.58, 0), Vector3(0.28, 0.04, 20), Color(0.92, 0.78, 0.30), 0.15, 0.5)
	for z in [-7.0, 0.0, 7.0]:
		box(t, Vector3(-0.9, 1.9, z), Vector3(0.16, 2.8, 0.16), Color(0.30, 0.34, 0.36))
	var roof := box(t, Vector3(-0.2, 3.45, 0), Vector3(3.0, 0.16, 15), Color(0.16, 0.22, 0.28), 0, 0.3)
	roof.rotation_degrees.z = 6
	for z in [-4.5, 2.5]:
		box_tex(t, Vector3(-0.55, 0.95, z), Vector3(0.55, 0.1, 2.6), "wood", Color(1, 1, 1), 0.7, 1.5)
		box(t, Vector3(-0.85, 1.3, z), Vector3(0.09, 0.7, 2.6), Color(0.42, 0.28, 0.16))
	box(t, Vector3(-1.05, 1.75, -1.2), Vector3(0.08, 1.5, 1.1), Color(0.92, 0.90, 0.84), 0.35)
	box(t, Vector3(0.55, 2.75, 8.6), Vector3(0.12, 1.35, 3.4), Color(0.13, 0.29, 0.45), 0.35)
	box(t, Vector3(0.55, 1.55, 7.3), Vector3(0.14, 1.5, 0.14), Color(0.30, 0.32, 0.35))
	box(t, Vector3(0.55, 1.55, 9.9), Vector3(0.14, 1.5, 0.14), Color(0.30, 0.32, 0.35))
	_label3d(t, "夕凪駅", Vector3(0.68, 2.98, 8.6), 72, Color(0.97, 0.95, 0.91))
	_label3d(t, "ゆうなぎ", Vector3(0.68, 2.42, 8.6), 40, Color(0.82, 0.87, 0.93))

func _build_shrine() -> void:
	# 海边小神社：鸟居、石灯笼、绘马
	var t := Node3D.new()
	t.position = Vector3(10.5, 0, -34)
	t.rotation.y = -0.5
	add_child(t)
	var red := Color(0.72, 0.16, 0.12)
	for x in [-1.7, 1.7]:
		var p := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.24
		cm.bottom_radius = 0.30
		cm.height = 4.6
		cm.material = mat(red, 0, 0.45)
		p.mesh = cm
		p.position = Vector3(x, 2.3, 0)
		t.add_child(p)
	var top := box(t, Vector3(0, 4.85, 0), Vector3(5.4, 0.42, 0.55), red, 0, 0.4)
	top.rotation_degrees.z = 0
	box(t, Vector3(0, 4.15, 0), Vector3(4.4, 0.32, 0.42), red, 0, 0.4)
	box(t, Vector3(0, 4.5, 0), Vector3(0.34, 0.75, 0.4), red, 0, 0.4)
	# 小社殿
	box(t, Vector3(0, 1.15, -4.6), Vector3(3.4, 2.3, 2.6), Color(0.34, 0.22, 0.14), 0, 0.55)
	for side in [-1, 1]:
		var r := box(t, Vector3(0, 2.85, -4.6 + side * 0.85), Vector3(4.4, 0.2, 2.2), Color(0.16, 0.15, 0.18), 0, 0.3)
		r.rotation_degrees.x = side * 28
	box(t, Vector3(0, 1.2, -3.28), Vector3(1.1, 1.7, 0.08), Color(1.0, 0.74, 0.42), 1.5)
	for x in [-2.6, 2.6]:
		box(t, Vector3(x, 0.55, -1.8), Vector3(0.42, 1.1, 0.42), Color(0.48, 0.48, 0.50), 0, 0.5)
		box(t, Vector3(x, 1.32, -1.8), Vector3(0.55, 0.45, 0.55), Color(1.0, 0.76, 0.44), 1.9)
		box(t, Vector3(x, 1.68, -1.8), Vector3(0.85, 0.18, 0.85), Color(0.40, 0.40, 0.44), 0, 0.45)

func _build_lighthouse() -> void:
	var t := Node3D.new()
	t.position = Vector3(-24, 0, -78)
	add_child(t)
	for i in range(5):
		var seg := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.55 - i * 0.11
		cm.bottom_radius = 1.66 - i * 0.11
		cm.height = 3.0
		cm.material = mat(Color(0.92, 0.90, 0.88) if i % 2 == 0 else Color(0.74, 0.20, 0.16), 0, 0.45)
		seg.mesh = cm
		seg.position.y = 1.5 + i * 3.0
		t.add_child(seg)
	box(t, Vector3(0, 15.6, 0), Vector3(1.9, 1.5, 1.9), Color(1.0, 0.86, 0.55), 3.0)
	box(t, Vector3(0, 16.7, 0), Vector3(2.4, 0.5, 2.4), Color(0.16, 0.16, 0.20))
	var beam := OmniLight3D.new()
	beam.position = Vector3(0, 15.6, 0)
	beam.light_color = Color(1.0, 0.84, 0.55)
	beam.light_energy = 2.4
	beam.omni_range = 55.0
	t.add_child(beam)

func _build_boats() -> void:
	for i in range(4):
		var t := Node3D.new()
		t.position = Vector3(rng.randf_range(-58, -38), 0.25, rng.randf_range(-70, 30))
		t.rotation.y = rng.randf_range(0, 3.14)
		add_child(t)
		box(t, Vector3(0, 0.45, 0), Vector3(2.0, 0.9, 6.4), [Color(0.80,0.82,0.84), Color(0.20,0.42,0.60), Color(0.72,0.30,0.22)][i % 3], 0, 0.4)
		box(t, Vector3(0, 1.25, -0.6), Vector3(1.5, 1.1, 2.0), Color(0.88, 0.86, 0.82), 0, 0.45)
		box(t, Vector3(0, 1.45, 0.45), Vector3(1.2, 0.55, 0.07), Color(1.0, 0.78, 0.46), 1.6)
		box(t, Vector3(0, 2.9, 1.4), Vector3(0.09, 3.6, 0.09), Color(0.30, 0.24, 0.18))

func _build_details() -> void:
	# 护栏（海侧）+ 反光柱
	for i in range(30):
		var z := 52.0 - i * 4.2
		if abs(z - 6.0) < 11.0:
			continue
		box(self, Vector3(-4.35, 0.55, z), Vector3(0.14, 1.1, 0.14), Color(0.72, 0.74, 0.76), 0, 0.35)
		if i < 29:
			box(self, Vector3(-4.35, 0.92, z - 2.1), Vector3(0.07, 0.30, 4.2), Color(0.78, 0.80, 0.82), 0.06, 0.28)
	# 沙滩礁石 + 草丛
	for i in range(46):
		var rock := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = rng.randf_range(0.35, 1.3)
		sm.height = sm.radius * 1.5
		sm.material = mat(Color(0.30, 0.29, 0.32), 0, 0.42, 0.1)
		rock.mesh = sm
		rock.position = Vector3(rng.randf_range(-27, -11), sm.radius * 0.32, rng.randf_range(-80, 58))
		rock.scale = Vector3(1, rng.randf_range(0.45, 0.75), rng.randf_range(0.7, 1.2))
		rock.rotation.y = rng.randf_range(0, 3.14)
		add_child(rock)
	for i in range(130):
		var tuft := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.01
		cm.bottom_radius = rng.randf_range(0.22, 0.45)
		cm.height = rng.randf_range(0.4, 0.85)
		cm.material = mat(Color(0.14, 0.30, 0.18), 0, 0.7)
		tuft.mesh = cm
		var gx := rng.randf_range(5.2, 15.0) if i % 2 == 0 else rng.randf_range(-10.5, -8.6)
		tuft.position = Vector3(gx, cm.height / 2, rng.randf_range(-75, 58))
		add_child(tuft)
	# 路面井盖 + 排水沟盖
	for i in range(9):
		var mh := MeshInstance3D.new()
		var cm2 := CylinderMesh.new()
		cm2.top_radius = 0.42
		cm2.bottom_radius = 0.42
		cm2.height = 0.025
		cm2.material = mat(Color(0.22, 0.22, 0.25), 0, 0.3, 0.6)
		mh.mesh = cm2
		mh.position = Vector3(rng.randf_range(-2.4, 2.4), 0.06, 44 - i * 12.0)
		add_child(mh)
	# 邮筒（红色圆柱）+ 电话亭
	for at in [Vector3(5.6, 0, 22), Vector3(5.6, 0, -18)]:
		var post := MeshInstance3D.new()
		var cm3 := CylinderMesh.new()
		cm3.top_radius = 0.34
		cm3.bottom_radius = 0.38
		cm3.height = 1.25
		cm3.material = mat(Color(0.76, 0.16, 0.13), 0, 0.4)
		post.mesh = cm3
		post.position = at + Vector3(0, 0.63, 0)
		add_child(post)
		box(self, at + Vector3(-0.36, 1.02, 0), Vector3(0.06, 0.09, 0.42), Color(0.10, 0.09, 0.09))
	var booth := Node3D.new()
	booth.position = Vector3(5.8, 0, -2)
	add_child(booth)
	box(booth, Vector3(0, 1.25, 0), Vector3(1.05, 2.5, 1.05), Color(0.18, 0.52, 0.34), 0, 0.35)
	box(booth, Vector3(-0.54, 1.45, 0), Vector3(0.05, 1.7, 0.8), Color(0.82, 0.94, 0.90), 1.5)
	box(booth, Vector3(0, 2.62, 0), Vector3(1.2, 0.22, 1.2), Color(0.14, 0.40, 0.27))
	# 自行车（简笔：两轮 + 车架）靠在路边
	for at in [Vector3(5.3, 0, 12), Vector3(5.3, 0, -27)]:
		var bike := Node3D.new()
		bike.position = at
		bike.rotation.y = rng.randf_range(-0.2, 0.2)
		add_child(bike)
		for wz in [-0.52, 0.52]:
			var wheel := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.30
			tm.outer_radius = 0.345
			tm.material = mat(Color(0.08, 0.08, 0.10), 0, 0.5)
			wheel.mesh = tm
			wheel.position = Vector3(0, 0.35, wz)
			wheel.rotation_degrees.y = 90
			bike.add_child(wheel)
		var frame := box(bike, Vector3(0, 0.62, 0), Vector3(0.05, 0.05, 1.05), Color(0.55, 0.16, 0.14), 0, 0.35)
		frame.rotation_degrees.x = -8
		box(bike, Vector3(0, 0.92, -0.42), Vector3(0.05, 0.5, 0.05), Color(0.20, 0.20, 0.22))
		box(bike, Vector3(0, 1.16, -0.42), Vector3(0.46, 0.05, 0.05), Color(0.20, 0.20, 0.22))
		box(bike, Vector3(0, 0.98, 0.38), Vector3(0.24, 0.07, 0.34), Color(0.24, 0.16, 0.10))
	# 晾衣杆 + 衣服（房子旁）
	for at in [Vector3(9.2, 0, 20), Vector3(9.6, 0, -14)]:
		box(self, at + Vector3(0, 1.5, -1.6), Vector3(0.09, 3.0, 0.09), Color(0.55, 0.56, 0.58))
		box(self, at + Vector3(0, 1.5, 1.6), Vector3(0.09, 3.0, 0.09), Color(0.55, 0.56, 0.58))
		box(self, at + Vector3(0, 2.95, 0), Vector3(0.05, 0.05, 3.4), Color(0.70, 0.71, 0.73))
		for i in range(4):
			var cloth_c: Color = [Color(0.92,0.90,0.86), Color(0.55,0.68,0.88), Color(0.94,0.72,0.72), Color(0.70,0.84,0.70)][i]
			box(self, at + Vector3(0, 2.45, -1.25 + i * 0.82), Vector3(0.04, 0.95, 0.68), cloth_c, 0, 0.8)
	# 烟囱炊烟
	for at in [Vector3(14.5, 6.4, 15), Vector3(15.5, 5.6, -25)]:
		var p := GPUParticles3D.new()
		p.amount = 42
		p.lifetime = 6.0
		p.preprocess = 6.0
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.35, 1, 0.08)
		pm.spread = 14.0
		pm.initial_velocity_min = 0.55
		pm.initial_velocity_max = 0.95
		pm.gravity = Vector3.ZERO
		pm.scale_min = 1.6
		pm.scale_max = 3.4
		p.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.55, 0.55)
		var m := mat(Color(0.94, 0.80, 0.78, 0.16), 0.2)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.albedo_texture = soft_dot()
		q.material = m
		p.draw_pass_1 = q
		p.position = at
		add_child(p)

func _build_birds() -> void:
	# 海鸟群：V 字飞行，翅膀扇动
	for i in range(9):
		var b := Node3D.new()
		var body := box(b, Vector3.ZERO, Vector3(0.16, 0.13, 0.55), Color(0.92, 0.92, 0.94), 0.15, 0.7)
		body.rotation_degrees.x = 0
		var wl := box(b, Vector3(-0.5, 0.05, 0), Vector3(0.95, 0.035, 0.30), Color(0.88, 0.88, 0.92), 0.12, 0.7)
		var wr := box(b, Vector3(0.5, 0.05, 0), Vector3(0.95, 0.035, 0.30), Color(0.88, 0.88, 0.92), 0.12, 0.7)
		b.position = Vector3(-30 + (i % 3) * 3.2, 17 + i * 0.7, -40 + i * 4.5)
		add_child(b)
		birds.append({"node": b, "wl": wl, "wr": wr, "phase": rng.randf_range(0, 6.28), "speed": rng.randf_range(2.6, 3.6)})

func _audio_player(name: String, path: String, vol: float, loop: bool) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var stream := AudioStreamWAV.new()
	var f := FileAccess.open(path, FileAccess.READ)
	var raw := Marshalls.base64_to_raw(f.get_as_text().replace("\n", ""))
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	stream.stereo = false
	stream.data = raw.slice(44)
	if stream and loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
	p.stream = stream
	p.volume_db = vol
	add_child(p)
	audio_players[name] = p
	return p

func _music() -> void:
	var b64 := ""
	for i in range(60):
		var path := "res://assets/audio_b64/%s.%02d.txt" % [("music2" if randf() < 0.5 else "music"), i]
		if not FileAccess.file_exists(path):
			break
		b64 += FileAccess.open(path, FileAccess.READ).get_as_text()
	var raw := Marshalls.base64_to_raw(b64.replace("\n", ""))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 44100
	stream.stereo = true
	stream.data = raw.slice(44)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = int(stream.get_length() * 44100)
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = -21.0
	add_child(p)
	p.play()

func _build_audio() -> void:
	_music()
	_audio_player("ocean", "res://assets/audio_b64/ocean.txt", -13.0, true).play()
	_audio_player("wind", "res://assets/audio_b64/wind.txt", -19.0, true).play()
	_audio_player("crickets", "res://assets/audio_b64/crickets.txt", -26.0, true).play()
	_audio_player("train", "res://assets/audio_b64/train.txt", -40.0, true).play()
	_audio_player("horn", "res://assets/audio_b64/horn.txt", -9.0, false)
	_audio_player("bell", "res://assets/audio_b64/bell.txt", -16.0, false)
	_audio_player("gull1", "res://assets/audio_b64/gull1.txt", -18.0, false)
	_audio_player("gull2", "res://assets/audio_b64/gull2.txt", -20.0, false)
	_audio_player("step_road", "res://assets/audio_b64/step_road.txt", -17.0, false)
	_audio_player("step_puddle", "res://assets/audio_b64/step_puddle.txt", -13.0, false)
	_audio_player("step_sand", "res://assets/audio_b64/step_sand.txt", -19.0, false)
	_audio_player("temple", "res://assets/audio_b64/temple_bell.txt", -24.0, false)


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
	hint.text = "WASD 移动 · 鼠标转视角 · Shift 跑 · 沿着海岸走，听海、等车"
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

func _update_audio(delta: float, input_dir: Vector2, running: bool) -> void:
	if audio_players.is_empty():
		return
	var px := player.position.x
	# 海浪声随离海远近
	(audio_players.ocean as AudioStreamPlayer).volume_db = clampf(-9.0 - maxf(0.0, px + 14.0) * 0.28, -26.0, -8.0)
	# 脚步：按步频触发，踩水坑/沙滩/路面不同声
	if input_dir.length() > 0:
		step_acc += delta * (2.6 if running else 1.85)
		if step_acc >= 1.0:
			step_acc = 0.0
			var in_puddle := false
			for sp in puddle_spots:
				if Vector2(player.position.x - sp.x, player.position.z - sp.z).length() < 1.9:
					in_puddle = true
					break
			var key := "step_puddle" if in_puddle else ("step_sand" if px < -8.6 else "step_road")
			var sp2 := audio_players[key] as AudioStreamPlayer
			sp2.pitch_scale = rng.randf_range(0.92, 1.1)
			sp2.play()
	# 列车：靠近时隆隆声 + 鸣笛 + 道口铃
	var train_dist := absf(train.position.z - player.position.z)
	var tp := audio_players.train as AudioStreamPlayer
	tp.volume_db = clampf(-8.0 - train_dist * 0.45, -42.0, -7.0) if train.position.z < 300.0 else -42.0
	if train.position.z < 95.0 and train.position.z > 55.0 and not horn_done:
		horn_done = true
		(audio_players.horn as AudioStreamPlayer).play()
	if train.position.z > 300.0:
		horn_done = false
	if train.position.z < 300.0 and train_dist < 85.0:
		bell_timer -= delta
		if bell_timer <= 0.0:
			bell_timer = 0.62
			(audio_players.bell as AudioStreamPlayer).play()
	# 海鸥随机叫
	gull_timer -= delta
	if gull_timer <= 0.0:
		gull_timer = rng.randf_range(4.0, 11.0)
		(audio_players["gull1" if rng.randf() < 0.5 else "gull2"] as AudioStreamPlayer).play()
	# 远处寺钟，偶尔
	if rng.randf() < delta / 55.0:
		(audio_players.temple as AudioStreamPlayer).play()

func _physics_process(delta: float) -> void:
	day_t = fmod(day_t + delta / 480.0, 1.0)
	if sky_mat:
		sky_mat.set_shader_parameter("day_phase", day_t)
	if sun_light:
		var ang := (day_t - 0.25) * 360.0
		sun_light.rotation_degrees = Vector3(-maxf(sin(deg_to_rad(ang)), -0.12) * 62.0, 180.0 + cos(deg_to_rad(ang)) * 55.0, 0)
		var warm := clampf(1.0 - absf(day_t - 0.72) * 3.0, 0.0, 1.0)
		sun_light.light_color = Color(1.0, lerpf(0.88, 0.52, warm), lerpf(0.80, 0.30, warm))
		sun_light.light_energy = lerpf(0.25, 2.1, clampf(sin(deg_to_rad(ang)) * 1.6 + 0.35, 0.0, 1.0))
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
	_update_audio(delta, input_dir, running)
	for bd in birds:
		var bn: Node3D = bd.node
		bn.position.z += delta * bd.speed
		bn.position.x += sin(tt * 0.4 + bd.phase) * delta * 1.2
		bn.position.y += sin(tt * 1.3 + bd.phase) * delta * 0.55
		if bn.position.z > 85.0:
			bn.position.z = -95.0
		var flap := sin(tt * 7.0 + bd.phase) * 0.65
		(bd.wl as MeshInstance3D).rotation.z = flap
		(bd.wr as MeshInstance3D).rotation.z = -flap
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
