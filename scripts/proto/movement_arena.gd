extends Node3D
## 스테이지 3개를 차례로 도는 아레나 (GDD 7.1, 7.2). 아레나·플레이어·카메라·HUD를 코드로 만든다.
## V 키로 탑뷰/숄더뷰를 바꿔 두 시점을 비교한다. 생김새(바닥·벽·하늘·먼 산)는 arena_look.gd.
##
## 흐름: 스테이지마다 웨이브 3개 → 마지막 웨이브를 끝내면 '먹문'(출구)이 열린다 → 먹문에 들어가면
##       화면이 종이빛으로 덮였다 걷히며 다음 스테이지로 맵이 바뀐다. 3장을 끝내면 전체 평가.
##   - 죽거나 R: 지금 스테이지를 처음부터 (GDD 8.1: 아레나 단위 체크포인트). 전체를 끝낸 뒤 R은 1장부터
##   - 디버그 모드(F1)에서 F2: 지금 스테이지를 건너뛰고 다음 스테이지로
##
## 스테이지 (GDD 7.2):
##   1장 · 먹의 뜰     160 m. 패링과 슬라이딩을 가르친다: 사격형·돌격형 + 포탑형(레이저 밑을 슬라이드로)
##   2장 · 절벽 서고   120 m. 벽 타기와 수직 전투: 높은 탑 위의 사격형·포탑형, 공중형
##   3장 · 먹구름 성채 140 m. 세 동작을 모두 섞는 고난도: 방패형 중심, 모든 적, 중급이 많다
##
## 좌표: +X 동쪽, -Z 북쪽(탑뷰 화면 위쪽). 카메라는 남쪽에서 내려다본다.

const Player := preload("res://scripts/player/player_controller.gd")
const TopDownRig := preload("res://scripts/camera/top_down_camera_rig.gd")
const ShoulderRig := preload("res://scripts/camera/shoulder_camera_rig.gd")
const Hud := preload("res://scripts/ui/movement_hud.gd")
const InputSetup := preload("res://scripts/systems/input_setup.gd")
const ShooterEnemy := preload("res://scripts/combat/shooter_enemy.gd")
const RusherEnemy := preload("res://scripts/combat/rusher_enemy.gd")
const TurretEnemy := preload("res://scripts/combat/turret_enemy.gd")
const AerialEnemy := preload("res://scripts/combat/aerial_enemy.gd")
const ShieldEnemy := preload("res://scripts/combat/shield_enemy.gd")
const CombatFx := preload("res://scripts/systems/combat_fx.gd")
const SpeedLines := preload("res://scripts/fx/speed_lines.gd")
const HitEffects := preload("res://scripts/fx/hit_effects.gd")
const ScreenFx := preload("res://scripts/fx/screen_fx.gd")
const StyleMeter := preload("res://scripts/systems/style_meter.gd")
const Sfx := preload("res://scripts/systems/sfx.gd")
const Music := preload("res://scripts/systems/music.gd")
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")
const ArenaLook := preload("res://scripts/proto/arena_look.gd")

## 먹 끌어당김 (먹이 가득 찬 적에게 반사탄 적중, GDD 3.8)
const PULL_RADIUS := 14.0      # 이 거리 안의 다른 적을 끌어당긴다
const PULL_GAP := 2.6          # 중심 적에게서 이만큼 떨어진 자리로
const PULL_HEAL := 25.0
const PULL_CHAIN_INK := 30.0   # 끌려온 적에게도 먹이 묻는다

## 체력 = 먹: 먹을 터뜨리거나 도형으로 가두면 먹을 다시 얻는다 (먹 획을 그리는 데 쓴 만큼 벌충)
const INK_GAIN_BURST := 10.0         # 먹 폭발 1번 (근접·도형)
const INK_GAIN_SHAPE_PER_ENEMY := 5.0  # 도형 안 적 1마리당

## 적중마다 되찾는 회복 가능 체력 (GDD 5.1). 근접이 원거리보다 많다
const RECOVER_ON_HIT := {
	"melee": 15.0,
	"finisher": 24.0,
	"wave": 3.0,
	"wave_big": 4.0,
	"reflect": 12.0,
	"stroke": 20.0,
}

## 먹 스타일 점수 (GDD 5.2)
const STYLE := {
	"melee": ["베기", 40.0],
	"finisher": ["마무리 베기", 70.0],
	"wave": ["검기", 20.0],
	"wave_big": ["큰 검기", 30.0],
	"parry": ["패링", 120.0],
	"reflect": ["반사탄", 80.0],
	"burst": ["먹 폭발", 200.0],
	"pull": ["먹 끌어당김", 300.0],
	"shape": ["먹 도형", 150.0],
	"stroke": ["획 긋기", 60.0],
	"kill": ["처치", 100.0],
}

## 적 종류 → 스크립트
const ENEMY_KINDS := {
	"shooter": ShooterEnemy,
	"rusher": RusherEnemy,
	"turret": TurretEnemy,
	"aerial": AerialEnemy,
	"shield": ShieldEnemy,
}
## 바닥(높이 0 근처)에만 놓는 종류: 발판 위에서 돌진하다 떨어지거나, 레이저가 발판 아래를 못 쏘지 않게
const GROUND_ONLY := ["rusher", "shield", "turret"]

## 스테이지 정의. 웨이브 항목: [종류, Vector3(x, 0, z), 등급(0 하급 / 1 중급)].
## 높이(y)는 무시하고, 놓을 때 그 자리의 가장 높은 바닥(발판 윗면)을 찾아 올린다 (_surface_y).
## extra: 손으로 놓은 적 위에 같은 비율로 (extra - 1)배를 자동으로 더 놓는다 (_extra_spawns)
const STAGES := [
	{
		"name": "1장 · 먹의 뜰",
		"half": 80.0,
		"spawn": Vector3(0, 0.1, 58),
		"exit": Vector3(0, 0, -68),
		"extra": 3,
		"waves": [
			# 1웨이브: 하급만. 중앙 광장 위와 좌우에서 쏘고, 돌격형 셋이 파고든다
			[
				["shooter", Vector3(0, 0, 0), 0],
				["shooter", Vector3(-25, 0, -8), 0],
				["shooter", Vector3(25, 0, -10), 0],
				["rusher", Vector3(14, 0, 20), 0],
				["rusher", Vector3(-12, 0, 22), 0],
				["rusher", Vector3(0, 0, -20), 0],
			],
			# 2웨이브: 포탑형 등장(레이저는 슬라이드로 밑을 지난다). 발판 위 사격형, 중급 사격형
			[
				["turret", Vector3(-22, 0, 34), 0],
				["turret", Vector3(30, 0, -26), 0],
				["rusher", Vector3(-15, 0, 10), 0],
				["rusher", Vector3(18, 0, -8), 0],
				["rusher", Vector3(35, 0, 38), 0],
				["shooter", Vector3(-40, 0, -30), 1],
				["shooter", Vector3(72, 0, -56), 0],
				["shooter", Vector3(27, 0, -45), 0],
				["shooter", Vector3(-10, 0, -62), 0],
			],
			# 3웨이브: 중급 포탑(왕복 두 번)과 중급 돌격형이 섞인다
			[
				["turret", Vector3(0, 0, -30), 1],
				["turret", Vector3(-45, 0, 12), 0],
				["turret", Vector3(45, 0, 30), 0],
				["rusher", Vector3(40, 0, 45), 1],
				["rusher", Vector3(-18, 0, 8), 0],
				["rusher", Vector3(18, 0, 8), 0],
				["rusher", Vector3(-40, 0, 45), 0],
				["shooter", Vector3(50, 0, -5), 1],
				["shooter", Vector3(-35, 0, -50), 0],
				["shooter", Vector3(5, 0, -45), 0],
				["shooter", Vector3(-70, 0, -72), 0],
			],
		],
	},
	{
		"name": "2장 · 절벽 서고",
		"half": 60.0,
		"spawn": Vector3(0, 0.1, 48),
		"exit": Vector3(0, 0, -50),
		"extra": 2,
		"waves": [
			# 1웨이브: 공중형 첫 등장. 탑 위 사격형은 올라가서 잡는다
			[
				["aerial", Vector3(-18, 0, 5), 0],
				["aerial", Vector3(18, 0, 5), 0],
				["aerial", Vector3(0, 0, -8), 0],
				["shooter", Vector3(0, 0, -22), 0],      # 가운데 탑 (7 m)
				["shooter", Vector3(-50, 0, 20), 0],     # 서쪽 턱 (4 m)
				["rusher", Vector3(-10, 0, 20), 0],
				["rusher", Vector3(10, 0, 20), 0],
			],
			# 2웨이브: 높은 탑(10 m) 꼭대기를 포탑형이 지킨다 → 굴뚝을 벽 점프로 올라 슬라이드로 레이저 밑을
			[
				["turret", Vector3(40, 0, -30), 0],      # 동쪽 탑 (10 m)
				["turret", Vector3(-40, 0, -30), 0],     # 서쪽 탑 (10 m)
				["aerial", Vector3(-25, 0, 0), 1],
				["aerial", Vector3(25, 0, 0), 0],
				["aerial", Vector3(0, 0, 25), 0],
				["aerial", Vector3(0, 0, -40), 0],
				["shooter", Vector3(-3, 0, -24), 0],
				["shooter", Vector3(50, 0, 20), 0],      # 동쪽 턱 (4 m)
				["shooter", Vector3(44, 0, -34), 0],
				["rusher", Vector3(-15, 0, 30), 0],
				["rusher", Vector3(15, 0, 30), 0],
			],
			# 3웨이브: 중급 공중형(붉은 내리찍기)과 중급 사격형이 높은 곳을 차지한다
			[
				["turret", Vector3(4, 0, -22), 1],       # 가운데 탑
				["aerial", Vector3(-30, 0, 10), 1],
				["aerial", Vector3(30, 0, 10), 1],
				["aerial", Vector3(-15, 0, -10), 0],
				["aerial", Vector3(15, 0, -10), 0],
				["aerial", Vector3(0, 0, 30), 0],
				["shooter", Vector3(-40, 0, -28), 1],    # 서쪽 탑
				["shooter", Vector3(40, 0, -28), 1],     # 동쪽 탑
				["shooter", Vector3(-50, 0, 20), 0],
				["rusher", Vector3(-20, 0, 25), 1],
				["rusher", Vector3(20, 0, 25), 0],
				["rusher", Vector3(0, 0, 10), 0],
			],
		],
	},
	{
		"name": "3장 · 먹구름 성채",
		"half": 70.0,
		"spawn": Vector3(0, 0.1, 58),
		"exit": Vector3(0, 0, -58),
		"extra": 2,
		"waves": [
			# 1웨이브: 방패형 첫 등장. 정면은 막힌다 → 돌아 들어가 벤다
			[
				["shield", Vector3(-10, 0, 20), 0],
				["shield", Vector3(10, 0, 20), 0],
				["shield", Vector3(0, 0, -10), 0],
				["shield", Vector3(-25, 0, -5), 0],
				["shooter", Vector3(50, 0, -50), 0],     # 북동 탑 (6 m)
				["shooter", Vector3(-50, 0, -50), 0],    # 북서 탑 (6 m)
				["shooter", Vector3(0, 0, -10), 0],      # 가운데 단
				["rusher", Vector3(25, 0, 0), 0],
				["rusher", Vector3(-25, 0, 30), 0],
			],
			# 2웨이브: 회랑 끝 포탑형 + 공중형 + 중급 방패형
			[
				["turret", Vector3(34, 0, 54), 0],       # 동쪽 회랑 끝
				["turret", Vector3(-34, 0, 54), 0],      # 서쪽 회랑 끝
				["shield", Vector3(0, 0, 0), 1],
				["shield", Vector3(-15, 0, -20), 0],
				["shield", Vector3(15, 0, -20), 0],
				["aerial", Vector3(-30, 0, 10), 0],
				["aerial", Vector3(30, 0, 10), 0],
				["aerial", Vector3(0, 0, -40), 0],
				["shooter", Vector3(50, 0, 30), 1],      # 남동 탑 (3.5 m)
				["shooter", Vector3(-50, 0, 30), 0],     # 남서 탑 (3.5 m)
				["shooter", Vector3(48, 0, -48), 0],
			],
			# 3웨이브: 모든 적, 중급이 많다
			[
				["turret", Vector3(0, 0, -36), 1],
				["turret", Vector3(34, 0, 54), 0],
				["shield", Vector3(-12, 0, 0), 1],
				["shield", Vector3(12, 0, 0), 1],
				["shield", Vector3(0, 0, 25), 0],
				["shield", Vector3(-30, 0, -20), 0],
				["aerial", Vector3(-25, 0, 20), 1],
				["aerial", Vector3(25, 0, -20), 0],
				["aerial", Vector3(0, 0, -45), 0],
				["rusher", Vector3(20, 0, 35), 1],
				["rusher", Vector3(-20, 0, 35), 0],
				["rusher", Vector3(40, 0, 0), 0],
				["shooter", Vector3(-50, 0, -50), 1],
				["shooter", Vector3(50, 0, -50), 0],
				["shooter", Vector3(50, 0, 30), 0],
			],
		],
	},
]
## 연습 모드(wave_mode = false)용: 1장에 모든 적을 한꺼번에 두고, 죽으면 부활
const PRACTICE_SPOTS := [
	["shooter", Vector3(0, 0, 0), 0],
	["shooter", Vector3(-40, 0, -30), 1],
	["shooter", Vector3(50, 0, -5), 0],
	["rusher", Vector3(14, 0, 20), 0],
	["rusher", Vector3(40, 0, 15), 1],
	["turret", Vector3(-22, 0, 34), 0],
	["aerial", Vector3(20, 0, -20), 0],
	["shield", Vector3(-12, 0, -40), 0],
]

const WAVE_DELAY := 1.5               # 웨이브를 끝내고 다음 웨이브가 나오기까지 (초)
const EXTRA_MIN_PLAYER_DIST := 14.0   # 자동으로 더 놓는 적은 플레이어와 이만큼은 떨어진 곳에만
const EXTRA_MIN_SPACING := 4.0        # 적끼리 최소 간격
const AERIAL_HOVER := 5.0             # 공중형은 바닥에서 이만큼 위에 놓는다
const EXIT_RADIUS := 2.6              # 먹문에 이만큼 다가가면 다음 스테이지로
const FADE_TIME := 0.45               # 스테이지가 바뀔 때 종이빛으로 덮이는/걷히는 시간

## false면 연습 모드(모든 적이 한꺼번에, 죽으면 부활). add_child 전에 정한다
var wave_mode := true
var stage := 0              # 지금 스테이지 (0부터)
var wave := 0               # 지금 웨이브 번호 (1부터, 0 = 시작 전)
var run_time := 0.0         # 지금 스테이지 경과 시간
var hits_taken := 0         # 지금 스테이지 피격 횟수
var run_cleared := false    # 지금 스테이지를 끝냈다 (먹문이 열려 있다)
var all_cleared := false    # 마지막 스테이지까지 끝냈다
var stage_results: Array = []   # 끝낸 스테이지마다 [이름, 시간, 최고 등급, 피격]
var _wave_alive := 0
var _run_id := 0
var _traveling := false
var _stage_fresh := true    # 이 스테이지에 막 들어왔다 (음악을 전주부터)
var _wave_banner: Label
var _result: Label
var _fade: ColorRect

var _stage_root: Node3D     # 지금 스테이지의 지형·내비게이션·먼 산·먹문 (스테이지가 바뀌면 통째로 지운다)
var _world_env: WorldEnvironment
var _sun: DirectionalLight3D
var _exit: Node3D
var _exit_pos := Vector3.ZERO

var fx: CanvasLayer
var speed_lines: CanvasLayer
var hit_fx: Node3D
var screen_fx: CanvasLayer
var style: CanvasLayer
var sfx: Node
var music: Node
var ink_pulls := 0
var enemies: Array[Node] = []
var kills := 0
var ink_bursts := 0
var _active_rig: Node3D

var player: CharacterBody3D
var top_rig: Node3D
var shoulder_rig: Node3D
var hud: CanvasLayer
var _use_shoulder := false


func _ready() -> void:
	add_to_group("combat_events")
	InputSetup.ensure_actions()
	_build_environment()
	_build_stage(0)

	player = Player.new()
	player.position = STAGES[0]["spawn"]
	add_child(player)

	top_rig = TopDownRig.new()
	add_child(top_rig)
	top_rig.target = player
	shoulder_rig = ShoulderRig.new()
	add_child(shoulder_rig)
	shoulder_rig.target = player

	fx = CombatFx.new()
	add_child(fx)
	speed_lines = SpeedLines.new()
	add_child(speed_lines)
	speed_lines.player = player
	hit_fx = HitEffects.new()
	add_child(hit_fx)
	screen_fx = ScreenFx.new()
	add_child(screen_fx)
	style = StyleMeter.new()
	add_child(style)
	sfx = Sfx.new()
	add_child(sfx)
	sfx.set("listener", player)
	music = Music.new()   # 먹 스타일 등급에 따라 층이 쌓이는 배경음악
	add_child(music)
	add_child(PauseMenu.new())  # Esc: 일시정지·설정 (음량, 임팩트 프레임)

	hud = Hud.new()
	add_child(hud)
	hud.player = player
	player.respawned.connect(hud.reset_top_speed)
	player.parried.connect(_on_parried)
	# 속도감 연출: 동작마다 카메라 흔들림·시야 킥 (GDD 4.1)
	player.dashed.connect(func():
		_feedback(0.25, 8.0)
		sfx.call("play", "dash"))
	player.wall_jumped.connect(func():
		_feedback(0.12, 0.0)
		sfx.call("play", "wall_jump"))
	# 버니합을 이어 갈수록 점프 소리가 조금씩 높아진다
	player.jumped.connect(func(): sfx.call("play", "jump", 0.0, 1.0 + 0.06 * mini(int(player.get("bhop_chain")), 6)))
	player.slide_started.connect(func(): sfx.call("play", "slide"))
	player.sword.swung.connect(func(combo: int): sfx.call("play", "swing_big" if combo == 3 else "swing"))
	player.sword.charge_level_up.connect(func(lv: int): sfx.call("play", "charge", 0.0, 1.0 if lv == 1 else 1.5))
	player.landed.connect(_on_landed)
	player.damaged.connect(_on_player_damaged)
	player.sword.hit_enemy.connect(_on_sword_hit)
	player.sword.ink_burst.connect(_on_ink_burst)
	player.sword.blocked.connect(func(e: Node): on_blocked(e, e.call("aim_point")))
	player.ink_trail.shape_closed.connect(_on_ink_shape)
	player.ink_trail.ink_burst.connect(_on_ink_burst)  # 도형 안 먹 스택 폭발
	player.sword.stroke_struck.connect(_on_stroke_struck)

	_set_camera_mode(false)
	_build_run_ui()

	# 방금 만든 지형이 물리 세계에 올라간 뒤에 적을 놓는다 (놓을 자리를 레이캐스트로 찾으므로)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if wave_mode:
		player.respawned.connect(_on_player_respawned)  # 죽거나 R: 1초 안에 다시 (GDD 8.2)
		_restart_run()
	else:
		# 연습 모드: 모든 적을 한꺼번에 두고, 죽으면 잠시 뒤 다시 살아난다
		for spot in PRACTICE_SPOTS:
			_spawn_enemy(spot[0], spot[1], spot[2], true)


# ---------------------------------------------------------------- 스테이지 (GDD 7.2)

## 스테이지 하나의 지형·분위기를 만든다. 이전 스테이지의 것은 통째로 지운다
func _build_stage(i: int) -> void:
	stage = i
	if _stage_root:
		# 이전 스테이지의 길찾기 메시는 지우기 전에 바로 끈다 (한 프레임이라도 새 메시와 겹치지 않게)
		for n in _stage_root.find_children("*", "NavigationRegion3D", true, false):
			(n as NavigationRegion3D).enabled = false
		_stage_root.queue_free()
		remove_child(_stage_root)
	_stage_root = Node3D.new()
	_stage_root.name = "Stage%d" % (i + 1)
	add_child(_stage_root)
	var lk := ArenaLook.look(i)
	_world_env.environment = ArenaLook.environment(i)
	_sun.light_color = lk["sun"]
	_sun.light_energy = lk["sun_energy"]
	_sun.rotation_degrees = lk["sun_rot"]
	var half: float = STAGES[i]["half"]
	ArenaLook.add_mountains(_stage_root, half, i)
	_build_shell(half)
	match i:
		0:
			_build_stage_1()
		1:
			_build_stage_2()
		_:
			_build_stage_3()
	_bake_navigation()
	_exit_pos = STAGES[i]["exit"]
	_exit = null
	_stage_fresh = true


func _stage_half() -> float:
	return float(STAGES[stage]["half"])


## 먹문에 들어갔다: 종이빛으로 덮고 → 다음 스테이지로 맵을 바꾸고 → 걷어 낸다
func _travel_to_next_stage() -> void:
	if _traveling:
		return
	_traveling = true
	var next := stage + 1
	sfx.call("play", "stage_travel")
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, FADE_TIME)
	await tw.finished
	_clear_enemies()
	if player.ink_trail:
		player.ink_trail.call("end_stroke")
	_build_stage(next)
	var spawn: Vector3 = STAGES[next]["spawn"]
	player.set("_spawn_point", spawn)
	player.global_position = spawn
	player.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	_restart_run()
	_show_banner(String(STAGES[next]["name"]), 2.2)
	var tw2 := create_tween()
	tw2.tween_property(_fade, "color:a", 0.0, FADE_TIME * 1.4)
	_traveling = false


## 디버그(F1을 켠 상태에서 F2): 지금 스테이지를 건너뛰고 다음으로. 마지막이면 1장으로
func _debug_skip_stage() -> void:
	if _traveling or not wave_mode:
		return
	if stage >= STAGES.size() - 1:
		_restart_from_first_stage()
		return
	_travel_to_next_stage()


## 전체를 끝낸 뒤 R: 1장부터 다시
func _restart_from_first_stage() -> void:
	_traveling = true
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, FADE_TIME)
	await tw.finished
	_clear_enemies()
	stage_results.clear()
	all_cleared = false
	_build_stage(0)
	var spawn: Vector3 = STAGES[0]["spawn"]
	player.set("_spawn_point", spawn)
	player.global_position = spawn
	player.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	_restart_run()
	_show_banner(String(STAGES[0]["name"]), 2.2)
	create_tween().tween_property(_fade, "color:a", 0.0, FADE_TIME * 1.4)
	_traveling = false


func _on_player_respawned() -> void:
	if _traveling:
		return
	if all_cleared:
		_restart_from_first_stage()
	else:
		_restart_run()


## 먹문: 바닥의 검은 먹 고리 + 그 위에 선 흰 빛 원반 + 멀리서도 보이는 빛기둥 (탑뷰에서 어디로 갈지 보이게)
func _open_exit() -> void:
	_exit = Node3D.new()
	_exit.position = Vector3(_exit_pos.x, _surface_y(_exit_pos.x, _exit_pos.z), _exit_pos.z)
	_stage_root.add_child(_exit)
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color(0.02, 0.02, 0.03)
	ink.roughness = 1.0
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = EXIT_RADIUS - 0.5
	tm.outer_radius = EXIT_RADIUS + 0.3
	ring.mesh = tm
	ring.position.y = 0.05
	ring.material_override = ink
	_exit.add_child(ring)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.emission_enabled = true
	glow.emission = Color(1, 1, 1)
	glow.emission_energy_multiplier = 3.0
	glow.albedo_color = Color(1, 1, 1, 0.55)
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = EXIT_RADIUS - 0.4
	cm.bottom_radius = EXIT_RADIUS - 0.4
	cm.height = 0.04
	disc.mesh = cm
	disc.position.y = 0.08
	disc.material_override = glow
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_exit.add_child(disc)
	var beam := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.2
	bm.bottom_radius = 0.9
	bm.height = 40.0
	beam.mesh = bm
	beam.position.y = 20.0
	var beam_mat := glow.duplicate() as StandardMaterial3D
	beam_mat.albedo_color = Color(1, 1, 1, 0.25)
	beam.material_override = beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_exit.add_child(beam)
	_exit.scale = Vector3(0.05, 0.05, 0.05)
	_exit.create_tween().tween_property(_exit, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var spin := ring.create_tween().set_loops()
	spin.tween_property(ring, "rotation:y", TAU, 6.0).from(0.0)
	sfx.call("play", "portal_open")


func _check_exit() -> void:
	if _exit == null or _traveling or not run_cleared or all_cleared:
		return
	var d := player.global_position - _exit.global_position
	if Vector2(d.x, d.z).length() < EXIT_RADIUS and absf(d.y) < 3.0:
		_result.visible = false
		_travel_to_next_stage()


# ---------------------------------------------------------------- 웨이브·판 (GDD 7.1, 5.2, 8.2)

func _spawn_enemy(kind: String, pos: Vector3, tier: int, respawns: bool) -> Node:
	var script: Script = ENEMY_KINDS.get(kind, ShooterEnemy)
	var e: Node3D = script.new()
	var y := _surface_y(pos.x, pos.z)
	match kind:
		"rusher", "shield":
			y += 0.1
		"aerial":
			y += AERIAL_HOVER
	e.position = Vector3(pos.x, y, pos.z)
	e.set("tier", tier)
	e.set("respawns", respawns)
	e.set("target", player)  # 플레이어와의 충돌 예외를 _ready에서 걸기 때문에 add_child 전에 정한다
	add_child(e)
	e.died.connect(_on_enemy_died)
	enemies.append(e)
	return e


func _clear_enemies() -> void:
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()
	for group in ["projectile", "player_wave"]:
		for n in get_tree().get_nodes_in_group(group):
			n.queue_free()


## 지금 스테이지를 처음 상태로: 적·탄·검기·먹 획을 지우고 점수·시간·웨이브를 되돌린 뒤 1웨이브부터
func _restart_run() -> void:
	_clear_enemies()
	_run_id += 1
	if player.ink_trail:
		player.ink_trail.call("end_stroke")
	if _exit:
		_exit.queue_free()
		_exit = null
	style.set("points", 0.0)
	style.set("best_rank", -1)
	(style.get("_recent") as Array).clear()
	kills = 0
	hud.set("kills", 0)
	hits_taken = 0
	run_time = 0.0
	run_cleared = false
	wave = 0
	_result.visible = false
	sfx.call("play", "wave_start", 0.0, 0.85)  # 재시작
	# 새 스테이지면 전주 → 드롭 → 본곡, 죽거나 R로 다시 시작하면 드롭부터 (같은 전주를 거듭 듣지 않게)
	music.call("restart", not _stage_fresh)
	_stage_fresh = false
	_next_wave()


func _waves() -> Array:
	return STAGES[stage]["waves"]


func _next_wave() -> void:
	wave += 1
	_wave_alive = 0
	var entries: Array = _waves()[wave - 1]
	for entry in entries:
		_spawn_enemy(entry[0], entry[1], entry[2], false)
		_wave_alive += 1
	var extra := int(STAGES[stage]["extra"])
	for entry in _extra_spawns(wave, entries, entries.size() * (extra - 1)):
		_spawn_enemy(entry[0], entry[1], entry[2], false)
		_wave_alive += 1
	_show_banner("%s\n웨이브 %d / %d" % [STAGES[stage]["name"], wave, _waves().size()])
	if wave > 1:
		sfx.call("play", "wave_start", 0.0, 1.0 + 0.06 * (wave - 1))
	if wave == _waves().size() and wave > 1:
		music.call("drop")      # 마지막 웨이브: 다음 마디에 드롭을 한 번 더


func _on_wave_enemy_down() -> void:
	_wave_alive -= 1
	if _wave_alive > 0 or run_cleared:
		return
	if wave >= _waves().size():
		_clear_run()
		return
	var this_run := _run_id
	get_tree().create_timer(WAVE_DELAY).timeout.connect(func():
		if _run_id == this_run and not run_cleared:  # 그사이 재시작했으면 무시
			_next_wave())


## 웨이브에 더할 적을 자동으로 고른다. 손으로 놓은 구성과 같은 비율(종류별 수, 중급 비율)을 따른다.
## 자리는 아레나 안에서 무작위로 고르되, 물리 세계로 확인한다:
##   - 발밑에 바닥이 있고(바닥 또는 발판 윗면), 몸이 들어갈 자리가 비어 있어야 한다 (벽·기둥·계단 속 금지)
##   - 돌격형·방패형·포탑형은 바닥(높이 0)에만 둔다 (GROUND_ONLY)
##   - 플레이어와 EXTRA_MIN_PLAYER_DIST, 다른 적과 EXTRA_MIN_SPACING 이상 떨어진다
## 스테이지·웨이브 번호로 씨앗을 정해 다시 시작해도 같은 배치가 나온다 (디버깅·연습용)
func _extra_spawns(wave_no: int, base: Array, count: int) -> Array:
	var out := []
	if count <= 0:
		return out
	var kinds: Array = []   # 종류를 base에 나온 만큼 담아 두고 무작위로 뽑는다 = 같은 비율
	var elites := 0
	for e in base:
		kinds.append(e[0])
		if int(e[2]) == 1:
			elites += 1
	var elite_ratio := float(elites) / base.size()
	var taken: Array[Vector3] = []
	for e in base:
		taken.append(e[1])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * wave_no + 104729 * stage + 17
	var space := get_world_3d().direct_space_state
	var player_pos := player.global_position if player else Vector3(STAGES[stage]["spawn"])
	var area := _stage_half() - 6.0
	var tries := 0
	while out.size() < count and tries < count * 60:
		tries += 1
		var kind: String = kinds[rng.randi() % kinds.size()]
		var tier := 1 if rng.randf() < elite_ratio else 0
		var xz := Vector3(rng.randf_range(-area, area), 0.0, rng.randf_range(-area, area))
		# 위에서 아래로 쏴서 그 자리의 바닥(또는 발판 윗면) 높이를 찾는다
		var q := PhysicsRayQueryParameters3D.create(xz + Vector3.UP * 30.0, xz + Vector3.DOWN * 5.0)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or (hit["normal"] as Vector3).y < 0.9:
			continue
		var ground: Vector3 = hit["position"]
		if kind in GROUND_ONLY and ground.y > 0.5:
			continue
		var pos := Vector3(xz.x, ground.y, xz.z)
		if Vector2(pos.x - player_pos.x, pos.z - player_pos.z).length() < EXTRA_MIN_PLAYER_DIST:
			continue
		if Vector2(pos.x - _exit_pos.x, pos.z - _exit_pos.z).length() < 4.0:
			continue
		var crowded := false
		for t in taken:
			if Vector2(pos.x - t.x, pos.z - t.z).length() < EXTRA_MIN_SPACING:
				crowded = true
				break
		if crowded:
			continue
		# 몸이 들어갈 자리가 비어 있는가 (가장 큰 적 몸통 크기로 확인)
		var box := BoxShape3D.new()
		box.size = Vector3(1.9, 2.6, 1.9)
		var sq := PhysicsShapeQueryParameters3D.new()
		sq.shape = box
		sq.transform = Transform3D(Basis.IDENTITY, pos + Vector3.UP * 1.5)
		if not space.intersect_shape(sq, 1).is_empty():
			continue
		taken.append(pos)
		out.append([kind, pos, tier])
	return out


## (x, z)에서 가장 높은 바닥(발판 윗면 포함)의 높이. 적·플레이어는 무시한다
func _surface_y(x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 40.0, z), Vector3(x, -5.0, z))
	var ex: Array[RID] = []
	for e in get_tree().get_nodes_in_group("enemy"):
		ex.append((e as CollisionObject3D).get_rid())
	if player:
		ex.append(player.get_rid())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return 0.0 if hit.is_empty() else float((hit["position"] as Vector3).y)


## 스테이지 클리어 평가 (GDD 5.2): 클리어 시간, 최고 먹 스타일 등급, 피격 횟수.
## 마지막 스테이지가 아니면 먹문을 열고, 마지막이면 전체 평가
func _clear_run() -> void:
	run_cleared = true
	var best: int = style.get("best_rank")
	var ranks: Array = StyleMeter.RANKS
	var best_name: String = "-" if best < 0 else String(ranks[best])
	stage_results.append([STAGES[stage]["name"], run_time, best_name, hits_taken])
	var last := stage >= STAGES.size() - 1
	if last:
		all_cleared = true
		var total := 0.0
		var lines := ""
		for r in stage_results:
			total += float(r[1])
			lines += "%s   %s   %s   피격 %d\n" % [r[0], _fmt_time(float(r[1])), r[2], int(r[3])]
		_result.text = "모든 스테이지 클리어\n\n%s\n전체 시간  %s\n\nR: 처음부터" % [lines, _fmt_time(total)]
	else:
		_result.text = "%s 클리어\n\n클리어 시간  %s\n최고 등급  %s\n피격  %d회\n\n먹문이 열렸다 — 빛기둥으로" % [
			STAGES[stage]["name"], _fmt_time(run_time), best_name, hits_taken]
		_open_exit()
	_result.visible = true
	sfx.call("play", "clear")
	fx.call("impact_frame", "clear", 4, true)
	_feedback(0.5, -6.0)
	# 결과는 잠깐 보여 주고 걷는다 (먹문까지 걸어가야 하므로). 마지막 스테이지는 그대로 둔다
	if not last:
		var this_run := _run_id
		get_tree().create_timer(4.0).timeout.connect(func():
			if _run_id == this_run and is_instance_valid(_result):
				_result.visible = false)


func _fmt_time(t: float) -> String:
	return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]


func _show_banner(text: String, hold := 1.2) -> void:
	_wave_banner.text = text
	_wave_banner.modulate.a = 1.0
	var tw := _wave_banner.create_tween()
	tw.tween_interval(hold)
	tw.tween_property(_wave_banner, "modulate:a", 0.0, 0.6)


func _build_run_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_wave_banner = Label.new()
	_wave_banner.add_theme_font_size_override("font_size", 40)
	_wave_banner.add_theme_color_override("font_outline_color", Color.BLACK)
	_wave_banner.add_theme_constant_override("outline_size", 8)
	_wave_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_wave_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wave_banner.offset_left = -400
	_wave_banner.offset_right = 400
	_wave_banner.offset_top = 80
	_wave_banner.modulate.a = 0.0
	layer.add_child(_wave_banner)
	_result = Label.new()
	_result.add_theme_font_size_override("font_size", 30)
	_result.add_theme_color_override("font_outline_color", Color.BLACK)
	_result.add_theme_constant_override("outline_size", 8)
	_result.set_anchors_preset(Control.PRESET_CENTER)
	_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_result.offset_left = -420
	_result.offset_right = 420
	_result.offset_top = -200
	_result.offset_bottom = 200
	_result.visible = false
	layer.add_child(_result)
	# 스테이지 전환 덮개: 화선지빛으로 덮였다 걷힌다
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 20
	add_child(fade_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.9, 0.87, 0.8, 0.0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(_fade)


## 먹 획과 검(붓 단계)은 먹 스타일 등급 하나로 강화된다 (ink_trail.gd TIERS, sword.gd INK_STAGES)
func _process(delta: float) -> void:
	if wave_mode and not run_cleared and not _traveling:
		run_time += delta
	_check_exit()
	if player and player.ink_trail and style:
		var r := int(style.call("rank"))
		player.ink_trail.set("rank", maxi(r, 0))
		music.set("rank", r)
		player.sword.set("rank", r)


func _feedback(trauma: float, fov: float) -> void:
	if _active_rig == null:
		return
	if trauma > 0.0:
		_active_rig.call("shake", trauma)
	if fov != 0.0:
		_active_rig.call("fov_kick", fov)  # 양수 = 넓게(대시), 음수 = 줌 펀치(큰 타격)


func _on_landed(fall_speed: float) -> void:
	if fall_speed > 3.0:
		sfx.call("play", "land", lerpf(-10.0, 4.0, clampf((fall_speed - 3.0) / 25.0, 0.0, 1.0)))
	# 높은 곳에서 떨어질수록 세게 (점프 한 번 착지 ≈ 11 m/s는 흔들지 않음)
	if fall_speed > 14.0:
		_feedback(clampf((fall_speed - 14.0) / 16.0, 0.1, 0.5), 0.0)


## 검 적중: 공격 종류마다 다른 이펙트. 근접은 묵직하게(히트스톱·흔들림 크게), 검기는 가볍게
func _on_sword_hit(enemy: Node, killed: bool, melee: bool, kind: String) -> void:
	var pos: Vector3 = enemy.call("aim_point")
	var dir := pos - player.global_position
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3(0, 0, -1)
	_style(kind)
	# 반격으로 회복 가능 체력을 되찾는다: 가까이 붙어 벨수록 많이 (GDD 5.1)
	_recover(float(RECOVER_ON_HIT.get(kind, 0.0)))
	var sword: Node = player.get("sword")
	match kind:
		"finisher", "stroke":
			sfx.call("play", "hit_heavy")
		"melee":
			sfx.call("play", "hit")
		_:
			sfx.call("play", "wave_hit", 2.0 if kind == "wave_big" else 0.0)
	match kind:
		"finisher":
			hit_fx.call("finisher_hit", pos, dir, sword.get("finisher_damage"))
			_big_moment(pos, 0.08, -6.0, 90.0)
		"melee":
			hit_fx.call("melee_hit", pos, dir, sword.get("melee_damage"))
		"wave_big":
			hit_fx.call("wave_hit", pos, dir, float(sword.get("wave_damage")) * 1.5)
		_:
			hit_fx.call("wave_hit", pos, dir, sword.get("wave_damage"))
	if killed:
		return  # 처치 연출(히트스톱·임팩트 프레임·파편)은 _on_enemy_died에서
	if melee:
		fx.call("hitstop", 0.045)
		_feedback(0.18, 0.0)
	else:
		fx.call("hitstop", 0.02)
		_feedback(0.08, 0.0)


## 먹 폭발: 근접으로 쌓인 먹을 터뜨렸다 → 가장 큰 순간 중 하나로 연출
func _on_ink_burst(enemy: Node, bonus: float, _killed: bool) -> void:
	var base := (enemy as Node3D).global_position
	var pos: Vector3 = enemy.call("aim_point")
	hit_fx.call("ink_burst", pos, base, bonus)
	sfx.call("play", "ink_burst")
	ink_bursts += 1
	_style("burst")
	_gain_ink(INK_GAIN_BURST)
	fx.call("hitstop", 0.07)
	fx.call("impact_frame", "ink_burst", 2, false)
	_big_moment(pos, 0.12, -7.0, 140.0)
	_feedback(0.4, 0.0)


## 일필휘지 차지 획 긋기 = 종베기: 하늘에서 내려친 칼이 벽까지 맵을 반으로 가른다.
## 세상(빛의 막·갈라진 바닥·파편)과 화면(두 쪽으로 벌어졌다 붙는다)을 함께 가른다
func _on_stroke_struck(from: Vector3, to: Vector3, level: int) -> void:
	var big := level >= 2
	sfx.call("play", "stroke_big" if big else "stroke")
	hit_fx.call("map_split", from, to, level)
	var cam := get_viewport().get_camera_3d()
	var size := get_viewport().get_visible_rect().size
	var px := size * 0.5
	if cam:
		# 가른 선을 화면에 옮겨 그 선을 따라 화면을 가른다.
		# 선 위의 멀리 떨어진 두 점으로 방향을 잡아야 숄더뷰(카메라가 선 바로 뒤)에서도 소실점 쪽으로 곧게 갈라진다
		var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
		var length := flat.length()
		if length > 0.5:
			var dir := flat / length
			var p1 := from + dir * minf(3.0, length * 0.3) + Vector3.UP * 0.5
			var p2 := from + dir * minf(30.0, length) + Vector3.UP * 0.5
			if not cam.is_position_behind(p1) and not cam.is_position_behind(p2):
				var a := cam.unproject_position(p1)
				var b := cam.unproject_position(p2)
				if a.distance_to(b) > 4.0:
					px = a
					screen_fx.call("split", a, (b - a).normalized(), 30.0 if big else 18.0)
	screen_fx.call("zoom_blur", 0.12 if big else 0.06, px / size)
	if big:
		fx.call("hitstop", 0.1)
		fx.call("impact_frame", "stroke", 2, false)
		_feedback(0.7, -8.0)
	else:
		fx.call("hitstop", 0.05)
		_feedback(0.4, -5.0)


## 먹 도형: 슬라이드 먹 획으로 닫힌 도형을 그렸다. 안에 적이 많을수록 점수가 크다
func _on_ink_shape(center: Vector3, inside: Array, _killed: int) -> void:
	if inside.is_empty():
		_feedback(0.08, 0.0)
		return
	var n := inside.size()
	sfx.call("play", "shape", 0.0, 1.0 + 0.08 * mini(n - 1, 4))
	_style("shape", 1.0 + 0.5 * (n - 1), " ×%d" % n if n > 1 else "")
	_gain_ink(INK_GAIN_SHAPE_PER_ENEMY * n)
	for e in inside:
		if is_instance_valid(e):
			hit_fx.call("damage_number", e.call("aim_point"), player.ink_trail.call("shape_damage"), n > 1)
	fx.call("hitstop", 0.05)
	_big_moment(center + Vector3.UP, 0.1, -5.0, 120.0)
	_feedback(0.3, 0.0)


func _on_player_damaged(_amount: float) -> void:
	hits_taken += 1
	sfx.call("play", "hurt")
	_feedback(0.3, 0.0)
	style.call("on_damaged")  # 피격하면 스타일이 한 등급만큼 깎인다


## 먹 스타일 점수 추가 (STYLE 표 기준). mul: 공중·슬라이드 처치 같은 보너스
func _style(id: String, mul := 1.0, label_suffix := "") -> void:
	if not STYLE.has(id):
		return
	var entry: Array = STYLE[id]
	style.call("add", id, String(entry[0]) + label_suffix, float(entry[1]) * mul)


## 반사탄이 적에게 맞았다 (projectile.gd → 그룹 "combat_events")
func on_reflect_hit(enemy: Node, _killed: bool, ink_full: bool) -> void:
	_style("reflect")
	sfx.call("play_at", "hit", (enemy as Node3D).global_position, 0.0, 1.15)
	_recover(float(RECOVER_ON_HIT["reflect"]))
	if ink_full:
		_ink_pull(enemy)


## 방패형이 정면 공격(베기·검기·반사탄)을 막았다: 쇠 소리와 불꽃, 짧은 히트스톱. 점수·회복은 없다
func on_blocked(enemy: Node, pos: Vector3) -> void:
	if not is_instance_valid(enemy):
		return
	var dir := pos - player.global_position
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3(0, 0, -1)
	hit_fx.call("block_hit", pos, dir)
	sfx.call("play_at", "shield_block", pos)
	if enemy.has_method("on_blocked"):
		enemy.call("on_blocked")
	fx.call("hitstop", 0.03)
	_feedback(0.12, 0.0)


## 공중형이 바닥에 내리꽂혔다: 가까울수록 크게 흔들린다
func on_enemy_slam(pos: Vector3, radius: float) -> void:
	var d := player.global_position.distance_to(pos)
	if d < radius * 4.0:
		_feedback(lerpf(0.35, 0.08, clampf(d / (radius * 4.0), 0.0, 1.0)), 0.0)


## 먹 끌어당김: 먹이 가득 찬 적을 중심으로 주변 적을 끌어모으고, 체력을 회복하고, 스타일 점수를 크게 얻는다.
## 끌려온 적에게도 먹이 묻는다 → 모아 놓고 근접으로 한꺼번에 터뜨리는 흐름
func _ink_pull(center_enemy: Node) -> void:
	var center := (center_enemy as Node3D).global_position
	var from_points := []
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == center_enemy:
			continue
		var n := e as Node3D
		var flat := Vector3(n.global_position.x - center.x, 0.0, n.global_position.z - center.z)
		if flat.length() > PULL_RADIUS or flat.length() < 0.1:
			continue
		from_points.append(n.global_position)
		var target := center + flat.normalized() * PULL_GAP
		target.y = _floor_y(target, center.y)
		e.call("pull_to", target, 0.3)
		var ink: Node = e.get("ink")
		if ink:
			ink.call("add", PULL_CHAIN_INK)
	ink_pulls += 1
	player.call("heal", PULL_HEAL)
	hit_fx.call("ink_pull", center, from_points)
	sfx.call("play", "pull")
	hit_fx.call("heal_text", player.global_position, PULL_HEAL)
	_style("pull")
	fx.call("hitstop", 0.06)
	_big_moment(center + Vector3.UP * 1.2, 0.12, -6.0, 130.0)
	_feedback(0.35, 0.0)


func _gain_ink(amount: float) -> void:
	var before: float = player.get("health")
	player.call("heal", amount)
	var got := float(player.get("health")) - before
	if got >= 1.0:
		hit_fx.call("heal_text", player.global_position, got)
		sfx.call("play", "heal")


func _recover(amount: float) -> void:
	var got: float = player.call("recover", amount)
	if got >= 1.0:
		hit_fx.call("heal_text", player.global_position, got)
		sfx.call("play", "heal")


## target 바로 아래 바닥 높이 (없으면 fallback)
func _floor_y(target: Vector3, fallback: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(target + Vector3.UP * 3.0, target + Vector3.DOWN * 20.0)
	var ex: Array[RID] = []
	for e in get_tree().get_nodes_in_group("enemy"):
		ex.append((e as CollisionObject3D).get_rid())
	ex.append(player.get_rid())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return fallback if hit.is_empty() else float((hit["position"] as Vector3).y)


## 큰 순간 연출: 화면을 가로지르는 붓터치 + 줌 블러 + 줌 펀치(시야를 확 당김)
func _big_moment(world_pos: Vector3, blur: float, zoom: float, slash_width: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var size := get_viewport().get_visible_rect().size
	var px := size * 0.5
	if cam and not cam.is_position_behind(world_pos):
		px = cam.unproject_position(world_pos)
	screen_fx.call("slash", px, randf_range(-35.0, -15.0) if randf() < 0.5 else randf_range(15.0, 35.0), slash_width)
	screen_fx.call("zoom_blur", blur, px / size)
	_feedback(0.0, zoom)


func _on_parried(_projectile: Node) -> void:
	fx.call("hitstop", 0.08)
	fx.call("impact_frame", "parry", 2, true)
	_feedback(0.35, 0.0)
	hit_fx.call("parry_text", player.global_position)
	sfx.call("play", "parry")
	_style("parry")
	var cam := get_viewport().get_camera_3d()
	var size := get_viewport().get_visible_rect().size
	var px := cam.unproject_position(player.global_position + Vector3.UP) if cam else size * 0.5
	screen_fx.call("zoom_blur", 0.06, px / size)
	_feedback(0.0, -4.0)


func _on_enemy_died(enemy: Node) -> void:
	if wave_mode:
		_on_wave_enemy_down()
	kills += 1
	hud.set("kills", kills)
	# 처치 보너스: 공중(벽·대시 포함) 처치 ×1.5, 슬라이드 중 처치 ×1.3
	var st: String = player.call("state_name")
	if st in ["공중", "벽 붙기", "대시"]:
		_style("kill", 1.5, " (공중)")
	elif st == "슬라이드":
		_style("kill", 1.3, " (슬라이드)")
	else:
		_style("kill")
	var epos := (enemy as Node3D).global_position
	var elite: bool = enemy.call("is_elite")
	hit_fx.call("enemy_killed", epos, enemy.call("body_height"), elite)
	sfx.call("play", "kill", 2.0 if elite else 0.0, 0.8 if elite else 1.0)
	_big_moment(epos + Vector3.UP * 1.2, 0.14 if elite else 0.1, -9.0 if elite else -7.0, 150.0 if elite else 120.0)
	fx.call("hitstop", 0.05)
	fx.call("impact_frame", "kill", 3, false)
	_feedback(0.45, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_camera"):
		_set_camera_mode(not _use_shoulder)
	elif event.is_action_pressed("debug_next_stage") and style and bool(style.call("is_debug")):
		_debug_skip_stage()


func _set_camera_mode(shoulder: bool) -> void:
	_use_shoulder = shoulder
	var rig: Node3D = shoulder_rig if shoulder else top_rig
	top_rig.call("activate", not shoulder)
	shoulder_rig.call("activate", shoulder)
	player.set("camera_rig", rig)
	hud.set("mode_name", rig.call("mode_name"))
	_active_rig = rig
	if speed_lines:
		speed_lines.set("camera_rig", rig)


# ---------------------------------------------------------------- 환경

## 하늘·안개·해. 스테이지가 바뀌면 _build_stage가 색과 해 방향을 바꾼다
func _build_environment() -> void:
	_world_env = WorldEnvironment.new()
	_world_env.environment = ArenaLook.environment(0)
	add_child(_world_env)

	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-55, -35, 0)
	_sun.light_energy = 1.05
	_sun.light_color = Color(1.0, 0.97, 0.9)
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 180.0
	if OS.has_feature("web"):
		# 웹(WebGL)은 그리기 호출이 비싸다: 그림자 분할 4장을 2장으로, 거리도 줄여 그림자 패스를 가볍게
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_sun.directional_shadow_max_distance = 70.0
	add_child(_sun)


# ---------------------------------------------------------------- 지형

## 모든 스테이지 공통: 바닥과 외벽. 카메라 쪽(남쪽) 외벽은 낮게 해서 시야를 가리지 않는다 (GDD 7.3)
func _build_shell(h: float) -> void:
	_box(Vector3(0, -0.5, 0), Vector3(h * 2.0, 1, h * 2.0), "floor")
	_block(0, -h - 0.5, h * 2.0 + 2.0, 1, 12, "wall")         # 북
	_block(-h - 0.5, 0, 1, h * 2.0, 12, "climb")              # 서 (벽 점프 굴뚝의 한쪽 벽이 된다)
	_block(h + 0.5, 0, 1, h * 2.0, 12, "climb")               # 동
	_block(0, h + 0.5, h * 2.0 + 2.0, 1, 1.2, "wall")         # 남 (낮은 벽)


## 1장 · 먹의 뜰 (160 × 160 m): 넓은 들판에서 패링과 슬라이드를 익힌다
##   - 슬라이드 레인: 남서쪽의 긴 통로 (70 m)
##   - 중앙 광장: 1 m 높이의 넓은 단. 둘레에 탈 수 있는 기둥 8개가 원을 이룬다 (반경 32 m)
##   - 계단 블록: 북쪽 (1.8 → 3.5 → 5 m), 꼭대기에서 동쪽으로 5 m 높이 다리가 굴뚝 A 쪽까지 이어진다
##   - 벽 점프 굴뚝 A: 북동쪽, 위층 발판 4.5 m / 굴뚝 B: 북서쪽(서쪽 외벽과 짝), 위층 발판 6 m
##   - 서쪽 중단 발판 (3 m), 동·서 들판의 높은 벽 점프 판(10 m)
##   - 낮은 엄폐벽(1.4 m): 사격형의 사선과 포탑형의 레이저를 끊는다
##   - 슬라이드 점프 연습: 남동쪽의 낮은 단상 두 개
func _build_stage_1() -> void:
	# 슬라이드 레인: 폭 3 m, 길이 70 m의 낮은 벽 통로 (남서)
	_block(-40, 66, 70, 1, 1.2, "wall")
	_block(-40, 70, 70, 1, 1.2, "wall")
	# 중앙 광장: 1 m 단 (점프 한 번으로 오른다)
	_block(0, 0, 22, 22, 1.0, "platform")
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		_block(cos(a) * 32.0, sin(a) * 32.0, 2, 2, 9, "climb")
	# 계단 블록 (북): 점프 한 번(2.5 m)으로 한 칸씩 오른다
	_block(-4, -45, 4, 4, 1.8, "platform")
	_block(0, -45, 4, 4, 3.5, "platform")
	_block(5, -45, 6, 6, 5.0, "platform")
	_block(27, -45, 38, 4, 5.0, "platform")   # 다리
	# 굴뚝 A (북동): 3.5 m 간격의 두 벽 사이를 벽 점프로 오른 뒤 동쪽 발판(4.5 m)으로
	_block(56, -58, 12, 1, 12, "climb")
	_block(56, -53.5, 12, 1, 12, "climb")
	_block(72, -56, 16, 14, 4.5, "platform")
	# 굴뚝 B (북서): 서쪽 외벽과 안쪽 벽 사이 3 m 틈을 올라 북쪽 발판(6 m)으로
	_block(-76.5, -55, 1, 16, 12, "climb")
	_block(-70, -72, 20, 16, 6, "platform")
	_block(-40, -30, 10, 10, 3.0, "platform")  # 서쪽 중단 발판
	_block(60, 25, 1, 14, 10, "climb")         # 동·서 들판의 높은 벽 점프 판
	_block(-60, 25, 1, 14, 10, "climb")
	for c in [Vector4(40, 5, 10, 1), Vector4(46, -12, 1, 10), Vector4(30, 25, 8, 1),
			Vector4(-40, 5, 10, 1), Vector4(-46, -12, 1, 10), Vector4(-30, 25, 8, 1),
			Vector4(-25, -60, 12, 1), Vector4(20, 48, 1, 8), Vector4(-15, 45, 8, 1)]:
		_block(c.x, c.y, c.z, c.w, 1.4, "wall")
	# 슬라이드 점프 연습: 4 m 간격의 낮은 단상 두 개 (남동)
	_block(45, 58, 8, 8, 1.0, "platform")
	_block(57, 58, 8, 8, 1.0, "platform")


## 2장 · 절벽 서고 (120 × 120 m): 높이로 싸운다. 탑 위의 적은 벽 점프·계단으로 올라가 잡는다
##   - 가운데 탑 (7 m): 서쪽 계단 2단(2.4 → 4.8 m)으로 오른다
##   - 동·서 높은 탑 (10 m): 탑 옆 굴뚝(안쪽 간격 3.5 m의 두 벽)을 벽 점프로 올라 탑으로 넘어간다
##   - 동·서 턱 (4 m): 남쪽 계단(2.4 m)으로
##   - 기둥 여섯 개(10 m, 탈 수 있음)가 남쪽 들판에 원을 이루고, 벽 점프 판 두 개
##   - 공중형은 들판 위 5 m를 떠다닌다 → 기둥·턱에서 뛰어 베거나 검기로
func _build_stage_2() -> void:
	# 가운데 탑 (7 m) + 서쪽 계단
	_block(0, -22, 16, 12, 7.0, "platform")
	_block(-14, -14, 4, 4, 2.4, "platform")
	_block(-10, -17, 4, 4, 4.8, "platform")
	# 동쪽 높은 탑 (10 m) + 굴뚝 (탑 서쪽 끝 x=33에 붙은 두 벽 사이를 오른다)
	_block(40, -30, 14, 14, 10.0, "platform")
	_block(26.5, -28.25, 12, 1, 13, "climb")
	_block(26.5, -23.75, 12, 1, 13, "climb")
	# 서쪽 높은 탑 (10 m) + 굴뚝
	_block(-40, -30, 14, 14, 10.0, "platform")
	_block(-26.5, -28.25, 12, 1, 13, "climb")
	_block(-26.5, -23.75, 12, 1, 13, "climb")
	# 동·서 턱 (4 m) + 남쪽 계단 (2.4 m)
	_block(50, 20, 10, 10, 4.0, "platform")
	_block(50, 27, 6, 4, 2.4, "platform")
	_block(-50, 20, 10, 10, 4.0, "platform")
	_block(-50, 27, 6, 4, 2.4, "platform")
	# 남쪽 들판의 기둥 여섯 개 (반경 18 m)
	for i in 6:
		var a := TAU * (i + 0.5) / 6.0
		_block(cos(a) * 18.0, 15.0 + sin(a) * 18.0, 2, 2, 10, "climb")
	# 벽 점프 판
	_block(30, 38, 1, 12, 10, "climb")
	_block(-30, 38, 1, 12, 10, "climb")
	# 낮은 엄폐벽 (1.4 m)
	for c in [Vector4(15, 40, 8, 1), Vector4(-15, 40, 8, 1), Vector4(20, -2, 1, 8), Vector4(-20, -2, 1, 8),
			Vector4(0, -42, 12, 1)]:
		_block(c.x, c.y, c.z, c.w, 1.4, "wall")


## 3장 · 먹구름 성채 (140 × 140 m): 세 동작을 모두 섞는다
##   - 안뜰: 낮은 성벽(1.4 m)으로 둘러싼 40 × 40 m 사각형, 네 변 가운데 문(8 m)이 뚫려 있다.
##     가운데 1 m 단 → 방패형을 문 길목에서 돌아 들어가 벤다
##   - 북쪽 모서리 탑 둘 (6 m): 탑 남쪽 굴뚝을 벽 점프로 올라간다
##   - 남쪽 모서리 탑 둘 (3.5 m): 북쪽 계단(1.8 m)으로
##   - 동·서 회랑: 4 m 폭, 50 m 길이의 낮은 벽 통로. 남쪽 끝의 포탑형이 회랑을 따라 레이저를 쏜다 → 슬라이드로
##   - 남쪽 기둥 넷 (9 m, 탈 수 있음)
func _build_stage_3() -> void:
	# 안뜰 성벽 (중심 (0, -10), 한 변 40 m, 문 8 m)
	for c in [Vector4(-12, -30, 16, 1), Vector4(12, -30, 16, 1), Vector4(-12, 10, 16, 1), Vector4(12, 10, 16, 1),
			Vector4(-20, -22, 1, 16), Vector4(-20, 2, 1, 16), Vector4(20, -22, 1, 16), Vector4(20, 2, 1, 16)]:
		_block(c.x, c.y, c.z, c.w, 1.4, "wall")
	_block(0, -10, 12, 12, 1.0, "platform")
	# 북쪽 모서리 탑 (6 m) + 탑 남쪽 굴뚝
	_block(50, -50, 12, 12, 6.0, "platform")
	_block(47.75, -37.5, 1, 12, 9, "climb")
	_block(52.25, -37.5, 1, 12, 9, "climb")
	_block(-50, -50, 12, 12, 6.0, "platform")
	_block(-47.75, -37.5, 1, 12, 9, "climb")
	_block(-52.25, -37.5, 1, 12, 9, "climb")
	# 남쪽 모서리 탑 (3.5 m) + 북쪽 계단
	_block(50, 30, 10, 10, 3.5, "platform")
	_block(50, 23, 6, 4, 1.8, "platform")
	_block(-50, 30, 10, 10, 3.5, "platform")
	_block(-50, 23, 6, 4, 1.8, "platform")
	# 동·서 회랑 (x = ±34, z 0~50)
	for sx in [-1.0, 1.0]:
		_block(sx * 32.0, 25, 1, 50, 1.2, "wall")
		_block(sx * 36.0, 25, 1, 50, 1.2, "wall")
	# 남쪽 기둥 넷
	for p in [Vector2(-18, 32), Vector2(18, 32), Vector2(-8, 46), Vector2(8, 46)]:
		_block(p.x, p.y, 2, 2, 9, "climb")
	# 북쪽 들판 엄폐벽
	for c in [Vector4(0, -46, 14, 1), Vector4(-28, -40, 1, 10), Vector4(28, -40, 1, 10)]:
		_block(c.x, c.y, c.z, c.w, 1.4, "wall")


## 적 길찾기용 내비게이션 메시: 스테이지의 정적 지형(바닥·벽·발판)으로 스테이지를 만들 때 한 번 굽는다.
## 적이 벽·다리·엄폐물을 돌아서 다가가고, 발판 위 사격형은 그 발판(따로 떨어진 섬) 안에서만 움직인다.
## 몸이 가장 큰 중급 사격형(1.6 m 폭, 2.8 m 키)에 맞춘다. 1.25 m까지의 턱은 적이 뛰어올라 지나간다
const NAV_CELL := 0.4

func _bake_navigation() -> void:
	var nav_map := get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(nav_map, NAV_CELL)
	var nm := NavigationMesh.new()
	nm.cell_size = NAV_CELL
	nm.cell_height = 0.25
	nm.agent_radius = 1.2   # 칸 크기(0.4)의 배수
	nm.agent_height = 3.0   # 칸 높이(0.25)의 배수
	nm.agent_max_climb = 1.25   # 1 m 단은 뛰어올라 지나간다 (적의 _try_hop). 엄폐벽 1.4 m는 못 넘는다
	nm.agent_max_slope = 30.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, _stage_root)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nm
	_stage_root.add_child(region)


## 바닥(y=0)에 놓인 블록. (x, z)는 중심, h는 높이. kind: "wall" / "climb" / "platform"
func _block(x: float, z: float, sx: float, sz: float, h: float, kind: String) -> void:
	_box(Vector3(x, h * 0.5, z), Vector3(sx, h, sz), kind)


func _box(center: Vector3, size: Vector3, kind: String) -> void:
	var body := StaticBody3D.new()
	body.position = center
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = ArenaLook.floor_material(stage) if kind == "floor" else ArenaLook.block_material(size, kind, stage)
	body.add_child(mesh)
	_stage_root.add_child(body)
