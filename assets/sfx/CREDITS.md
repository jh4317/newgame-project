# 효과음 출처

이 폴더의 소리는 모두 **CC0 1.0 (퍼블릭 도메인 기증)** 이다. 상업적 이용을 포함해 자유롭게 쓸 수 있고, 출처 표기 의무가 없다.
그래도 어디서 왔는지 추적할 수 있도록 남겨 둔다.

모든 파일은 원본에서 필요한 길이만 잘라 끝을 부드럽게 줄이고, 최고점을 -1 dBFS로 맞춘 모노 44.1 kHz Ogg Vorbis로 바꿨다.
게임 안 음량·음높이 흔들림은 `scripts/systems/sfx.gd`의 `LEVEL` 표에서 조절한다.
`<이름>_2` … `<이름>_5`는 같은 소리의 변형으로, 낼 때마다 그중 하나를 무작위로 고른다.

## 출처

| 묶음 | 만든 곳 | 라이선스 | 받은 곳 |
| --- | --- | --- | --- |
| SFX Kit 1.0.0 | Wyzowl | CC0 1.0 | https://github.com/wyzowl/sfx-kit |
| Impact Sounds | Kenney (kenney.nl) | CC0 1.0 | https://github.com/Boyquotes/kenney-impact-sounds-for-godot (Kenney 원본의 Godot 포트) |

## 게임 소리 → 원본 파일

| 게임 소리 | 쓰이는 곳 | 원본 |
| --- | --- | --- |
| swing | 검 휘두르기 | SFX Kit `swish-hard` |
| swing_big | 3타 마무리 휘두르기 | SFX Kit `whoosh-fast-hard` |
| hit, hit_2…5 | 근접 베기 적중 | Kenney `impact_punch_medium_000…004` |
| hit_heavy, hit_heavy_2…5 | 마무리 베기·획 긋기 적중 | Kenney `impact_punch_heavy_000…004` |
| wave_hit, wave_hit_2…5 | 검기 적중 | Kenney `impact_soft_medium_000…004` |
| kill | 적 처치 | SFX Kit `impact-heavy-hard` |
| ink_burst | 먹 폭발 | SFX Kit `appear-burst` |
| stroke | 차지 획 긋기 1단 | SFX Kit `whoosh-medium-hard` |
| stroke_big | 차지 획 긋기 2단 (종베기) | SFX Kit `cinematic-thunder-big` (앞 1.8초) |
| parry | 패링 성공 | SFX Kit `cinematic-metal-big` (앞 0.9초) |
| hurt | 피격 | SFX Kit `impact-heavy-soft` |
| heal | 회복 | SFX Kit `shimmer-short-soft` |
| jump | 점프 | SFX Kit `whoosh-fast-soft` |
| land, land_2…5 | 착지 | Kenney `footstep_concrete_000…004` |
| wall_jump | 벽 점프 | Kenney `impact_soft_heavy_000` |
| dash | 대시 | SFX Kit `zip-out-hard` |
| slide | 슬라이드 시작 (먹 획) | SFX Kit `writing-marker-draw` (앞 0.6초) |
| rush | 돌격형 돌진 | SFX Kit `whoosh-medium-medium` |
| shape | 먹 도형 완성 | SFX Kit `shimmer-medium-bright` |
| pull | 먹 끌어당김 | SFX Kit `reverse-whoosh-short-strong` |
| wave_start | 웨이브 시작 | SFX Kit `cinematic-drum-big` (앞 1.8초) |
| clear | 스테이지 클리어 | SFX Kit `sting-bright-long` |
| laser_charge | 포탑형 레이저 모으기 | SFX Kit `riser-1s-strong` |
| dive | 공중형 내리찍기 낙하 | SFX Kit `faller-1s-strong` (앞 0.6초) |
| slam | 공중형 착지 충격파 | SFX Kit `impact-deep-hard` (앞 1초) |
| shield_block, shield_block_2…5 | 방패형이 공격을 막음 | Kenney `impact_metal_heavy_000…004` |
| shield_bash | 방패형 밀치기 | SFX Kit `whoosh-fast-hard` |
| portal_open | 스테이지 출구가 열림 | SFX Kit `appear-materialise` |
| stage_travel | 다음 스테이지로 이동 | SFX Kit `reverse-whoosh-long-strong` |

## 합성음으로 남긴 소리

`telegraph`, `telegraph_red`(공격 예고), `enemy_shoot`, `enemy_shoot_red`(적 사격), `charge`(차지 단계), `laser`(포탑형 레이저)는
파일 없이 `sfx.gd`에서 합성한다. 흰색(패링 가능)과 붉은색(패링 불가) 예고를 귀로도 확실히 구분하도록 만든 신호음이라 그대로 둔다.
