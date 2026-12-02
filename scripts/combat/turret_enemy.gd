extends "res://scripts/combat/enemy_base.gd"
## 포탑형 적 (GDD 6.2): 제자리에서 구역을 막는다. 가슴 높이로 가로 레이저를 휘둘러 쓸고 지나간다.
## 대응: 슬라이드로 자세를 낮춰 레이저 밑을 통과하거나, 점프로 넘거나, 대시 무적으로 뚫는다.
##       레이저는 패링할 수 없다 → 늘 붉은색 (GDD 3.1: 붉은색 = 패링 불가)
##
## 상태: 대기(머리가 천천히 플레이어를 따라 돈다) → 모으기(바닥에 붉은 예고선, 머리가 붉게 달아오름)
##       → 쓸기(레이저가 부채꼴로 휘둘러진다) → 대기
##   - 쓸기는 플레이어 쪽을 가운데 두고 sweep_arc_deg만큼 돈다. 예고선이 레이저가 시작하는 방향을 보여 준다
##   - 레이저는 벽·기둥에 막힌다 (엄폐물 뒤는 안전)
##   - 높이: 포탑 바닥 + BEAM_HEIGHT. 서 있으면 맞고, 슬라이드(낮은 자세)·공중(발이 레이저 위)이면 안 맞는다
## 등급:
##   - 하급: 한 번 쓸고 쉰다
##   - 중급: 더 크고 단단하며, 왕복으로 두 번 쓴다
## 움직이지 않는다: 먹 끌어당김에도 끌려오지 않고 번쩍이기만 한다.

enum State { IDLE, CHARGE, SWEEP }

const TINT := Color(0.12, 0.22, 0.26)    ## 청록 먹빛 (다른 적·벽과 겹치지 않게)
const BEAM_HEIGHT := 1.1                 ## 바닥에서 레이저까지 (서 있는 플레이어의 가슴)
const BEAM_HALF_THICK := 0.18
const PLAYER_RADIUS := 0.4
const PLAYER_HEIGHT := 1.8

@export var attack_range := 30.0         # 레이저 길이 (벽에 막히면 거기까지)
@export var cooldown := 2.2
@export var charge_time := 0.8           # GDD 6.1: 예고 0.3초 이상
@export var sweep_time := 1.0
@export var sweep_arc_deg := 110.0
@export var laser_damage := 22.0
@export var idle_turn_deg := 45.0        # 대기 중 머리가 플레이어를 따라 도는 속도

var state: State = State.IDLE
var _state_time := 0.0
var _cd := 1.5
var _sweeps_left := 0
var _from_angle := 0.0                   # 쓸기 시작 각도 (월드 Y 회전, rotation.y와 같은 규칙)
var _to_angle := 0.0
var _beam_angle := 0.0
var _hit_this_sweep := false
var _head: Node3D
var _emitter_mat: StandardMaterial3D
var _beam: MeshInstance3D
var _beam_mat: StandardMaterial3D
var _warn: MeshInstance3D
var _warn_mat: StandardMaterial3D


func _configure() -> void:
	_tint = TINT
	if is_elite():
		_size = Vector3(1.9, 1.9, 1.9)
		max_health = 9.0
	else:
		_size = Vector3(1.6, 1.6, 1.6)
		max_health = 6.0


func pull_to(_to: Vector3, _duration := 0.3) -> void:
	_flash = 0.1  # 바닥에 박혀 있다


func aim_point() -> Vector3:
	return global_position + Vector3.UP * (_size.y * 0.7)


func _build_visuals() -> void:
	# 받침: 넓고 낮은 상자 / 머리: 위에서 도는 작은 상자 + 앞으로 튀어나온 발광구
	_body_mesh = _box(Vector3(_size.x, _size.y * 0.6, _size.z), Vector3(0, _size.y * 0.3, 0), _tint)
	_head = Node3D.new()
	_head.position.y = _size.y * 0.6
	_visual.add_child(_head)
	_box(Vector3(_size.x * 0.7, _size.y * 0.4, _size.z * 0.7), Vector3(0, _size.y * 0.2, 0), _tint.darkened(0.3), _head)
	var emitter := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.16
	cm.bottom_radius = 0.24
	cm.height = 0.5
	emitter.mesh = cm
	emitter.rotation_degrees.x = -90.0
	emitter.position = Vector3(0, BEAM_HEIGHT - _size.y * 0.6, -_size.z * 0.35 - 0.25)
	_emitter_mat = glow_material(Color(0.5, 0.5, 0.5), 0.3)
	emitter.material_override = _emitter_mat
	_head.add_child(emitter)

	# 레이저: 머리 앞에서 뻗는 붉은 막대 (길이는 매 프레임 벽까지로 맞춘다)
	_beam = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(BEAM_HALF_THICK * 2.0, BEAM_HALF_THICK * 2.0, 1.0)
	_beam.mesh = bm
	_beam_mat = glow_material(WARN_RED, 9.0)
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.top_level = true
	_beam.visible = false
	add_child(_beam)

	# 예고선: 쓸기가 시작될 방향으로 바닥에 깔린 가는 붉은 띠
	_warn = MeshInstance3D.new()
	var wm := BoxMesh.new()
	wm.size = Vector3(0.12, 0.02, 1.0)
	_warn.mesh = wm
	_warn_mat = glow_material(WARN_RED, 2.0)
	_warn_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_warn.material_override = _warn_mat
	_warn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_warn.top_level = true
	_warn.visible = false
	add_child(_warn)


func _physics_tick(delta: float) -> void:
	_state_time += delta
	var to := _flat_to_target()
	match state:
		State.IDLE:
			if to.length() > 0.1:
				_turn_head(atan2(-to.x, -to.z), idle_turn_deg, delta)
			_cd -= delta
			if _cd <= 0.0 and target and to.length() <= attack_range and _sees_target():
				_begin_charge(to)
		State.CHARGE:
			var t := clampf(_state_time / charge_time, 0.0, 1.0)
			set_glow(_emitter_mat, WARN_RED, lerpf(0.5, 8.0, t))
			_turn_head(_from_angle, 360.0, delta)
			_place_beam(_warn, _from_angle, 0.03, t)
			_warn_mat.albedo_color.a = 0.35 + 0.65 * absf(sin(_state_time * 18.0))
			if _state_time >= charge_time:
				_begin_sweep()
		State.SWEEP:
			var t := clampf(_state_time / sweep_time, 0.0, 1.0)
			var eased := t * t * (3.0 - 2.0 * t)
			_beam_angle = lerp_angle(_from_angle, _to_angle, eased)
			_head.rotation.y = _beam_angle - rotation.y
			var length := _place_beam(_beam, _beam_angle, BEAM_HEIGHT, 1.0)
			_check_beam_hit(length)
			if _state_time >= sweep_time:
				_sweeps_left -= 1
				if _sweeps_left > 0:
					# 중급: 같은 부채꼴을 거꾸로 한 번 더
					var a := _from_angle
					_from_angle = _to_angle
					_to_angle = a
					_hit_this_sweep = false
					_state_time = 0.0
					_sfx("laser", 0.0, 1.1)
				else:
					_end_attack()


func _begin_charge(to: Vector3) -> void:
	var center := atan2(-to.x, -to.z)
	var side := 1.0 if randf() < 0.5 else -1.0
	var half := deg_to_rad(sweep_arc_deg) * 0.5
	_from_angle = center - half * side
	_to_angle = center + half * side
	state = State.CHARGE
	_state_time = 0.0
	_warn.visible = true
	_sfx("laser_charge")
	_sfx("telegraph_red", 0.0, 0.7)


func _begin_sweep() -> void:
	state = State.SWEEP
	_state_time = 0.0
	_warn.visible = false
	_beam.visible = true
	_hit_this_sweep = false
	_sweeps_left = 2 if is_elite() else 1
	set_glow(_emitter_mat, WARN_RED, 10.0)
	_sfx("laser")


func _end_attack() -> void:
	state = State.IDLE
	_state_time = 0.0
	_beam.visible = false
	_cd = cooldown * randf_range(0.85, 1.15)
	set_glow(_emitter_mat, Color(0.5, 0.5, 0.5), 0.3)


func _turn_head(world_angle: float, deg_per_sec: float, delta: float) -> void:
	var cur := _head.rotation.y + rotation.y
	_head.rotation.y = rotate_toward(cur, world_angle, deg_to_rad(deg_per_sec) * delta) - rotation.y


## 레이저(또는 예고선)를 world_angle 방향, 바닥 + height 높이에 벽까지 늘여 놓는다. 그 길이를 돌려준다
func _place_beam(m: MeshInstance3D, world_angle: float, height: float, reveal: float) -> float:
	var dir := Vector3(-sin(world_angle), 0.0, -cos(world_angle))
	var from := global_position + Vector3.UP * height + dir * (_size.x * 0.45)
	var length := attack_range
	var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * (0.3 if height < 0.5 else 0.0), from + dir * attack_range)
	var ex: Array[RID] = [get_rid()]
	if target is CollisionObject3D:
		ex.append((target as CollisionObject3D).get_rid())
	for e in get_tree().get_nodes_in_group("enemy"):
		ex.append((e as CollisionObject3D).get_rid())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		length = maxf(Vector2(from.x, from.z).distance_to(Vector2(hit["position"].x, hit["position"].z)), 0.5)
	var shown := maxf(length * reveal, 0.3)
	m.global_transform = Transform3D(Basis(Vector3.UP, world_angle) * Basis.from_scale(Vector3(1, 1, shown)),
		from + dir * shown * 0.5)
	return length


## 레이저가 플레이어를 지나가는가: 수평으로 선분 가까이 + 높이가 몸에 걸리고 + 낮은 자세가 아니면
func _check_beam_hit(length: float) -> void:
	if _hit_this_sweep or target == null:
		return
	var dir := Vector3(-sin(_beam_angle), 0.0, -cos(_beam_angle))
	var from := global_position + dir * (_size.x * 0.45)
	var p := target.global_position
	var a := Vector2(from.x, from.z)
	var b := a + Vector2(dir.x, dir.z) * length
	var pp := Vector2(p.x, p.z)
	if pp.distance_to(Geometry2D.get_closest_point_to_segment(pp, a, b)) > PLAYER_RADIUS + BEAM_HALF_THICK + 0.1:
		return
	var beam_y := global_position.y + BEAM_HEIGHT
	var feet := p.y
	if beam_y < feet + 0.15 or beam_y > feet + PLAYER_HEIGHT:
		return  # 발이 레이저 위(점프)거나 다른 층
	if target.has_method("state_name") and String(target.call("state_name")) == "슬라이드":
		return  # 낮은 자세로 밑을 통과한다
	if target.has_method("is_invulnerable") and bool(target.call("is_invulnerable")):
		return  # 대시 무적
	_hit_this_sweep = true
	target.call("take_damage", laser_damage)


func _sees_target() -> bool:
	var from := global_position + Vector3.UP * BEAM_HEIGHT
	var to := target.global_position + Vector3.UP * 1.0
	if absf(to.y - from.y) > 2.0:
		return false  # 다른 층의 플레이어는 쏘지 않는다
	return _can_see(from, to)


func _die() -> void:
	_beam.visible = false
	_warn.visible = false
	super._die()


func _on_respawn() -> void:
	state = State.IDLE
	_cd = cooldown
	_beam.visible = false
	_warn.visible = false
	set_glow(_emitter_mat, Color(0.5, 0.5, 0.5), 0.3)
