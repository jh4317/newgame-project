#!/usr/bin/env python3
"""전투 배경음악 '먹비 (墨雨)' — 동양풍 브레이크코어 (국악 + 전자). 코드로 작곡하고 합성한다.

모든 소리를 여기서 만든다 (샘플·외부 음원 없음) → 저작권 걱정이 없다.
층(stem) 4개를 같은 길이의 루프로 뽑는다. 게임(scripts/systems/music.gd)이 먹 스타일 등급에 따라 층을 더한다.
  0 base   : 낮게 깔리는 드론, 판굿의 장구·북·징, 서브 베이스      (늘 나온다)
  1 drums  : 잘게 쪼갠 브레이크비트(킥·스네어·하이햇) + 리스 베이스 + 꽹과리 장단   (점·획부터)
  2 gayageum: 가야금 16분음 리프, 농현(떨림)·추성(밀어 올리기) + 호른 합주 메인 선율   (필·묵부터)
  3 lead   : 해금 꾸밈 선율 + 꽹과리 몰아치기 + 브레이크코어식 난타(32·64분 롤, 거꾸로 친 스네어, 비트크러시)  (농묵·일필휘지)
사물놀이 네 악기(꽹과리·징·장구·북)가 모두 들어간다: 장구·북·징이 바탕을 깔고, 꽹과리가 브레이크와 함께 앞에서 이끈다.

곡: 172 BPM, 4/4, D 계면조(D F G A C 단조 5음계). 32마디(약 44.7초) 루프.
화성: | Dm | Dm | Dm | Dm | B♭ | B♭ | B♭ | B♭ | C | C | C | C | A | A | A | A | (2번)
뒤 16마디는 선율에 시김새(꺾기·떨기)를 더하고 브레이크를 더 잘게 자른다.

곡의 흐름: 전주(8마디) → 드롭(8마디) → 본곡(32마디 루프, 층이 쌓인다). 마지막 웨이브에서 드롭을 한 번 더.
  전주: 징이 울리고 해금 독주 → 장구가 점점 촘촘해지고 북·꽹과리가 몰아치며 상승음 → 마지막 박은 정적
  드롭: 첫 박에 추임새 '얼쑤!'와 징·크래시·808 서브 드롭·큰 킥이 함께 터지고 네 층이 모두 가장 세게 (본곡 뒤 16마디 바탕), 4마디째 '어이!'

실행:  python3 tools/music/compose_battle.py <출력 폴더>
      → battle_0_base.wav … battle_3_lead.wav, battle_prelude.wav, battle_drop.wav (44.1 kHz 16비트 스테레오)
그다음 ogg로:  for f in <출력 폴더>/battle_*.wav; do ffmpeg -y -i "$f" -c:a libvorbis -q:a 5 assets/music/$(basename "${f%.wav}").ogg; done
"""
import sys
import wave
import numpy as np

SR = 44100
BPM = 172.0
BEAT = 60.0 / BPM
STEP = BEAT / 4.0            # 16분음표
BARS = 32
STEPS = BARS * 16
LOOP = int(round(STEPS * STEP * SR))
TAIL = int(2.5 * SR)         # 잔향 꼬리: 루프 앞으로 접어 넣는다 (끊김 없이 돈다)
N = LOOP + TAIL
rng = np.random.default_rng(1729)

ROOTS = [38] * 4 + [34] * 4 + [36] * 4 + [33] * 4   # D2 B♭1 C2 A1 (마디마다)


def midi(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def at(step):
    """16분음 칸 번호 → 샘플 위치"""
    return int(round(step * STEP * SR))


def new_stem():
    return np.zeros((N, 2))


def place(stem, start, sig, gain=1.0, pan=0.0):
    """mono sig를 start에 놓는다. pan: -1 왼쪽 … 1 오른쪽 (등전력)"""
    if start >= N:
        return
    end = min(N, start + len(sig))
    seg = sig[: end - start] * gain
    a = (pan + 1.0) * np.pi / 4.0
    stem[start:end, 0] += seg * np.cos(a)
    stem[start:end, 1] += seg * np.sin(a)


def t_axis(dur):
    return np.arange(int(dur * SR)) / SR


def fft_filter(x, lo=None, hi=None, slope=4.0):
    """FFT로 대역 통과 (부드러운 경사). x는 1D 또는 (n, 2)"""
    n = x.shape[0]
    f = np.fft.rfftfreq(n, 1.0 / SR)
    resp = np.ones_like(f)
    if hi:
        resp /= 1.0 + (f / hi) ** (2 * slope)
    if lo:
        resp *= 1.0 / (1.0 + (lo / np.maximum(f, 1e-3)) ** (2 * slope))
    X = np.fft.rfft(x, axis=0)
    if X.ndim == 2:
        X *= resp[:, None]
    else:
        X *= resp
    return np.fft.irfft(X, n=n, axis=0)


def noise(n):
    return rng.uniform(-1.0, 1.0, n)


# ---------------------------------------------------------------- 타악기 (한 번 만들어 두고 놓는다)

def kick():
    t = t_axis(0.42)
    f = 46.0 + 110.0 * np.exp(-t * 38.0)
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 13.0)
    s += noise(len(t)) * np.exp(-t * 500.0) * 0.4
    return np.tanh(s * 2.2) * 0.9


def snare(bright=1.0):
    t = t_axis(0.26)
    body = np.sin(2 * np.pi * np.cumsum(185.0 + 60.0 * np.exp(-t * 60)) / SR) * np.exp(-t * 22.0)
    n = fft_filter(noise(len(t)), lo=900.0, hi=7000.0 * bright, slope=2.0) * np.exp(-t * 17.0)
    return np.tanh((body * 0.7 + n * 2.6) * 1.6) * 0.8


def hat(open_=False):
    t = t_axis(0.22 if open_ else 0.06)
    n = fft_filter(noise(len(t)), lo=7000.0, slope=3.0)
    return n * np.exp(-t * (14.0 if open_ else 70.0)) * 2.0


def crash():
    t = t_axis(1.6)
    n = fft_filter(noise(len(t)), lo=3500.0, slope=2.0)
    shimmer = sum(np.sin(2 * np.pi * f * t) for f in (3150.0, 4420.0, 5610.0)) * 0.05
    return (n + shimmer) * np.exp(-t * 2.6) * 1.4


def janggu_kung():
    """궁편(왼쪽, 손바닥·궁채): 낮고 둥근 '쿵'"""
    t = t_axis(0.5)
    f = 82.0 + 70.0 * np.exp(-t * 30.0)
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 7.0)
    s += np.sin(2 * np.pi * np.cumsum(f * 1.58) / SR) * np.exp(-t * 14.0) * 0.3   # 가죽의 두 번째 진동
    s += fft_filter(noise(len(t)), hi=600.0) * np.exp(-t * 40.0) * 0.6
    return s * 0.9


def janggu_deok():
    """채편(오른쪽, 열채): 마르고 날카로운 '덕'"""
    t = t_axis(0.18)
    crack = fft_filter(noise(len(t)), lo=1800.0, hi=5200.0, slope=2.0) * np.exp(-t * 55.0) * 2.2
    tone = np.sin(2 * np.pi * 510.0 * t) * np.exp(-t * 38.0) * 0.5
    tone += np.sin(2 * np.pi * 812.0 * t) * np.exp(-t * 50.0) * 0.25
    return np.tanh((crack + tone) * 1.4) * 0.8


def resample(sig, ratio):
    """음높이를 ratio배로 (길이는 1/ratio)"""
    idx = np.arange(0, len(sig) - 1, ratio)
    return np.interp(idx, np.arange(len(sig)), sig)


def bitcrush(sig, bits=5, hold=6):
    s = np.repeat(sig[::hold], hold)[: len(sig)]
    q = 2 ** (bits - 1)
    return np.round(s * q) / q


def kkwaenggwari(open_=True):
    """꽹과리: 작은 놋쇠 징을 단단한 채로 친다. 어긋난(비조화) 높은 배음 + 쇠가 부딪는 잡음.
    open_=True면 열어 둔 '갱'(울림이 남는다), False면 왼손으로 막은 '깍'(짧게 끊긴다)"""
    t = t_axis(0.8 if open_ else 0.1)
    partials = ((1180.0, 1.0), (1530.0, 0.6), (1985.0, 0.9), (2790.0, 0.8), (3460.0, 0.7), (4170.0, 0.5),
                (4590.0, 0.5), (5820.0, 0.4), (7060.0, 0.3), (8350.0, 0.2))
    s = np.zeros_like(t)
    for i, (f, g) in enumerate(partials):
        beat = 1.0 + 0.3 * np.sin(2 * np.pi * (6.0 + 2.5 * i) * t)     # 놋쇠의 맥놀이
        drop = 1.0 + 0.02 * np.exp(-t * 40.0)                         # 치는 순간 살짝 높다
        s += np.sin(2 * np.pi * f * drop * t + i) * g * beat * np.exp(-t * ((4.0 + 1.6 * i) if open_ else 55.0))
    # 채가 놋쇠를 때리는 순간: 아주 짧고 센 '깡' (귀를 찌르는 앞머리)
    s += fft_filter(noise(len(t)), lo=2000.0, hi=12000.0, slope=2.0) * np.exp(-t * 160.0) * 4.0
    s += fft_filter(noise(len(t)), lo=3000.0, hi=10000.0, slope=2.0) * np.exp(-t * (30.0 if open_ else 80.0)) * 1.4
    return np.tanh(s * 1.6) * 0.85


def jing():
    """징: 큰 놋쇠 징. 낮은 울림이 천천히 부풀었다가 길게 흔들리며 사라진다 ('징~~')"""
    t = t_axis(3.6)
    s = np.zeros_like(t)
    for f, g, d in ((118.0, 1.0, 0.9), (121.5, 0.6, 0.9), (262.0, 0.45, 1.3), (391.0, 0.3, 1.8), (553.0, 0.18, 2.4)):
        wob = 1.0 + 0.004 * np.sin(2 * np.pi * 3.2 * t)              # 울림이 출렁인다
        s += np.sin(2 * np.pi * f * wob * t) * g * np.exp(-t * d)
    swell = np.minimum(t / 0.05, 1.0) * (0.75 + 0.25 * np.minimum(t / 0.35, 1.0))
    s += fft_filter(noise(len(t)), hi=700.0) * np.exp(-t * 25.0) * 0.5  # 솜방망이가 닿는 소리
    return s * swell * 0.55


def buk(rim=False):
    """북: 통이 큰 북. rim=False면 가죽 '둥', True면 북통을 치는 '딱'"""
    if rim:
        t = t_axis(0.08)
        s = fft_filter(noise(len(t)), lo=1200.0, hi=4500.0, slope=2.0) * np.exp(-t * 70.0) * 1.6
        s += np.sin(2 * np.pi * 760.0 * t) * np.exp(-t * 60.0) * 0.5
        return np.tanh(s) * 0.6
    t = t_axis(0.45)
    f = 64.0 + 45.0 * np.exp(-t * 25.0)
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 9.0)
    s += np.sin(2 * np.pi * np.cumsum(f * 1.7) / SR) * np.exp(-t * 16.0) * 0.25
    s += fft_filter(noise(len(t)), hi=900.0) * np.exp(-t * 45.0) * 0.7
    return np.tanh(s * 1.4) * 0.8


KICK, SNARE, SNARE_B, HAT, HAT_O, CRASH = kick(), snare(), snare(1.6), hat(), hat(True), crash()
KUNG, DEOK = janggu_kung(), janggu_deok()
KKAENG, KKAK, JING, BUK, BUK_RIM = kkwaenggwari(True), kkwaenggwari(False), jing(), buk(), buk(True)


# ---------------------------------------------------------------- 음 높이가 있는 악기

def gayageum(m, dur, nonghyeon=0.0, slide=0.0):
    """가야금: 배음마다 따로 줄어드는 가산 합성 + 뜯는 잡음.
    nonghyeon: 농현(뜯은 뒤 줄을 눌러 떠는 깊이, 반음 단위), slide: 추성(밀어 올리며 시작, 반음)"""
    t = t_axis(dur + 0.6)
    f0 = midi(m)
    bend = -slide * np.exp(-t * 18.0)
    vib = nonghyeon * np.sin(2 * np.pi * 5.2 * t) * np.clip((t - 0.12) / 0.25, 0.0, 1.0)
    f = f0 * 2.0 ** ((bend + vib) / 12.0)
    ph = 2 * np.pi * np.cumsum(f) / SR
    s = np.zeros_like(t)
    for k in range(1, 9):
        inh = 1.0 + 0.0009 * k * k   # 줄의 약한 비조화성
        s += np.sin(ph * k * inh) * np.exp(-t * (2.2 + 1.9 * k)) / k ** 0.9
    s += fft_filter(noise(len(t)), lo=1500.0) * np.exp(-t * 90.0) * 0.5   # 손가락이 줄을 뜯는 소리
    env = np.minimum(t / 0.002, 1.0) * np.clip((dur + 0.6 - t) / 0.05, 0.0, 1.0)
    return s * env * 0.5


def daegeum(notes):
    """대금 선율 한 줄 (notes: [(시작 칸, 길이 칸, midi, 꺾기)]). 음 사이를 미끄러지며 잇고,
    길게 끄는 음일수록 떨림이 깊어진다. 숨소리 + 청(갈대막)의 떨리는 잡음"""
    out = np.zeros(N)
    for i, (st, ln, m, kkeok) in enumerate(notes):
        start, dur = at(st), ln * STEP
        t = t_axis(dur + 0.12)
        f0 = midi(m)
        prev = notes[i - 1][2] if i > 0 and notes[i - 1][0] + notes[i - 1][1] >= st - 0.01 else m
        glide = (prev - m) * np.exp(-t * 28.0)                       # 앞 음에서 미끄러져 온다
        bend = -kkeok * np.exp(-t * 9.0)                              # 꺾는 소리: 아래에서 밀어 올린다
        depth = 0.35 * np.clip((t - 0.18) / 0.4, 0.0, 1.0)           # 길게 끌수록 깊은 떨림
        vib = depth * np.sin(2 * np.pi * 5.6 * t + 0.4 * np.sin(2 * np.pi * 0.7 * t))
        f = f0 * 2.0 ** ((glide + bend + vib) / 12.0)
        ph = 2 * np.pi * np.cumsum(f) / SR
        tone = np.sin(ph) + 0.32 * np.sin(2 * ph) + 0.12 * np.sin(3 * ph) + 0.05 * np.sin(4 * ph)
        breath = noise(len(t)) * (0.25 + 0.2 * np.exp(-t * 6.0))
        breath *= np.sin(ph)                                          # 숨소리가 음높이 둘레에 몰린다
        chung = np.tanh(np.sin(ph * 2.0) * 3.0) * 0.08 * (0.5 + depth)  # 청: 갈대막의 지글거림
        env = np.minimum(t / 0.045, 1.0) * np.clip((dur + 0.12 - t) / 0.12, 0.0, 1.0)
        place_mono(out, start, (tone * 0.8 + breath * 0.35 + chung) * env * 0.45)
    return out


def haegeum(notes, grit=1.0):
    """해금: 활로 줄을 문지르는 두 줄 찰현악기. 톱니파처럼 배음이 가득한 소리에 코맹맹이 울림(1~3 kHz)을 얹고,
    활 긁는 잡음과 깊은 농현(떨기)·미끄러짐(밀고 꺾기)으로 거칠고 끈질기게 운다.
    notes: [(시작 칸, 길이 칸, midi, 꺾기)]. grit: 거칠기 (활을 세게 누른다)"""
    out = np.zeros(N)
    for i, (st, ln, m, kkeok) in enumerate(notes):
        start, dur = at(st), ln * STEP
        t = t_axis(dur + 0.1)
        f0 = midi(m)
        prev = notes[i - 1][2] if i > 0 and notes[i - 1][0] + notes[i - 1][1] >= st - 0.01 else m
        glide = (prev - m) * np.exp(-t * 18.0)                        # 앞 음에서 손으로 밀어 미끄러져 온다
        bend = -kkeok * 1.5 * np.exp(-t * 7.0)                        # 아래에서 밀어 올리는 꺾기 (해금은 크게 민다)
        depth = 0.55 * np.clip((t - 0.12) / 0.35, 0.0, 1.0)           # 길게 끌수록 깊게 떠는 농현
        vib = depth * np.sin(2 * np.pi * 6.2 * t + 0.6 * np.sin(2 * np.pi * 0.9 * t))
        f = f0 * 2.0 ** ((glide + bend + vib) / 12.0)
        ph = 2 * np.pi * np.cumsum(f) / SR
        tone = np.zeros_like(t)
        for k in range(1, 18):                                        # 배음 가득 (활의 톱니 운동)
            if f0 * k > 9000.0:
                break
            tone += np.sin(ph * k) / k ** 0.85
        bow = noise(len(t)) * (0.35 + 0.4 * np.exp(-t * 12.0))        # 활 긁는 소리, 긋는 순간 세다
        bow *= 0.5 + 0.5 * np.abs(np.sin(ph * 0.5))                   # 줄의 떨림에 묶인 잡음
        env = np.minimum(t / 0.03, 1.0) * np.clip((dur + 0.1 - t) / 0.08, 0.0, 1.0)
        env *= 1.0 + 0.25 * np.sin(2 * np.pi * 2.5 * t) * depth       # 활을 밀고 당기는 세기 출렁임
        place_mono(out, start, (tone + bow * 0.6) * env)
    # 코맹맹이 울림: 울림통(대나무 통 + 오동나무 복판)의 봉우리 셋을 키우고, 낮은 쪽은 걷어 낸다
    X = np.fft.rfft(out)
    fr = np.fft.rfftfreq(len(out), 1.0 / SR)
    resp = 0.35 + sum(a / (1.0 + ((fr - fc) / bw) ** 2) for fc, bw, a in ((1150.0, 250.0, 1.6), (2300.0, 400.0, 1.1), (3400.0, 600.0, 0.6)))
    resp /= 1.0 + (300.0 / np.maximum(fr, 1.0)) ** 4
    resp /= 1.0 + (fr / 7000.0) ** 4
    out = np.fft.irfft(X * resp, n=len(out))
    out = np.tanh(out * 1.2 * grit) * 0.5                             # 세게 문지르는 거친 맛
    return out


def horn_section(notes, length=None, players=4, harmony=True):
    """호른 합주: 금관의 웅장한 선율. 숨을 세게 불수록 배음이 열려 밝아지고(밝기 봉투), 첫음은 살짝 아래에서
    올라붙는다(립 슬러). 4대가 조금씩 어긋난 음높이·박으로 함께 불어 넓게 퍼진다.
    harmony=True면 길게 끄는 음(8칸 이상)에 5도 아래 화음을 더해 받친다.
    notes: [(시작 칸, 길이 칸, midi)]. 돌려주는 값: (n, 2) 스테레오"""
    n = length or N
    out = np.zeros((n, 2))
    voices = [(0.0, 0.0, -0.5), (0.07, 0.012, 0.5), (-0.06, 0.02, -0.2), (0.04, 0.008, 0.25)][:players]
    for st, ln, m in notes:
        parts = [(m, 1.0)]
        if harmony and ln >= 8:
            parts.append((m - 5, 0.55))           # 5도 아래 (5음계 안의 4도 위 = 같은 음이름 계열)
        for pm, pg in parts:
            for det, delay, pan in voices:
                dur = ln * STEP
                t = t_axis(dur + 0.25)
                f0 = midi(pm + det)
                scoop = -0.35 * np.exp(-t * 22.0)                              # 아래에서 올라붙는 첫음
                vib = 0.08 * np.sin(2 * np.pi * 4.8 * t) * np.clip((t - 0.35) / 0.4, 0.0, 1.0)
                f = f0 * 2.0 ** ((scoop + vib) / 12.0)
                ph = 2 * np.pi * np.cumsum(f) / SR
                swell = np.minimum(t / 0.09, 1.0) * (0.85 + 0.15 * np.minimum(t / 0.6, 1.0))
                bright = 2.0 + 5.0 * swell                                    # 세게 불수록 배음이 열린다
                tone = np.zeros_like(t)
                for k in range(1, 16):
                    if f0 * k > 6000.0:
                        break
                    tone += np.sin(ph * k) * np.exp(-k / bright)
                tone += fft_filter(noise(len(t)), lo=f0, hi=f0 * 4, slope=1.5) * 0.05 * swell   # 숨
                env = swell * np.clip((dur + 0.25 - t) / 0.22, 0.0, 1.0)
                sig = tone * env * pg * 0.16
                start = at(st) + int(delay * SR)
                end = min(n, start + len(sig))
                if start >= end:
                    continue
                a = (pan + 1.0) * np.pi / 4.0
                out[start:end, 0] += sig[: end - start] * np.cos(a)
                out[start:end, 1] += sig[: end - start] * np.sin(a)
    # 호른의 따뜻한 몸통: 300~1200 Hz를 살리고 높은 쪽은 부드럽게 깎는다
    out = fft_filter(out, lo=70.0, hi=2600.0, slope=1.5)
    return out


def voice(phonemes, f0_start, f0_peak, f0_end, gain=1.0):
    """추임새 목소리: 성대 떨림(배음 가득한 펄스) + 모음 공명(포먼트) + 자음 잡음.
    phonemes: [(소리, 길이 초, 포먼트 [(F, 폭, 크기)…] 또는 "s"(치찰음))]. 음높이는 시작 → 꼭대기 → 끝으로 움직인다"""
    total = sum(d for _, d, _ in phonemes)
    t = t_axis(total + 0.05)
    u = np.clip(t / total, 0.0, 1.0)
    f0 = np.where(u < 0.45, f0_start + (f0_peak - f0_start) * (u / 0.45), f0_peak + (f0_end - f0_peak) * ((u - 0.45) / 0.55))
    f0 *= 1.0 + 0.02 * np.sin(2 * np.pi * 7.0 * t)                    # 소리 지를 때의 떨림
    ph = 2 * np.pi * np.cumsum(f0) / SR
    src = sum(np.sin(ph * k) / k for k in range(1, 40) if True)       # 성대 펄스 (톱니에 가깝다)
    src += noise(len(t)) * 0.25                                       # 숨
    out = np.zeros_like(t)
    pos = 0.0
    xf = int(0.025 * SR)
    for name, dur, form in phonemes:
        a, b = int(pos * SR), int((pos + dur) * SR)
        a0, b0 = max(0, a - xf), min(len(t), b + xf)
        seg_len = b0 - a0
        if form == "s":
            seg = fft_filter(noise(seg_len), lo=3800.0, hi=9500.0, slope=2.0) * 2.5
        else:
            X = np.fft.rfft(src[a0:b0])
            fr = np.fft.rfftfreq(seg_len, 1.0 / SR)
            resp = sum(g / (1.0 + ((fr - F) / bw) ** 2) for F, bw, g in form)
            seg = np.fft.irfft(X * resp, n=seg_len)
        w = np.ones(seg_len)
        ramp = min(xf, seg_len // 2)
        w[:ramp] = np.linspace(0.0, 1.0, ramp)
        w[-ramp:] = np.linspace(1.0, 0.0, ramp)
        out[a0:b0] += seg * w
        pos += dur
    env = np.minimum(t / 0.02, 1.0) * np.clip((total + 0.05 - t) / 0.12, 0.0, 1.0)
    out *= env
    return np.tanh(out / (np.max(np.abs(out)) + 1e-9) * 1.8) * 0.8 * gain


# 모음 포먼트 (남자 목소리, 소리 지를 때라 F1이 높다): (중심 Hz, 폭 Hz, 크기)
V_EO = [(650, 90, 1.0), (1080, 110, 0.7), (2500, 160, 0.3)]   # ㅓ
V_U = [(340, 70, 1.0), (760, 90, 0.55), (2300, 160, 0.2)]     # ㅜ
V_L = [(360, 80, 0.6), (1300, 150, 0.35), (2700, 200, 0.15)]  # ㄹ
V_EI = [(560, 90, 1.0), (1750, 150, 0.6), (2600, 180, 0.3)]   # 어이의 ㅣ쪽


def chuimsae_eolssu():
    """추임새 '얼쑤!': 얼~ 하고 끌어올렸다가 쑤! 하고 내리꽂는다. 세 사람이 함께 (조금씩 어긋나게)"""
    ph = [("eo", 0.16, V_EO), ("l", 0.06, V_L), ("ss", 0.09, "s"), ("u", 0.26, V_U)]
    out = np.zeros(int(0.75 * SR))
    for k, (detune, delay, g) in enumerate(((1.0, 0.0, 1.0), (1.04, 0.018, 0.6), (0.95, 0.032, 0.55))):
        v = voice(ph, 190 * detune, 290 * detune, 210 * detune, g)
        d = int(delay * SR)
        out[d:d + len(v)] += v[: len(out) - d]
    return out


def chuimsae_eoi():
    """받는 소리 '어이!': 짧고 높게 치고 올라간다"""
    ph = [("eo", 0.12, V_EO), ("i", 0.2, V_EI)]
    out = np.zeros(int(0.55 * SR))
    for k, (detune, delay, g) in enumerate(((1.0, 0.0, 1.0), (1.05, 0.02, 0.6))):
        v = voice(ph, 230 * detune, 330 * detune, 280 * detune, g)
        d = int(delay * SR)
        out[d:d + len(v)] += v[: len(out) - d]
    return out


def place_mono(arr, start, sig):
    end = min(len(arr), start + len(sig))
    if start < end:
        arr[start:end] += sig[: end - start]


def saw(f, t):
    ph = np.cumsum(f) / SR if np.ndim(f) else f * t
    return 2.0 * (ph % 1.0) - 1.0


# ---------------------------------------------------------------- 리버브 (짧은 홀)

def reverb(stem, wet=0.3, decay=0.5, pre=0.018):
    n_ir = int(2.2 * SR)
    t = np.arange(n_ir) / SR
    out = stem.copy()
    for ch in range(2):
        ir = rng.normal(0, 1, n_ir) * np.exp(-t / decay)
        ir[: int(pre * SR)] = 0.0
        ir = fft_filter(ir, hi=5500.0, slope=1.0)
        ir /= np.sqrt(np.sum(ir ** 2))
        x = stem[:, ch]
        L = len(x) + n_ir
        y = np.fft.irfft(np.fft.rfft(x, L) * np.fft.rfft(ir, L), L)[: len(x)]
        out[:, ch] += y * wet
    return out


# ---------------------------------------------------------------- 층 0: 바탕 (드론 + 장구 + 서브 베이스)

def layer_base():
    s = new_stem()
    # 드론: D와 A, 살짝 어긋난 사인 둘이 천천히 맥놀이한다 + 바람 소리
    t = np.arange(N) / SR
    drone = np.zeros(N)
    for m, g in ((50, 0.5), (57, 0.35), (62, 0.18)):
        for det in (-0.06, 0.06):
            drone += np.sin(2 * np.pi * midi(m + det) * t) * g
    wind = fft_filter(noise(N), lo=400.0, hi=1600.0, slope=1.5) * (0.5 + 0.5 * np.sin(2 * np.pi * t / (8 * BEAT * 4)))
    pad = drone * 0.12 + wind * 0.25
    s[:, 0] += pad
    s[:, 1] += np.roll(pad, 300)
    # 화음 패드: 화성 근음 + 5도 + 옥타브 (조용히, 천천히 부풀었다 빠진다)
    for bar in range(BARS):
        root = ROOTS[bar % 16] + 24
        if bar % 4 == 0:
            tt = t_axis(4 * 4 * STEP + 0.3)
            env = np.minimum(tt / 0.8, 1.0) * np.clip((tt[-1] - tt) / 0.6, 0.0, 1.0)
            ch = sum(np.sin(2 * np.pi * midi(root + iv) * tt * (1 + d)) for iv in (0, 7, 12) for d in (-0.002, 0.002))
            place(s, at(bar * 16), ch * env * 0.05, pan=0.0)
    # 장구: 휘모리 느낌의 빠른 장단. 궁편은 왼쪽, 채편은 오른쪽
    kung = [0, 8, 11]
    deok = [3, 6, 10, 12, 14]
    for bar in range(BARS):
        b = bar * 16
        for k in kung:
            place(s, at(b + k), KUNG, 0.9 if k == 0 else 0.6, pan=-0.45)
        for k in deok:
            place(s, at(b + k), DEOK, 0.55 if k in (6, 12) else 0.35, pan=0.45)
        if bar % 4 == 3:   # 4마디마다 채편 '기덕' (꾸밈)
            place(s, at(b + 15), DEOK, 0.3, pan=0.45)
            place(s, at(b + 15.5), DEOK, 0.45, pan=0.45)
    # 북: 장구 궁편과 엇갈려 '둥'을 깔고, 북통 '딱'으로 박을 짚는다 (가운데 조금 왼쪽)
    for bar in range(BARS):
        b = bar * 16
        for k, g in ((0, 0.9), (6, 0.6), (8, 0.75), (13, 0.55)):
            place(s, at(b + k), BUK, g, pan=-0.15)
        for k in (4, 12):
            place(s, at(b + k), BUK_RIM, 0.35, pan=-0.15)
    # 징: 2마디마다 첫 박에 길게. 판이 한 바퀴 돌 때(8마디)는 더 세게
    for bar in range(0, BARS, 2):
        place(s, at(bar * 16), JING, 0.75 if bar % 8 == 0 else 0.5, pan=0.1)
    # 서브 베이스: 근음 사인 (층 1의 리스 베이스 밑을 받친다)
    for bar in range(BARS):
        f = midi(ROOTS[bar % 16])
        tt = t_axis(16 * STEP)
        env = np.minimum(tt / 0.01, 1.0) * np.clip((tt[-1] - tt) / 0.02, 0.0, 1.0)
        place(s, at(bar * 16), np.sin(2 * np.pi * f * tt) * env * 0.15)
    s[:, 0] *= kick_duck()
    s[:, 1] *= kick_duck()
    return reverb(s, wet=0.22, decay=0.7)


# ---------------------------------------------------------------- 층 1: 브레이크비트 + 리스 베이스

# 한 마디 16칸 기본 브레이크: (칸, 소리, 세기)
BREAK = [
    (0, "k", 1.0), (2, "k", 0.6), (4, "s", 1.0), (7, "s", 0.35), (9, "s", 0.4),
    (10, "k", 0.9), (11, "k", 0.55), (12, "s", 1.0), (14, "s", 0.3), (15, "s", 0.5),
]


def chop_bar(bar, hard):
    """브레이크코어식 자르기: 4칸 조각을 뒤섞고, 되풀이하고, 마디 끝에서 롤로 몰아친다"""
    ev = list(BREAK)
    r = np.random.default_rng(bar * 31 + (7 if hard else 0))
    if bar % 2 == 1 or hard:
        pieces = [[e for e in ev if 4 * p <= e[0] < 4 * p + 4] for p in range(4)]
        order = [0, 1, 2, 3]
        if r.random() < 0.6:
            order = [0, int(r.integers(0, 4)), int(r.integers(1, 4)), 3]
        if r.random() < 0.4:
            order[2] = order[1]   # 같은 조각을 되풀이 (말더듬기)
        ev = [(4 * i + e[0] % 4, e[1], e[2]) for i, p in enumerate(order) for e in pieces[p]]
    if bar % 4 == 3:
        # 마지막 박을 스네어 롤로: 32분음, 뒤 16칸 마디(hard)는 64분음으로 올라가며 세진다
        ev = [e for e in ev if e[0] < 12]
        n = 16 if hard else 8
        for i in range(n):
            ev.append((12 + 4.0 * i / n, "roll", 0.35 + 0.65 * i / n))
    return ev


_DUCK = None


def kick_duck(depth=0.75, release=9.0):
    """사이드체인: 브레이크의 킥이 칠 때마다 베이스·드론을 눌렀다 놓는다 → 킥이 튀어나온다"""
    global _DUCK
    if _DUCK is None:
        env = np.zeros(N)
        tt = t_axis(0.5)
        shape = np.exp(-tt * release)
        for bar in range(BARS):
            for st, kind, g in chop_bar(bar, bar >= 16):
                if kind == "k":
                    place_mono(env, at(bar * 16 + st), shape * g)
        _DUCK = 1.0 - depth * np.clip(env, 0.0, 1.0)
    return _DUCK


def layer_drums():
    s = new_stem()
    for bar in range(BARS):
        hard = bar >= 16
        b = bar * 16
        for st, kind, g in chop_bar(bar, hard):
            pos = at(b + st)
            if kind == "k":
                place(s, pos, KICK, g * 1.15)
            elif kind == "s":
                place(s, pos, SNARE if g > 0.5 else SNARE_B, g * 1.25, pan=0.05)
            elif kind == "roll":
                place(s, pos, resample(SNARE, 0.9 + 0.5 * g), g * 0.6, pan=0.05)
        # 하이햇: 16분음, 박 사이는 약하게. 뒤 16마디는 열린 햇을 섞는다
        for k in range(16):
            g = 0.22 if k % 2 == 0 else 0.11
            place(s, at(b + k), HAT_O if (hard and k % 8 == 6) else HAT, g, pan=0.35)
        if bar % 8 == 0:
            place(s, at(b), CRASH, 0.3, pan=-0.2)
    # 꽹과리 장단 (휘모리 느낌): 열린 '갱'으로 박을 세우고 막은 '깍'으로 사이를 채운다. 오른쪽 조금
    kkw = [(0, "갱", 1.0), (2, "깍", 0.5), (3, "깍", 0.45), (4, "갱", 0.7), (6, "갱", 0.6), (7, "깍", 0.45),
           (8, "갱", 0.9), (10, "깍", 0.5), (11, "갱", 0.6), (12, "갱", 0.75), (14, "깍", 0.5), (15, "깍", 0.55)]
    for bar in range(BARS):
        b = bar * 16
        for k, kind, g in kkw:
            if bar % 4 == 3 and k >= 12:
                continue   # 4마디 끝은 비워 두고 '달아치기'로
            place(s, at(b + k), KKAENG if kind == "갱" else KKAK, g * 1.15, pan=0.3)
            if kind == "갱":   # 부쇠: 두 번째 꽹과리가 살짝 늦게 같은 박을 받친다 (두 대가 맞부딪는 판굿 소리)
                place(s, at(b + k) + int(0.012 * SR), resample(KKAENG, 1.06), g * 0.6, pan=-0.3)
        if bar % 4 == 3:
            # 달아치기: 막은 소리로 32분음을 몰아치다 마지막에 열어 터뜨린다
            for i in range(7):
                place(s, at(b + 12 + 0.5 * i), KKAK, (0.35 + 0.08 * i) * 1.15, pan=0.3)
            place(s, at(b + 15.5), KKAENG, 1.2, pan=0.3)
            place(s, at(b + 15.5) + int(0.012 * SR), resample(KKAENG, 1.06), 0.7, pan=-0.3)
    # 리스 베이스: 어긋난 톱니 둘 + 걸림 → 낮게 깎는다. 근음을 길게 끌고, 10번째 칸에서 다시 친다
    bass = np.zeros(N)
    for bar in range(BARS):
        f = midi(ROOTS[bar % 16] + 12)
        for st, ln in ((0, 9), (10, 6)):
            tt = t_axis(ln * STEP)
            wob = 1.0 + 0.004 * np.sin(2 * np.pi * 0.9 * tt)
            x = saw(f * 0.995 * wob, tt) + saw(f * 1.005 / wob, tt) + 0.6 * saw(f * 0.5, tt)
            env = np.minimum(tt / 0.006, 1.0) * np.clip((tt[-1] - tt) / 0.03, 0.0, 1.0)
            place_mono(bass, at(bar * 16 + st), np.tanh(x * 1.8) * env)
    bass = fft_filter(bass, hi=520.0, slope=2.0) * 0.15 * kick_duck()
    s[:, 0] += bass
    s[:, 1] += bass
    return s


# ---------------------------------------------------------------- 층 2: 가야금 리프

RIFFS = {  # 화음별 16분음 8칸 무늬 (5음계 안에서)
    38: [62, 69, 74, 72, 69, 65, 67, 69],
    34: [58, 65, 70, 69, 65, 62, 65, 67],
    36: [60, 67, 72, 74, 72, 67, 65, 67],
    33: [57, 64, 69, 72, 69, 64, 62, 64],
}


def layer_gayageum():
    s = new_stem()
    for bar in range(BARS):
        riff = RIFFS[ROOTS[bar % 16]]
        b = bar * 16
        for k in range(16):
            m = riff[k % 8]
            accent = 1.0 if k % 4 == 0 else 0.62
            long_note = (bar % 4 == 3 and k == 12)
            if long_note:
                # 4마디 끝: 높은 음을 길게 뜯고 농현으로 떤다
                place(s, at(b + k), gayageum(m + 12, 4 * STEP, nonghyeon=0.6, slide=1.0), 0.9, pan=-0.3)
                break
            slide = 1.0 if (bar % 2 == 1 and k == 8) else 0.0
            place(s, at(b + k), gayageum(m, 1.2 * STEP, nonghyeon=0.12, slide=slide), accent * 0.7, pan=-0.3)
    s = reverb(s, wet=0.35, decay=0.55)
    # 호른 합주: 메인 선율을 한 옥타브 아래에서 웅장하게 (필 등급부터 가야금과 함께 들어온다).
    # 뒤 16마디에서 해금이 달음질하는 자리는 긴 음으로 버틴다
    horn_notes = []
    for half in range(2):
        for bar, st, ln, m in MELODY:
            horn_notes.append(((bar + 16 * half) * 16 + st, ln, m - 12))
    horns = reverb(horn_section(horn_notes), wet=0.5, decay=1.1, pre=0.03)
    return s + horns * 0.75


# ---------------------------------------------------------------- 층 3: 대금 선율 + 난타

# 앞 16마디 선율: (마디, 칸, 길이, midi). 마디마다 화성(Dm B♭ C A)에 맞춘 5음계 음
MELODY = [
    (0, 0, 6, 74), (0, 6, 2, 77), (0, 8, 8, 79),
    (1, 0, 4, 81), (1, 4, 4, 79), (1, 8, 8, 77),
    (2, 0, 8, 74), (2, 8, 4, 72), (2, 12, 4, 74),
    (3, 0, 16, 69),
    (4, 0, 6, 77), (4, 6, 2, 79), (4, 8, 8, 81),
    (5, 0, 4, 84), (5, 4, 4, 81), (5, 8, 4, 79), (5, 12, 4, 77),
    (6, 0, 12, 79), (6, 12, 4, 77),
    (7, 0, 16, 74),
    (8, 0, 6, 79), (8, 6, 2, 81), (8, 8, 8, 84),
    (9, 0, 4, 86), (9, 4, 4, 84), (9, 8, 8, 81),
    (10, 0, 8, 79), (10, 8, 4, 81), (10, 12, 4, 79),
    (11, 0, 16, 77),
    (12, 0, 8, 81), (12, 8, 4, 79), (12, 12, 4, 77),
    (13, 0, 8, 74), (13, 8, 8, 72),
    (14, 0, 4, 69), (14, 4, 4, 72), (14, 8, 8, 74),
    (15, 0, 16, 74),
]
RUN = [74, 77, 79, 81, 84, 81, 79, 77, 74, 72, 74, 77, 79, 77, 74, 72]   # 긴 음 대신 몰아치는 16분음


def layer_lead():
    notes = []
    for half in range(2):
        for bar, st, ln, m in MELODY:
            b = (bar + 16 * half) * 16
            if half == 1 and ln == 16:
                # 뒤 16마디: 길게 끄는 음 자리를 16분음 달음질로
                shift = m - 74
                for k in range(16):
                    notes.append((b + k, 1, RUN[k] + shift, 0.0))
                continue
            kkeok = 1.0 if (ln >= 8 and (half == 1 or bar % 4 == 0)) else 0.0
            notes.append((b + st, ln, m, kkeok))
    # 해금: 호른(층 2) 위에서 원래 높이로 꺾고 떨며 얹는다
    lead = haegeum(notes)
    s = new_stem()
    s[:, 0] += lead * 0.95
    s[:, 1] += lead * 1.1
    s = reverb(s, wet=0.3, decay=0.6)
    # 난타: 거꾸로 친 스네어로 마디를 빨아들이고, 비트크러시한 킥·스네어로 칸 사이를 메운다
    rev = SNARE[::-1]
    crushed_k = bitcrush(KICK, 4, 8)
    crushed_s = bitcrush(SNARE, 5, 5)
    for bar in range(BARS):
        b = bar * 16
        r = np.random.default_rng(bar * 97 + 3)
        if bar % 2 == 1:
            place(s, at(b + 16) - len(rev), rev, 0.5, pan=-0.1)
        for k in range(16):
            x = r.random()
            if x < 0.12:
                place(s, at(b + k + 0.5), crushed_s, 0.32, pan=r.uniform(-0.6, 0.6))
            elif x < 0.18:
                place(s, at(b + k + 0.5), crushed_k, 0.45)
        if bar % 4 == 2:
            # 꽹과리 몰아치기: 마디 뒤 반을 열린 '갱' 16분음으로 점점 세게 (판굿이 달아오른다)
            for i in range(8):
                place(s, at(b + 8 + i), KKAENG, 0.3 + 0.08 * i, pan=0.3)
        if bar >= 16 and bar % 4 == 0:
            for i in range(8):   # 뒤 16마디: 마디 첫머리를 32분음 '깍'으로 쪼갠다
                place(s, at(b + 0.5 * i), KKAK, 0.5, pan=0.3)
        if bar % 4 == 1:
            # 64분음 말더듬기: 스네어를 점점 높게
            for i in range(8):
                place(s, at(b + 8 + 0.5 * i), resample(SNARE, 1.0 + 0.12 * i), 0.25 + 0.05 * i, pan=0.2)
    return s


# ---------------------------------------------------------------- 전주 / 드롭 (한 번씩 흐르는 구간)

PRE_BARS = 8
DROP_BARS = 8


def sec_stem(bars):
    return np.zeros((at(bars * 16) + TAIL, 2))


def place_sec(stem, start, sig, gain=1.0, pan=0.0):
    end = min(len(stem), start + len(sig))
    if start >= end:
        return
    seg = sig[: end - start] * gain
    a = (pan + 1.0) * np.pi / 4.0
    stem[start:end, 0] += seg * np.cos(a)
    stem[start:end, 1] += seg * np.sin(a)


def riser(dur):
    """잡음이 위로 쓸려 올라가며 커진다 (드롭 직전)"""
    t = t_axis(dur)
    out = np.zeros_like(t)
    seg = int(0.05 * SR)
    for i in range(0, len(t), seg):
        u = i / len(t)
        fc = 300.0 * (30.0 ** u)
        chunk = fft_filter(noise(seg * 2), lo=fc * 0.7, hi=fc * 1.4, slope=2.0)[:seg]
        out[i:i + seg] += chunk[: len(out[i:i + seg])] * (0.15 + 0.85 * u ** 2)
    return out * 1.6


def sub_drop():
    """808 서브 드롭: 낮은 음이 길게 떨어지며 바닥을 울린다"""
    t = t_axis(2.2)
    f = 30.0 + 55.0 * np.exp(-t * 1.6)
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 1.3)
    return np.tanh(s * 1.8) * 0.9


def make_prelude():
    """전주 8마디: 징이 울리고 대금이 홀로 분다 → 4마디부터 장구가 점점 촘촘해지고
    → 7마디에 북·꽹과리가 몰아치며 상승음이 차오른다 → 마지막 박은 숨을 멈춘다 (드롭 직전의 정적)"""
    s = sec_stem(PRE_BARS)
    n = len(s)
    t = np.arange(n) / SR
    # 드론: 2마디에 걸쳐 피어오른다
    fade = np.clip(t / (2 * 16 * STEP), 0.0, 1.0)
    drone = sum(np.sin(2 * np.pi * midi(m + d) * t) * g for m, g in ((38, 0.5), (45, 0.35), (50, 0.2)) for d in (-0.05, 0.05))
    wind = fft_filter(noise(n), lo=500.0, hi=2000.0, slope=1.5)
    bed = (drone * 0.1 + wind * 0.18) * fade
    bed[at(PRE_BARS * 16 - 4):] = 0.0   # 마지막 박: 숨을 멈춘다
    s[:, 0] += bed
    s[:, 1] += np.roll(bed, 300)
    place_sec(s, 0, JING, 1.0, pan=0.1)
    place_sec(s, at(64), JING, 0.7, pan=0.1)
    # 해금 독주: 길게 끌며 꺾고 떤다
    lead = haegeum([(4, 26, 74, 1.0), (32, 8, 77, 0.0), (40, 12, 79, 1.0), (52, 12, 77, 0.0),
                    (64, 16, 81, 1.0), (80, 8, 79, 0.0), (88, 8, 77, 0.0), (96, 22, 74, 1.0)])[: n]
    ld = np.zeros((n, 2))
    ld[:, 0] = lead * 1.3
    ld[:, 1] = lead * 1.45
    s += reverb(ld, wet=0.55, decay=0.9) * 0.9
    # 호른: 4마디부터 길게 부풀며 드롭으로 끌고 간다 (D → F → A → 높은 D로 올라간다)
    hn = horn_section([(64, 16, 57), (80, 16, 62), (96, 16, 65), (112, 12, 69)], length=n)
    ramp = np.clip((np.arange(n) / SR - at(64) / SR) / (at(124) / SR - at(64) / SR), 0.0, 1.0)
    hn *= (0.5 + 0.9 * ramp)[:, None]
    hn[at(124):] = 0.0
    s += reverb(hn, wet=0.5, decay=1.1, pre=0.03)[: n] * 1.5
    # 장구: 4마디부터 박 → 8분 → 16분으로 촘촘해진다
    for bar in range(4, PRE_BARS):
        b = bar * 16
        step = {4: 4, 5: 2, 6: 1, 7: 1}[bar]
        for k in range(0, 16, step):
            if bar == 7 and k >= 12:
                break
            g = 0.3 + 0.08 * (bar - 4) + (0.15 if k % 4 == 0 else 0.0)
            place_sec(s, at(b + k), DEOK, g, pan=0.45)
        place_sec(s, at(b), KUNG, 0.7, pan=-0.45)
        place_sec(s, at(b + 8), KUNG, 0.55, pan=-0.45)
    # 북: 6~7마디 박마다 점점 세게
    for i, k in enumerate(range(96, 124, 4)):
        place_sec(s, at(k), BUK, 0.45 + 0.08 * i, pan=-0.15)
    # 꽹과리: 7마디 '깍' 32분음 몰아치기, 점점 세게
    for i in range(24):
        place_sec(s, at(112 + 0.5 * i), KKAK, 0.2 + 0.03 * i, pan=0.25)
    # 상승음 (6~7마디) + 거꾸로 친 크래시가 드롭 첫 박으로 빨려 든다
    rs = riser((at(124) - at(96)) / SR) * 0.5
    place_sec(s, at(96), rs, 1.0)
    rc = CRASH[::-1][-int(0.9 * SR):]
    place_sec(s, at(PRE_BARS * 16) - len(rc), rc, 0.7)
    out = s[: at(PRE_BARS * 16)].copy()
    return out


def make_drop(stems_hard):
    """드롭 8마디: 첫 박에 징·크래시·서브 드롭·큰 킥이 함께 터지고, 네 층이 모두 가장 센 소리(뒤 16마디 구간)로 몰아친다"""
    s = stems_hard.copy()
    # 추임새가 들리도록 첫 0.55초 동안 연주를 비켜 준다 (징·킥·서브 드롭·꽹과리 첫 타는 아래에서 그대로 더한다)
    duck = np.ones(len(s))
    a, b = int(0.55 * SR), int(0.75 * SR)
    duck[:a] = 0.4
    duck[a:b] = np.linspace(0.4, 1.0, b - a)
    s *= duck[:, None]
    place_sec(s, 0, JING, 1.1, pan=0.1)
    place_sec(s, 0, CRASH, 0.9, pan=-0.2)
    place_sec(s, 0, sub_drop(), 0.9)
    place_sec(s, 0, KICK, 1.2)
    place_sec(s, 0, KKAENG, 1.3, pan=0.25)
    # 추임새: 첫 박에 '얼쑤!' (드롭이 터지는 순간 판이 함께 외친다), 4마디째에 '어이!'
    ch = np.zeros((int(0.75 * SR), 2))
    v = chuimsae_eolssu()
    ch[:, 0], ch[:, 1] = v * 0.95, v
    ch = reverb(ch, wet=0.35, decay=0.5)
    s[: len(ch)] += ch * 2.4
    v2 = chuimsae_eoi()
    place_sec(s, at(64) + int(0.05 * SR), v2, 1.8, pan=-0.1)
    # 4마디째에 한 번 더: 징 + 꽹과리 '갱' 연타
    place_sec(s, at(64), JING, 0.8, pan=0.1)
    for i in range(8):
        place_sec(s, at(56 + i), KKAENG, 0.3 + 0.06 * i, pan=0.25)
    return s


# ---------------------------------------------------------------- 마무리

def fold(stem):
    """잔향 꼬리를 루프 앞으로 접어 넣어 끊김 없이 돌게 한다"""
    out = stem[:LOOP].copy()
    out[:TAIL] += stem[LOOP:LOOP + TAIL]
    return out


def soft_limit(x, knee=0.7, ceiling=0.95):
    """knee 위는 tanh로 부드럽게 눌러 ceiling을 넘지 않게"""
    ax = np.abs(x)
    over = ax > knee
    y = x.copy()
    y[over] = np.sign(x[over]) * (knee + (ceiling - knee) * np.tanh((ax[over] - knee) / (ceiling - knee)))
    return y


def write_wav(path, stem):
    data = (np.clip(stem, -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "."
    stems = [fold(layer_base()), fold(layer_drums()), fold(layer_gayageum()), fold(layer_lead())]
    # 층마다 무게를 정하고, 네 층을 다 더해도 넘치지 않게 같은 배율로 맞춘다
    weights = [2.0, 0.85, 1.7, 0.8]
    stems = [s * w for s, w in zip(stems, weights)]
    peak = np.max(np.abs(sum(stems)))
    g = 0.92 / peak
    names = ["base", "drums", "gayageum", "lead"]
    for i, (s, name) in enumerate(zip(stems, names)):
        write_wav(f"{out_dir}/battle_{i}_{name}.wav", s * g)
        print(f"battle_{i}_{name}.wav  peak {np.max(np.abs(s * g)):.2f}")
    full = sum(stems)
    write_wav(f"{out_dir}/battle_full_preview.wav", full * g)
    print(f"loop {LOOP / SR:.2f} s, {BARS} bars at {BPM} BPM")
    # 전주와 드롭은 층을 나누지 않은 한 줄. 드롭은 본곡의 뒤 16마디(가장 센 구간) 첫 8마디를 바탕으로 한다
    prelude = make_prelude()
    drop = make_drop(full[at(16 * 16): at(16 * 16) + at(DROP_BARS * 16)])
    # 드롭은 곡에서 가장 커야 한다: 전체를 줄이지 않고 터지는 순간의 꼭대기만 눌러 준다 (소프트 리미터)
    prelude = soft_limit(prelude * g)
    drop = soft_limit(drop * g * 1.15)
    write_wav(f"{out_dir}/battle_prelude.wav", prelude)
    write_wav(f"{out_dir}/battle_drop.wav", drop)
    print(f"prelude {len(prelude) / SR:.2f} s, drop {len(drop) / SR:.2f} s")
    # 미리 듣기: 전주 → 드롭 → 본곡 전체 한 바퀴
    write_wav(f"{out_dir}/battle_song_preview.wav", np.concatenate([prelude, drop, full * g]))


if __name__ == "__main__":
    main()
