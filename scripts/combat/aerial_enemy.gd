extends "res://scripts/combat/enemy_base.gd"
## 공중형 적 (GDD 6.2): 바닥에서 hover_height m 위에 떠서 고지대를 차지하고, 예고 뒤 플레이어에게 내리꽂힌다.
## 대응: 떠 있을 때는 바닥에서 근접이 닿지 않는다 → 점프·벽 점프로 올라가 베거나 검기·반사탄으로 맞힌다.
##       내리찍기는 예고 원을 보고 빠져나가거나(슬라이드·대시), 내려오는 순간 패링해 바닥에 떨군다.
##       찍고 나면 잠깐 바닥에 내려앉아 무방비 → 반격 기회.
##
## 상태: 떠다니기 → 예고(살짝 솟구치며 배의 눈이 밝아지고, 바닥에 떨어질 자리 원) → 내리찍기 → 착지 충격파
##       → 내려앉음(무방비) → 떠오르기 → 떠다니기
##   - 예고 색: 흰색 = 패링 가능, 붉은색 = 패링 불가 (GDD 3.1)
##   - 떨어질 자리는 플레이어의 이동을 예측해 고른다(GDD 6.1). 예고 70% 시점에 고정된다
##   - 패링하면 바닥으로 튕겨 떨어지며 경직 (받는 대미지 1.5배)
##   - 바닥에 그림자 원: 탑뷰에서 높이와 위치를 읽게 한다 (GDD 3.3)
## 등급:
##   - 하급: 패링 가능한 내리찍기만
##   - 중급: 더 크고 빠르며, 2번째 내리찍기마다 붉은 패링 불가

enum State { HOVER, WINDUP, DIVE, GROUNDED, RISE, STAGGER }

const TINT := Color(0.28, 0.3, 0.06)     ## 올리브 먹빛

@export var hover_height := 5.0          # 바닥에서 몸 아래까지
@export var move_speed := 6.0
@export var keep_min := 8.0
@export var keep_max := 14.0
@export var attack_range := 18.0         # 이 수평 거리 안에서 내리찍기를 노린다
@export var telegraph_time := 0.7
@export var dive_speed := 30.0
@export var slam_radius := 3.2
@export var slam_damage := 25.0
@export var grounded_time := 1.1         # 찍은 뒤 무방비
@export var stagger_time := 1.6
@export var rise_time := 0.8
@export var unparryable_every := 2       # 중급만
@export var lead_accuracy := 0.6

var state: State = State.HOVER
var _state_time := 0.0
var _cd := 2.0
var _dive_count := 0
var _unparryable := false
var _dive_target := Vector3.ZERO
var _circle_sign := 1.0
var _ground_y := 0.0
var _bob := 0.0
var _eye_mat: StandardMaterial3D
var _wing_l: Node3D
var _wing_r: Node3D
var _marker: Node3D               ## 떨어질 자리: 테두리 고리 + 옅은 채움
var _marker_mat: StandardMaterial3D
var _marker_fill_mat: StandardMaterial3D
var _shadow: MeshInstance3D
var _wave: MeshInstance3D
var _wave_mat: StandardMaterial3D


func _configure() -> void:
	_tint = TINT
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	if is_elite():
		_size = Vector3(1.8, 0.8, 1.5)
		max_health = 6.0
		move_speed = 7.5
		dive_speed = 36.0
		lead_accuracy = 1.0
	else:
		_size = Vector3(1.4, 0.65, 1.2)
		max_health = 4.0
		unparryable_every = 0
	_circle_sign = 1.0 if randf() < 0.5 else -1.0
	_cd = randf_range(1.5, 3.0)


func is_staggered() -> bool:
	return state == State.STAGGER


## 내려오는 중에는 근접 패링으로 받아칠 수 있다 (붉은 내리찍기는 안 된다)
func is_parryable_attack() -> bool:
	return not _dead and state == State.DIVE and not _unparryable


func on_parried(from: Vector3) -> void:
	if _dead:
		return
	var away := global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else -_forward()
	velocity = away * 6.0
	_flash = 0.15
	_punch = 1.5
	_marker.visible = false
	_set_state(State.STAGGER)


## 끌려가면 바닥으로 끌어내려진다 → 잠깐 내려앉은 채 무방비
func pull_to(to: Vector3, duration := 0.3) -> void:
	if _dead:
		return
	super.pull_to(to, duration)
	_marker.visible = false
	_set_state(State.GROUNDED)


func _build_visuals() -> void:
	# 몸통: 납작한 연 모양. 양 날개 + 앞으로 뾰족한 부리 + 배 아래 눈(예고)
	_body_mesh = _box(_size, Vector3(0, _size.y * 0.5, 0), _tint)
	_wing_l = Node3D.new()
	_wing_l.position = Vector3(-_size.x * 0.5, _size.y * 0.6, 0)
	_visual.add_child(_wing_l)
	_box(Vector3(_size.x * 0.9, 0.12, _size.z * 0.8), Vector3(-_size.x * 0.45, 0, 0.1), _tint.lightened(0.15), _wing_l)
	_wing_r = Node3D.new()
	_wing_r.position = Vector3(_size.x * 0.5, _size.y * 0.6, 0)
	_visual.add_child(_wing_r)
	_box(Vector3(_size.x * 0.9, 0.12, _size.z * 0.8), Vector3(_size.x * 0.45, 0, 0.1), _tint.lightened(0.15), _wing_r)
	var beak := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(_size.x * 0.5, 0.7, 0.3)
	beak.mesh = pm
	beak.rotation_degrees = Vector3(-90, 0, 0)
	beak.position = Vector3(0, _size.y * 0.5, -_size.z * 0.5 - 0.3)
	beak.material_override = InkWash.body_material(pm.size, _tint.darkened(0.3), randf() * 100.0)
	_visual.add_child(beak)
	var eye := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.24
	sm.height = 0.48
	eye.mesh = sm
	eye.position = Vector3(0, 0.0, 0)
	_eye_mat = glow_material(Color(0.5, 0.5, 0.5), 0.3)
	eye.material_override = _eye_mat
	_visual.add_child(eye)

	# 떨어질 자리 원 (바닥) / 그림자 원 / 착지 충격파 고리: 모두 월드에 놓는다
	_marker = Node3D.new()
	_marker.top_level = true
	add_child(_marker)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = slam_radius - 0.22
	tm.outer_radius = slam_radius
	tm.rings = 48
	ring.mesh = tm
	ring.scale = Vector3(1, 0.15, 1)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker_mat = glow_material(WHITE, 2.5)
	_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = _marker_mat
	_marker.add_child(ring)
	var fill := _disc(slam_radius - 0.2, 0.02)
	fill.top_level = false
	remove_child(fill)
	_marker.add_child(fill)
	_marker_fill_mat = glow_material(WHITE, 0.6)
	_marker_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill.material_override = _marker_fill_mat
	_marker.visible = false
	_shadow = _disc(_size.x * 0.7, 0.02)
	var sh := StandardMaterial3D.new()
	sh.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sh.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sh.albedo_color = Color(0, 0, 0, 0.45)
	_shadow.material_override = sh
	_wave = _disc(1.0, 0.06)
	_wave_mat = glow_material(WHITE, 3.0)
	_wave_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_wave.material_override = _wave_mat
	_wave.visible = false


func _disc(radius: float, height: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 32
	cm.rings = 1
	m.mesh = cm
	m.top_level = true
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m


func _set_state(s: State) -> void:
	state = s
	_state_time = 0.0
	if s != State.WINDUP:
		set_glow(_eye_mat, Color(0.5, 0.5, 0.5), 0.3)


func _physics_tick(delta: float) -> void:
	_state_time += delta
	_ground_y = _ground_below(global_position + Vector3.UP * 0.3, _ground_y)
	var to := _flat_to_target()
	match state:
		State.HOVER:
			_hover_move(delta, to)
			_cd -= delta
			if _cd <= 0.0 and target and to.length() <= attack_range and _can_see(aim_point(), target.global_position + Vector3.UP):
				_begin_windup()
		State.WINDUP:
			velocity = velocity.move_toward(Vector3(0, 2.0, 0), 30.0 * delta)
			_face(to, 360.0, delta)
			if _state_time < telegraph_time * 0.7:
				_dive_target = _predict_landing()
			var t := clampf(_state_time / telegraph_time, 0.0, 1.0)
			set_glow(_eye_mat, WARN_RED if _unparryable else WHITE, lerpf(0.5, 8.0, t))
			_marker.global_position = _dive_target + Vector3.UP * 0.05
			_marker_mat.albedo_color.a = 0.4 + 0.4 * t + 0.2 * absf(sin(_state_time * 16.0))
			_marker_fill_mat.albedo_color.a = 0.06 + 0.12 * t
			move_and_slide()
			if _state_time >= telegraph_time:
				_set_state(State.DIVE)
				set_glow(_eye_mat, WARN_RED if _unparryable else WHITE, 8.0)
				_sfx("dive")
		State.DIVE:
			var aim := _dive_target - global_position
			velocity = aim.normalized() * dive_speed if aim.length() > 0.01 else Vector3.ZERO
			_face(Vector3(aim.x, 0, aim.z), 720.0, delta)
			move_and_slide()
			var near_player := target != null and global_position.distance_to(target.global_position + Vector3.UP * 0.8) < 1.4
			if aim.length() < 0.8 or global_position.y <= _ground_y + 0.15 or get_slide_collision_count() > 0 or near_player or _state_time > 1.5:
				_slam()
		State.GROUNDED, State.STAGGER:
			velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
			velocity.y = (_ground_y - global_position.y) * 12.0   # 바닥에 붙어 있는다
			move_and_slide()
			var wait := stagger_time if state == State.STAGGER else grounded_time
			if _state_time >= wait:
				_set_state(State.RISE)
		State.RISE:
			var want := _ground_y + hover_height
			velocity = Vector3(0, (want - global_position.y) / maxf(rise_time - _state_time, 0.15), 0)
			_face(to, 240.0, delta)
			move_and_slide()
			if _state_time >= rise_time:
				_set_state(State.HOVER)
				_cd = randf_range(2.2, 3.4)


## 떠다니기: 거리를 유지하며 옆으로 돌고, 바닥 + hover_height 높이를 지킨다. 벽에 막히면 위로 넘는다
func _hover_move(delta: float, to: Vector3) -> void:
	var desired := Vector3.ZERO
	if to.length() > 0.1:
		var dir := to.normalized()
		var side := dir.cross(Vector3.UP) * _circle_sign
		if to.length() > keep_max:
			desired = dir + side * 0.3
		elif to.length() < keep_min:
			desired = -dir + side * 0.5
		else:
			desired = side
		_face(to, 240.0, delta)
	# 다른 적과 떨어지기
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == self:
			continue
		var away: Vector3 = global_position - (e as Node3D).global_position
		away.y = 0.0
		var d := away.length()
		if d > 0.01 and d < 4.0:
			desired += away / d * (4.0 - d) * 0.5
	var hv := desired.normalized() * move_speed if desired.length() > 0.01 else Vector3.ZERO
	var want_y := _ground_y + hover_height
	var vy := clampf((want_y - global_position.y) * 3.0, -6.0, 6.0)
	if is_on_wall():
		vy = 8.0
		_circle_sign = -_circle_sign if randf() < 0.02 else _circle_sign
	velocity = Vector3(move_toward(velocity.x, hv.x, 20.0 * delta), vy, move_toward(velocity.z, hv.z, 20.0 * delta))
	move_and_slide()


func _begin_windup() -> void:
	_dive_count += 1
	_unparryable = unparryable_every > 0 and _dive_count % unparryable_every == 0
	_set_state(State.WINDUP)
	_dive_target = _predict_landing()
	_marker.visible = true
	var c := WARN_RED if _unparryable else WHITE
	_marker_mat.albedo_color = Color(c, 0.4)
	_marker_mat.emission = c
	_marker_fill_mat.albedo_color = Color(c, 0.06)
	_marker_fill_mat.emission = c
	_sfx("telegraph_red" if _unparryable else "telegraph", 0.0, 0.9)


## 떨어질 자리: 내리꽂혀 닿을 때쯤 플레이어가 있을 바닥
func _predict_landing() -> Vector3:
	if target == null:
		return Vector3(global_position.x, _ground_y, global_position.z)
	var v: Vector3 = target.get("velocity") if "velocity" in target else Vector3.ZERO
	v.y = 0.0
	var now := target.global_position
	var left := maxf(telegraph_time - _state_time, 0.0)
	var t := left + global_position.distance_to(now) / dive_speed
	var p := now + v * t * lead_accuracy
	p.y = _ground_below(p + Vector3.UP * 2.0, now.y, 30.0)
	return p


func _slam() -> void:
	_marker.visible = false
	velocity = Vector3.ZERO
	global_position.y = maxf(global_position.y, _ground_y)
	_sfx("slam")
	get_tree().call_group("combat_events", "on_enemy_slam", global_position, slam_radius)
	_show_wave()
	_set_state(State.GROUNDED)
	if target == null:
		return
	var to := target.global_position - global_position
	if Vector3(to.x, 0, to.z).length() > slam_radius + 0.4 or absf(to.y) > 1.4:
		return
	# 같은 프레임 처리 순서와 무관하게, 열려 있는 패링 판정이 먼저 이긴다
	if not _unparryable and target.has_method("try_parry_melee"):
		state = State.DIVE  # 패링 판정은 '내려오는 중'에만 받는다
		var parried := bool(target.call("try_parry_melee", self))
		if parried:
			return
		_set_state(State.GROUNDED)
	if target.has_method("is_invulnerable") and bool(target.call("is_invulnerable")):
		return
	target.call("take_damage", slam_damage)
	# 충격파에 밀려난다
	var push := Vector3(to.x, 0, to.z)
	push = push.normalized() if push.length() > 0.1 else -_forward()
	target.set("velocity", push * 10.0 + Vector3.UP * 6.0)


func _show_wave() -> void:
	_wave.visible = true
	_wave.global_position = Vector3(global_position.x, _ground_y + 0.06, global_position.z)
	_wave.scale = Vector3(0.3, 1, 0.3)
	_wave_mat.albedo_color = Color(WARN_RED, 0.9) if _unparryable else Color(1, 1, 1, 0.9)
	var tw := _wave.create_tween()
	tw.set_parallel(true)
	tw.tween_property(_wave, "scale", Vector3(slam_radius, 1, slam_radius), 0.25).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(_wave_mat, "albedo_color:a", 0.0, 0.35)
	tw.chain().tween_callback(func(): _wave.visible = false)


func _process(delta: float) -> void:
	super._process(delta)
	if _dead:
		return
	# 날갯짓: 떠 있을 때 천천히, 예고 때 크게 젖힌다, 내려앉으면 접는다
	_bob += delta
	var flap := 0.0
	match state:
		State.HOVER, State.RISE:
			flap = sin(_bob * 6.0) * 0.35
			_visual.position.y = sin(_bob * 2.2) * 0.15
		State.WINDUP:
			flap = lerpf(0.0, 0.9, clampf(_state_time / telegraph_time, 0.0, 1.0))
			_visual.position.y = 0.0
		State.DIVE:
			flap = -0.6
		_:
			flap = -0.2
			_visual.position.y = 0.0
	_wing_l.rotation.z = flap
	_wing_r.rotation.z = -flap
	_visual.rotation.x = -0.5 if state == State.DIVE else 0.0
	# 그림자: 바로 아래 바닥에. 높을수록 작고 옅다
	var h := maxf(global_position.y - _ground_y, 0.0)
	_shadow.global_position = Vector3(global_position.x, _ground_y + 0.03, global_position.z)
	var s := clampf(1.2 - h * 0.08, 0.5, 1.2)
	_shadow.scale = Vector3(s, 1, s)


func _die() -> void:
	_marker.visible = false
	_shadow.visible = false
	_wave.visible = false
	super._die()


func _on_respawn() -> void:
	_shadow.visible = true
	global_position.y = _spawn.y
	_set_state(State.HOVER)
	_cd = 2.0
