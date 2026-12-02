extends Node
## 전투 배경음악 '먹비' (동양풍 브레이크코어, tools/music/compose_battle.py가 만든다).
## 같은 길이의 층(stem) 4개를 AudioStreamSynchronized로 한 박자에 묶어 돌리고,
## 먹 스타일 등급(GDD 5.2)이 오를수록 층을 하나씩 더한다 (GDD 8.4: 스타일 등급이 오르면 음악 레이어를 더한다).
##   0 바탕(드론·장구·서브 베이스)  늘
##   1 브레이크비트 + 리스 베이스    점부터
##   2 가야금 리프                  필부터
##   3 대금 선율 + 난타              농묵부터
## 등급이 내려가면(피격·시간 경과) 층이 천천히 빠진다. 히트스톱(Engine.time_scale)과 상관없이 흐른다.
##
## 쓰는 법 (그룹 "music"): music.rank = 지금 등급 (-1 = 아직 없음). 음량은 master_db / enabled (일시정지 메뉴)

const LAYERS := [
	"res://assets/music/battle_0_base.ogg",
	"res://assets/music/battle_1_drums.ogg",
	"res://assets/music/battle_2_gayageum.ogg",
	"res://assets/music/battle_3_lead.ogg",
]
const LAYER_RANK := [-99, 0, 2, 4]   ## 층마다 켜지는 최소 등급
const FADE_IN := 1.5                 ## 초당 켜지는 정도 (0~1 진폭)
const FADE_OUT := 0.35               ## 초당 빠지는 정도: 등급이 잠깐 떨어져도 음악이 뚝 끊기지 않게 천천히
const SILENT_DB := -60.0

@export var enabled := true
@export var master_db := -4.0
var rank := -1

var _player: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _amp: Array[float] = [0.0, 0.0, 0.0, 0.0]


func _ready() -> void:
	add_to_group("music")
	process_mode = Node.PROCESS_MODE_ALWAYS   # 일시정지 중에도 흐른다
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = LAYERS.size()
	for i in LAYERS.size():
		var s := load(LAYERS[i]) as AudioStream
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		_sync.set_sync_stream(i, s)
		_sync.set_sync_stream_volume(i, SILENT_DB)
	_player = AudioStreamPlayer.new()
	_player.stream = _sync
	add_child(_player)
	_amp[0] = 1.0
	_apply_volumes()
	_player.play()


func _process(delta: float) -> void:
	# 히트스톱으로 시간이 멈춰도 음악 페이드는 실제 시간으로
	var dt := delta / maxf(Engine.time_scale, 0.05)
	for i in LAYERS.size():
		var want := 1.0 if rank >= LAYER_RANK[i] else 0.0
		var speed := FADE_IN if want > _amp[i] else FADE_OUT
		_amp[i] = move_toward(_amp[i], want, speed * dt)
	_apply_volumes()


func _apply_volumes() -> void:
	_player.volume_db = master_db if enabled else SILENT_DB
	for i in LAYERS.size():
		var a := _amp[i]
		_sync.set_sync_stream_volume(i, SILENT_DB if a <= 0.001 else linear_to_db(a))
