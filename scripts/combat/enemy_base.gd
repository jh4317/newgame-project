extends CharacterBody3D
## 새 적(포탑형·공중형·방패형)의 공통 기반 (GDD 9.2: 적 공통 기반 스크립트 + 유형별 상태 머신).
## 사격형·돌격형과 같은 인터페이스를 맞춘다 → 검·검기·반사탄·먹 획·먹 끌어당김·아레나가 그대로 다룬다:
##   take_damage(amount) -> bool(죽었나), aim_point(), body_height(), is_elite(), is_dead(), pull_to(to, t),
##   ink(먹 수치 노드), signal died(enemy)
## 근접 패링을 받는 적은 is_parryable_attack() / on_parried(from)를, 정면을 막는 적은 blocks_hit(from)를 더 둔다.
##
## 하위 스크립트가 할 일:
##   _configure()      : 등급에 따라 _size·max_health 등을 정한다 (_ready 맨 앞에서 불린다)
##   _build_visuals()  : 몸통(_body_mesh, _body_mat)과 부속을 만든다
##   _physics_tick(dt) : 상태 머신과 이동 (_dead·_pulled일 때는 불리지 않는다)
##   _on_respawn()     : 다시 살아날 때 상태를 되돌린다

signal died(enemy: Node)

enum Tier { BASIC, ELITE }

const InkStack := preload("res://scripts/combat/ink_stack.gd")
const InkWash := preload("res://scripts/combat/ink_wash_look.gd")
const WARN_RED := Color(1.0, 0.12, 0.1)   ## 패링 불가 경고 전용 (GDD 3.1, 8.3)
const WHITE := Color(1, 1, 1)
const ELITE_MAX_INK := 160.0     # 중급 먹 한계 (하급 100)
const ELITE_BURST_MAX := 120.0   # 중급이 가득일 때 먹 폭발 추가 피해

@export var tier: Tier = Tier.BASIC     # add_child 전에 정한다
@export var max_health := 4.0           # 대미지 20 = 체력 1칸
@export var respawns := true            # 웨이브 아레나에서는 false
@export var respawn_time := 4.0
@export var stagger_damage_mul := 1.5   # 경직 중 받는 대미지 배율

var target: Node3D
var health := 4.0
var ink: Node3D  ## 먹 수치 (ink_stack.gd)

var _size := Vector3(1.4, 1.6, 1.4)
var _tint := Color(0.3, 0.3, 0.3)
var _dead := false
var _spawn := Vector3.ZERO
var _flash := 0.0
var _punch := 0.0
var _pulled := 0.0
var _col: CollisionShape3D
var _visual: Node3D
var _body_mesh: MeshInstance3D
var _body_mat: ShaderMaterial
var _stars: Node3D


func body_height() -> float:
	return _size.y


func is_elite() -> bool:
	return tier == Tier.ELITE


func is_dead() -> bool:
	return _dead


## 하위 스크립트가 경직 상태를 알려 준다 (경직 중에는 더 아프게 맞는다)
func is_staggered() -> bool:
	return false


## 반사탄·검기 조준 보정에 쓰는 지점
func aim_point() -> Vector3:
	return global_position + Vector3.UP * (_size.y * 0.55)


func _ready() -> void:
	add_to_group("enemy")
	_configure()
	health = max_health
	_spawn = global_position

	var shape := BoxShape3D.new()
	shape.size = _size
	_col = CollisionShape3D.new()
	_col.shape = shape
	_col.position.y = _size.y * 0.5
	add_child(_col)

	_visual = Node3D.new()
	add_child(_visual)
	_build_visuals()
	if is_elite():
		_add_elite_band(_size.y + 0.25)
	_build_stars(_size.y + 0.6)

	ink = InkStack.new()
	if is_elite():
		ink.max_ink = ELITE_MAX_INK
		ink.burst_max_damage = ELITE_BURST_MAX
	ink.body_height = _size.y
	ink.body_size = _size
	add_child(ink)

	if target is PhysicsBody3D:
		add_collision_exception_with(target)  # 몸으로 플레이어를 밀지 않는다 (공격은 판정으로)


func _configure() -> void:
	pass


func _build_visuals() -> void:
	_body_mesh = _box(_size, Vector3(0, _size.y * 0.5, 0), _tint)


func _physics_tick(_delta: float) -> void:
	pass


func _on_respawn() -> void:
	pass


## 이번 공격으로 죽었으면 true
func take_damage(amount: float) -> bool:
	if _dead:
		return false
	if is_staggered():
		amount *= stagger_damage_mul
	health -= amount / 20.0
	_flash = 0.12
	_punch = clampf(amount / 40.0, 0.5, 1.5)
	if health <= 0.0:
		_die()
		return true
	return false


## 먹 끌어당김에 붙잡혀 to 위치로 빨려 간다
func pull_to(to: Vector3, duration := 0.3) -> void:
	if _dead:
		return
	_flash = 0.08
	_pulled = duration + 0.1
	velocity = Vector3.ZERO
	var tw := create_tween()
	tw.tween_property(self, "global_position", to, duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _physics_process(delta: float) -> void:
	if _dead:
		return
	if _pulled > 0.0:
		_pulled -= delta
		return
	_physics_tick(delta)
	if global_position.y < -20.0:
		_die()


func _process(delta: float) -> void:
	if _dead:
		return
	_flash -= delta
	if _body_mat:
		InkWash.update(_body_mat, float(ink.call("ratio")), _flash > 0.0)
	_punch = move_toward(_punch, 0.0, 8.0 * delta)
	if _body_mesh:
		var squash := Vector3(1.0 + 0.15 * _punch, 1.0 - 0.1 * _punch, 1.0 + 0.15 * _punch)
		_body_mesh.scale = _body_mesh.scale.lerp(squash, 1.0 - exp(-25.0 * delta))
	_stars.visible = is_staggered()
	if _stars.visible:
		_stars.rotation.y += 9.0 * delta


func _die() -> void:
	_dead = true
	ink.call("reset")
	remove_from_group("enemy")
	visible = false
	velocity = Vector3.ZERO
	_col.set_deferred("disabled", true)
	died.emit(self)
	if respawns:
		get_tree().create_timer(respawn_time).timeout.connect(_respawn)


func _respawn() -> void:
	_dead = false
	health = max_health
	global_position = _spawn
	velocity = Vector3.ZERO
	_pulled = 0.0
	visible = true
	_col.set_deferred("disabled", false)
	add_to_group("enemy")
	_on_respawn()


# ---------------------------------------------------------------- 공용 도우미

func _sfx(sound: String, vol := 0.0, pitch := 1.0) -> void:
	get_tree().call_group("sfx", "play_at", sound, global_position, vol, pitch)


## 플레이어까지의 수평 벡터
func _flat_to_target() -> Vector3:
	if target == null:
		return Vector3.ZERO
	var to := target.global_position - global_position
	to.y = 0.0
	return to


func _face(dir: Vector3, turn_deg_per_sec: float, delta: float) -> void:
	if dir.length() < 0.01:
		return
	var want := atan2(-dir.x, -dir.z)
	rotation.y = rotate_toward(rotation.y, want, deg_to_rad(turn_deg_per_sec) * delta)


## 앞(-Z)을 향한 수평 방향
func _forward() -> Vector3:
	var f := -global_transform.basis.z
	f.y = 0.0
	return f.normalized()


func _can_see(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit["collider"] == target


## 아래쪽 바닥 높이 (없으면 fallback). 자기 몸과 다른 적, 플레이어는 무시한다
func _ground_below(from: Vector3, fallback: float, depth := 40.0) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * depth)
	var ex: Array[RID] = [get_rid()]
	for e in get_tree().get_nodes_in_group("enemy"):
		ex.append((e as CollisionObject3D).get_rid())
	if target is CollisionObject3D:
		ex.append((target as CollisionObject3D).get_rid())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return fallback if hit.is_empty() else float((hit["position"] as Vector3).y)


## 수묵담채 상자 하나 (몸통·부속). 첫 상자는 _body_mat이 된다
func _box(size: Vector3, pos: Vector3, tint: Color, parent: Node3D = null) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.position = pos
	var mat := InkWash.body_material(size, tint, randf() * 100.0)
	m.material_override = mat
	if _body_mat == null:
		_body_mat = mat
	(parent if parent else _visual).add_child(m)
	return m


## 스스로 빛나는 재질 (예고 색: 흰색 = 패링 가능, 붉은색 = 패링 불가)
static func glow_material(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	set_glow(m, c, energy)
	return m


static func set_glow(m: StandardMaterial3D, c: Color, energy: float) -> void:
	m.albedo_color = c
	m.emission = c
	m.emission_energy_multiplier = energy


## 중급 표시: 머리 위 흰 발광 띠 (붉은색은 경고 전용이라 쓰지 않는다)
func _add_elite_band(y: float) -> void:
	var band := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(_size.x + 0.1, 0.18, _size.z + 0.1)
	band.mesh = bm
	band.position.y = y
	band.material_override = glow_material(WHITE, 2.0)
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(band)


## 경직 표시: 머리 위를 도는 흰 점 세 개
func _build_stars(y: float) -> void:
	_stars = Node3D.new()
	_stars.position.y = y
	var mat := glow_material(WHITE, 3.0)
	for i in 3:
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.12
		sm.height = 0.24
		s.mesh = sm
		s.material_override = mat
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var a := TAU * i / 3.0
		s.position = Vector3(cos(a), 0.0, sin(a)) * 0.6
		_stars.add_child(s)
	_stars.visible = false
	_visual.add_child(_stars)
