extends "res://scripts/combat/enemy_base.gd"
## 방패형 적 (GDD 6.2): 큰 방패로 정면을 막으며 다가와, 가까워지면 방패로 밀친다.
## 대응: 정면 공격(근접·검기·반사탄)은 방패에 막힌다 → 슬라이드·대시로 옆·뒤로 돌아 들어가 벤다.
##       방패는 몸보다 느리게 돈다(turn_speed_deg) → 빠르게 돌면 등이 열린다.
##       밀치기를 패링하면 방패가 젖혀지며 경직 → 그동안은 정면도 막지 못하고 1.5배로 맞는다.
##       먹 기술(먹 도형·차지 획 긋기)은 방패와 상관없이 먹으로 꿰뚫는다.
##
## 상태: 추격(방패를 플레이어 쪽으로) → 예고(방패를 당겨 웅크림, 방패 테두리가 밝아짐) → 밀치기(짧게 돌진)
##       → 후딜레이 → 추격. 패링당하면 경직.
##   - 예고 색: 흰색 = 패링 가능, 붉은색 = 패링 불가 (GDD 3.1)
## 등급:
##   - 하급: 패링 가능한 밀치기만
##   - 중급: 더 크고 단단하며, 2번째 밀치기마다 붉은 패링 불가

enum State { CHASE, WINDUP, BASH, RECOVER, STAGGER }

const TINT := Color(0.16, 0.1, 0.3)       ## 쪽빛 보라
const GUARD_HALF_ANGLE := 65.0            ## 방패가 막는 정면 부채꼴의 반각 (도)

@export var chase_speed := 6.5            # 돌격형(9)보다 느리다
@export var turn_speed_deg := 140.0       # 몸·방패가 도는 속도: 빠르게 돌면 등이 열린다
@export var bash_trigger_range := 3.4
@export var telegraph_time := 0.5
@export var bash_speed := 16.0
@export var bash_distance := 4.5
@export var bash_damage := 20.0
@export var bash_knockback := 14.0
@export var recover_time := 0.6
@export var stagger_time := 1.6
@export var unparryable_every := 2        # 중급만
@export var gravity := 24.0

var state: State = State.CHASE
var _state_time := 0.0
var _cd := 1.0
var _bash_count := 0
var _unparryable := false
var _bash_left := 0.0
var _bash_dir := Vector3.FORWARD
var _hit_done := false
var _agent: NavigationAgent3D
var _repath := 0.0
var _safe_vel := Vector3.ZERO
var _shield: Node3D
var _rim_mat: StandardMaterial3D


func _configure() -> void:
	_tint = TINT
	if is_elite():
		_size = Vector3(1.7, 2.3, 1.4)
		max_health = 9.0
		chase_speed = 7.5
		turn_speed_deg = 170.0
	else:
		_size = Vector3(1.4, 2.0, 1.2)
		max_health = 6.0
		unparryable_every = 0
	floor_snap_length = 0.3
	_cd = randf_range(0.6, 1.4)
	_agent = NavigationAgent3D.new()
	_agent.path_desired_distance = 1.0
	_agent.target_desired_distance = 1.5
	_agent.path_max_distance = 3.0
	_agent.avoidance_enabled = true
	_agent.radius = maxf(_size.x, _size.z) * 0.6
	_agent.neighbor_distance = 6.0
	_agent.time_horizon_agents = 0.8
	_agent.velocity_computed.connect(func(v: Vector3): _safe_vel = v)
	add_child(_agent)


func is_staggered() -> bool:
	return state == State.STAGGER


## from(공격이 날아온 곳)이 방패 정면 부채꼴 안이면 막는다. 경직 중에는 방패가 젖혀져 막지 못한다
func blocks_hit(from: Vector3) -> bool:
	if _dead or state == State.STAGGER:
		return false
	var to := from - global_position
	to.y = 0.0
	if to.length() < 0.05:
		return false
	return rad_to_deg(_forward().angle_to(to.normalized())) <= GUARD_HALF_ANGLE


## 방패로 막았을 때 (아레나가 소리·불꽃을 낸다): 방패가 움찔
func on_blocked() -> void:
	_punch = 0.6
	if _shield:
		_shield.position.z = -_size.z * 0.5 - 0.1


func is_parryable_attack() -> bool:
	return not _dead and state == State.BASH and not _unparryable and not _hit_done


func on_parried(from: Vector3) -> void:
	if _dead:
		return
	var away := global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else -_bash_dir
	velocity = away * 6.0 + Vector3.UP * 3.0
	_hit_done = true
	_flash = 0.15
	_punch = 1.5
	_set_state(State.STAGGER)


func _build_visuals() -> void:
	_body_mesh = _box(_size, Vector3(0, _size.y * 0.5, 0), _tint)
	# 방패: 몸 앞의 크고 납작한 판 (화선지빛) + 붓 테두리. 테두리가 예고 색으로 빛난다
	_shield = Node3D.new()
	_shield.position = Vector3(0, _size.y * 0.5, -_size.z * 0.5 - 0.3)
	_visual.add_child(_shield)
	var face := Vector3(_size.x * 1.35, _size.y * 0.95, 0.22)
	_box(face, Vector3.ZERO, Color(0.55, 0.52, 0.46), _shield)
	var rim := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(face.x + 0.14, face.y + 0.14, 0.1)
	rim.mesh = rm
	rim.position.z = 0.1
	_rim_mat = glow_material(Color(0.5, 0.5, 0.5), 0.3)
	rim.material_override = _rim_mat
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shield.add_child(rim)


func _set_state(s: State) -> void:
	state = s
	_state_time = 0.0
	if s != State.WINDUP and s != State.BASH:
		set_glow(_rim_mat, Color(0.5, 0.5, 0.5), 0.3)


func _physics_tick(delta: float) -> void:
	_state_time += delta
	var vy := velocity.y
	var hvel := Vector3(velocity.x, 0.0, velocity.z)
	var to := _flat_to_target()
	match state:
		State.CHASE:
			_cd -= delta
			var move_dir := to.normalized() if to.length() > 0.1 else Vector3.ZERO
			if to.length() > 4.0:
				_repath -= delta
				if _repath <= 0.0:
					_repath = 0.25
					_agent.target_position = target.global_position
				if not _agent.is_navigation_finished():
					var step := _agent.get_next_path_position() - global_position
					step.y = 0.0
					if step.length() > 0.05:
						move_dir = step.normalized()
			_agent.max_speed = chase_speed
			_agent.velocity = move_dir * chase_speed
			var steer := Vector3(_safe_vel.x, 0.0, _safe_vel.z)
			if steer.length() < 0.1:
				steer = move_dir * chase_speed
			# 방패는 늘 플레이어 쪽으로 (몸이 가는 방향이 아니라). 느리게 돈다
			_face(to, turn_speed_deg, delta)
			hvel = hvel.move_toward(steer if to.length() > 1.6 else Vector3.ZERO, 30.0 * delta)
			var facing_ok := to.length() > 0.1 and rad_to_deg(_forward().angle_to(to.normalized())) < 30.0
			if _cd <= 0.0 and to.length() <= bash_trigger_range and facing_ok and absf(target.global_position.y - global_position.y) < 1.5:
				_begin_windup(to)
		State.WINDUP:
			hvel = hvel.move_toward(Vector3.ZERO, 50.0 * delta)
			var t := clampf(_state_time / telegraph_time, 0.0, 1.0)
			set_glow(_rim_mat, WARN_RED if _unparryable else WHITE, lerpf(0.5, 7.0, t))
			_shield.position.z = -_size.z * 0.5 - 0.3 + 0.35 * t   # 방패를 당겨 웅크린다
			if _state_time < telegraph_time * 0.6 and to.length() > 0.1:
				_bash_dir = to.normalized()
				_face(_bash_dir, 360.0, delta)
			if _state_time >= telegraph_time:
				_bash_left = bash_distance
				_hit_done = false
				_set_state(State.BASH)
				_shield.position.z = -_size.z * 0.5 - 0.6
				_sfx("shield_bash")
		State.BASH:
			hvel = _bash_dir * bash_speed
			_bash_left -= bash_speed * delta
			_check_bash_hit()
			if _bash_left <= 0.0 or (is_on_wall() and _state_time > 0.05):
				_end_bash()
		State.RECOVER:
			hvel = hvel.move_toward(Vector3.ZERO, 40.0 * delta)
			_shield.position.z = move_toward(_shield.position.z, -_size.z * 0.5 - 0.3, 2.0 * delta)
			if _state_time >= recover_time:
				_set_state(State.CHASE)
		State.STAGGER:
			hvel = hvel.move_toward(Vector3.ZERO, 12.0 * delta)
			if _state_time >= stagger_time:
				_set_state(State.CHASE)
				_cd = randf_range(0.8, 1.4)
	vy = 0.0 if is_on_floor() and vy < 0.0 else vy - gravity * delta
	velocity = Vector3(hvel.x, vy, hvel.z)
	move_and_slide()


func _begin_windup(to: Vector3) -> void:
	_bash_count += 1
	_unparryable = unparryable_every > 0 and _bash_count % unparryable_every == 0
	_bash_dir = to.normalized()
	_set_state(State.WINDUP)
	_sfx("telegraph_red" if _unparryable else "telegraph", 0.0, 0.75)


func _end_bash() -> void:
	_set_state(State.RECOVER)
	_cd = randf_range(1.2, 2.0)


func _check_bash_hit() -> void:
	if _hit_done or target == null:
		return
	var to := target.global_position - global_position
	if absf(to.y) > 1.6 or Vector3(to.x, 0.0, to.z).length() > 1.3 + _size.x * 0.5:
		return
	if not _unparryable and target.has_method("try_parry_melee") and bool(target.call("try_parry_melee", self)):
		return
	if target.has_method("is_invulnerable") and bool(target.call("is_invulnerable")):
		return
	_hit_done = true
	target.call("take_damage", bash_damage)
	target.set("velocity", _bash_dir * bash_knockback + Vector3.UP * 5.0)  # 방패에 밀려 튕겨 난다
	_end_bash()


func _process(delta: float) -> void:
	super._process(delta)
	if _dead or _shield == null:
		return
	# 경직: 방패가 옆으로 젖혀진다 → 정면이 열렸다는 표시
	var tilt := deg_to_rad(-70.0) if state == State.STAGGER else 0.0
	_shield.rotation.y = lerp_angle(_shield.rotation.y, tilt, 1.0 - exp(-12.0 * delta))
	if state == State.CHASE:
		_shield.position.z = move_toward(_shield.position.z, -_size.z * 0.5 - 0.3, 3.0 * delta)


func _on_respawn() -> void:
	_set_state(State.CHASE)
	_cd = 1.0
