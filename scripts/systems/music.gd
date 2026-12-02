extends Node
## 전투 배경음악 '먹비' (동양풍 브레이크코어 + 판굿, tools/music/compose_battle.py가 만든다).
## 흐름: 전주(8마디) → 드롭(8마디) → 본곡(32마디 루프). AudioStreamInteractive로 끊김 없이 잇는다.
##   - 전주: 징과 대금 독주 → 장구가 촘촘해지고 북·꽹과리 몰아치기와 상승음 → 한 박 정적
##   - 드롭: 징·크래시·서브 드롭이 터지고 모든 층이 가장 세게
##   - 본곡: 같은 길이의 층(stem) 4개를 AudioStreamSynchronized로 한 박자에 묶고,
##     먹 스타일 등급(GDD 5.2)이 오를수록 층을 하나씩 더한다 (GDD 8.4)
##       0 바탕(드론·장구·북·징·서브 베이스)  늘
##       1 브레이크비트 + 리스 베이스 + 꽹과리   점부터
##       2 가야금 리프                         필부터
##       3 대금 선율 + 꽹과리 몰아치기 + 난타      농묵부터
## 새 스테이지에 들어가면 전주부터, 죽거나 R로 다시 시작하면 전주를 건너뛰고 드롭부터 (restart).
## 마지막 웨이브가 시작되면 다음 마디에 드롭을 한 번 더 (drop).
## 드롭이 끝나고 본곡으로 넘어갈 때는 브레이크 층을 켠 채로 들어가 천천히 등급에 맞춘다 (드롭 직후 뚝 꺼지지 않게).
##
## 쓰는 법 (그룹 "music"): music.rank = 지금 등급 (-1 = 아직 없음). 음량은 master_db / enabled (일시정지 메뉴)

const PRELUDE := "res://assets/music/battle_prelude.ogg"
const DROP := "res://assets/music/battle_drop.ogg"
const LAYERS := [
	"res://assets/music/battle_0_base.ogg",
	"res://assets/music/battle_1_drums.ogg",
	"res://assets/music/battle_2_gayageum.ogg",
	"res://assets/music/battle_3_lead.ogg",
]
const BPM := 172.0
const SECTION_BARS := 8      ## 전주·드롭 길이 (마디)
const LOOP_BARS := 32        ## 본곡 길이 (마디)
const LAYER_RANK := [-99, 0, 2, 4]   ## 층마다 켜지는 최소 등급
const FADE_IN := 1.5                 ## 초당 켜지는 정도 (0~1 진폭)
const FADE_OUT := 0.35               ## 초당 빠지는 정도: 등급이 잠깐 떨어져도 음악이 뚝 끊기지 않게 천천히
const SILENT_DB := -60.0
enum Clip { PRELUDE, DROP, MAIN }

@export var enabled := true
@export var master_db := -4.0
var rank := -1

var _player: AudioStreamPlayer
var _interactive: AudioStreamInteractive
var _sync: AudioStreamSynchronized
var _amp: Array[float] = [1.0, 0.0, 0.0, 0.0]
var _last_clip := -1


func _ready() -> void:
	add_to_group("music")
	process_mode = Node.PROCESS_MODE_ALWAYS   # 일시정지 중에도 흐른다

	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = LAYERS.size()
	for i in LAYERS.size():
		_sync.set_sync_stream(i, _ogg(LAYERS[i], LOOP_BARS, true))
		_sync.set_sync_stream_volume(i, SILENT_DB)

	_interactive = AudioStreamInteractive.new()
	_interactive.clip_count = 3
	_interactive.set_clip_name(Clip.PRELUDE, "prelude")
	_interactive.set_clip_stream(Clip.PRELUDE, _ogg(PRELUDE, SECTION_BARS, false))
	_interactive.set_clip_auto_advance(Clip.PRELUDE, AudioStreamInteractive.AUTO_ADVANCE_ENABLED)
	_interactive.set_clip_auto_advance_next_clip(Clip.PRELUDE, Clip.DROP)
	_interactive.set_clip_name(Clip.DROP, "drop")
	_interactive.set_clip_stream(Clip.DROP, _ogg(DROP, SECTION_BARS, false))
	_interactive.set_clip_auto_advance(Clip.DROP, AudioStreamInteractive.AUTO_ADVANCE_ENABLED)
	_interactive.set_clip_auto_advance_next_clip(Clip.DROP, Clip.MAIN)
	_interactive.set_clip_name(Clip.MAIN, "main")
	_interactive.set_clip_stream(Clip.MAIN, _sync)
	_interactive.initial_clip = Clip.PRELUDE
	# 본곡에서 드롭으로: 다음 마디 첫머리에 바로 넘어간다 (드롭 첫 박의 징이 마디에 딱 맞게).
	# 전주→드롭에는 전환을 걸지 않는다: 걸면 전주가 끝날 때의 자동 넘김을 가로막는다 (전주는 어차피 드롭으로 끝난다)
	_interactive.add_transition(Clip.MAIN, Clip.DROP, AudioStreamInteractive.TRANSITION_FROM_TIME_NEXT_BAR,
		AudioStreamInteractive.TRANSITION_TO_TIME_START, AudioStreamInteractive.FADE_DISABLED, 1.0)

	_player = AudioStreamPlayer.new()
	_player.stream = _interactive
	add_child(_player)
	_apply_volumes()
	_player.play()


## 박자 정보를 단 ogg (마디 단위 전환에 쓴다)
func _ogg(path: String, bars: int, loop: bool) -> AudioStream:
	var s := load(path) as AudioStream
	if s is AudioStreamOggVorbis:
		var o := s as AudioStreamOggVorbis
		o.loop = loop
		o.bpm = BPM
		o.beat_count = bars * 4
		o.bar_beats = 4
	return s


## 새 스테이지: 전주부터. 죽거나 R로 다시 시작할 때(skip_prelude): 전주를 건너뛰고 바로 드롭부터
func restart(skip_prelude := false) -> void:
	_amp = [1.0, 0.0, 0.0, 0.0]
	_last_clip = -1
	_player.stop()
	_interactive.initial_clip = Clip.DROP if skip_prelude else Clip.PRELUDE
	_player.play()


## 다음 마디에 드롭 (마지막 웨이브 시작 등). 본곡이 흐를 때만
func drop() -> void:
	if current_clip() != Clip.MAIN:
		return   # 전주·드롭 중이면 곧 드롭이 오거나 이미 드롭이다
	var pb := _player.get_stream_playback() as AudioStreamPlaybackInteractive
	if pb:
		pb.switch_to_clip(Clip.DROP)


## 지금 흐르는 구간 (Clip). 재생 전이면 -1
func current_clip() -> int:
	if not _player.playing:
		return -1
	var pb := _player.get_stream_playback() as AudioStreamPlaybackInteractive
	return pb.get_current_clip_index() if pb else -1


func _process(delta: float) -> void:
	var clip := current_clip()
	if clip == Clip.MAIN and _last_clip == Clip.DROP:
		_amp[1] = 1.0   # 드롭에서 넘어올 때 브레이크를 켠 채로 들어간다
	_last_clip = clip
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
