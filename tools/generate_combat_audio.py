#!/usr/bin/env python3
"""Generate crisp, realistic, low-footprint PCM WAV audio assets for Tabletop Siege.

Pure Python stdlib (zero external dependencies). Writes 22.05 kHz mono 16-bit WAVs into:
  assets/audio/weapons/   unique fire/reload/empty/switch sounds for Pistol, SMG, Shotgun, Sniper
  assets/audio/enemy/     unique enemy fire (drone/tank/carrier), death, tank rumble loop, impact
  assets/audio/sfx/       player hurt/death, footsteps, wave start, headshot ping, ambient bed loop
"""

from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path
from typing import List, Sequence

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "audio"
SR = 22050


def _clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def _write_wav(path: Path, samples: Sequence[float], norm: float = 0.92) -> None:
    peak = max((abs(s) for s in samples), default=1.0)
    scale = norm / max(peak, 1e-6)
    pcm = struct.pack(
        f"<{len(samples)}h",
        *[int(_clamp(s * scale * 32767.0, -32767, 32767)) for s in samples],
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm)


def _click(out: List[float], start_s: float, dur_s: float, freq: float, amp: float, seed: int) -> None:
    rng = random.Random(seed)
    s0 = int(start_s * SR)
    n = int(dur_s * SR)
    for i in range(n):
        idx = s0 + i
        if 0 <= idx < len(out):
            t = i / SR
            env = math.exp(-t * (6.0 / max(dur_s, 0.01)))
            tone = math.sin(2.0 * math.pi * freq * t) * 0.55
            noise = rng.uniform(-1.0, 1.0) * 0.45
            out[idx] += (tone + noise) * env * amp


# ---------- WEAPONS ----------

def gen_pistol_fire() -> List[float]:
    dur = 0.19
    n = int(SR * dur)
    rng = random.Random(101)
    out: List[float] = []
    lp = hp = prev = phase = 0.0
    for i in range(n):
        t = i / SR
        w = rng.uniform(-1.0, 1.0)
        hp = w - prev + 0.30 * hp
        prev = w
        crack = hp * math.exp(-t * 150.0) * 1.05
        lp += 0.28 * (w - lp)
        bark = math.tanh(lp * 2.6) * math.exp(-t * 34.0) * 0.85
        freq = 95.0 + 210.0 * math.exp(-t * 58.0)
        phase += 2.0 * math.pi * freq / SR
        thump = math.sin(phase) * math.exp(-t * 32.0) * 0.72
        slide = 0.0
        if 0.036 <= t <= 0.068:
            st = t - 0.036
            slide = (math.sin(2 * math.pi * 2900 * st) * 0.22 + w * 0.16) * math.exp(-st * 170.0)
        out.append(math.tanh((crack + bark + thump + slide) * 1.25))
    return out


def gen_smg_fire() -> List[float]:
    dur = 0.11
    n = int(SR * dur)
    rng = random.Random(202)
    out: List[float] = []
    lp = hp = prev = phase = 0.0
    for i in range(n):
        t = i / SR
        w = rng.uniform(-1.0, 1.0)
        hp = w - prev + 0.22 * hp
        prev = w
        snap = hp * math.exp(-t * 190.0) * 1.0
        lp += 0.42 * (w - lp)
        pop = math.tanh(lp * 3.0) * math.exp(-t * 52.0) * 0.85
        freq = 135.0 + 280.0 * math.exp(-t * 80.0)
        phase += 2.0 * math.pi * freq / SR
        punch = math.sin(phase) * math.exp(-t * 48.0) * 0.55
        bolt = 0.18 * math.sin(2 * math.pi * 3400 * t) * math.exp(-t * 95.0)
        out.append(math.tanh((snap + pop + punch + bolt) * 1.3))
    return out


def gen_shotgun_fire() -> List[float]:
    dur = 0.38
    n = int(SR * dur)
    rng = random.Random(303)
    out: List[float] = []
    lp = lp2 = hp = prev = phase = 0.0
    for i in range(n):
        t = i / SR
        w = rng.uniform(-1.0, 1.0)
        hp = w - prev + 0.38 * hp
        prev = w
        crack = hp * math.exp(-t * 95.0) * 1.2
        lp += 0.18 * (w - lp)
        lp2 += 0.06 * (lp - lp2)
        boom = math.tanh((lp * 2.2 + lp2 * 2.8)) * math.exp(-t * 12.0) * 1.1
        freq = 40.0 + 185.0 * math.exp(-t * 28.0)
        phase += 2.0 * math.pi * freq / SR
        chest = math.sin(phase) * math.exp(-t * 14.0) * 1.0
        tail = 0.0
        if t > 0.08:
            tt = t - 0.08
            tail = lp2 * math.exp(-tt * 9.0) * 0.35
        out.append(math.tanh((crack + boom + chest + tail) * 1.25))
    return out


def gen_sniper_fire() -> List[float]:
    dur = 0.52
    n = int(SR * dur)
    rng = random.Random(404)
    out: List[float] = []
    lp = hp = prev = phase = whip_phase = 0.0
    for i in range(n):
        t = i / SR
        w = rng.uniform(-1.0, 1.0)
        hp = w - prev + 0.45 * hp
        prev = w
        crack = hp * math.exp(-t * 130.0) * 1.35
        lp += (0.34 if t < 0.04 else 0.09) * (w - lp)
        thunder = math.tanh(lp * 3.0) * math.exp(-t * 9.0) * 0.95
        freq = 36.0 + 260.0 * math.exp(-t * 32.0)
        phase += 2.0 * math.pi * freq / SR
        sub = math.sin(phase) * math.exp(-t * 11.0) * 0.95
        # Supersonic whip / harmonic ring tail
        whip_f = 1800.0 * math.exp(-t * 18.0) + 420.0
        whip_phase += 2.0 * math.pi * whip_f / SR
        whip = math.sin(whip_phase) * math.exp(-t * 14.0) * 0.25
        echo = 0.0
        if t > 0.14:
            et = t - 0.14
            echo = lp * math.exp(-et * 7.5) * 0.38
        out.append(math.tanh((crack + thunder + sub + whip + echo) * 1.2))
    return out


def gen_pistol_reload() -> List[float]:
    out = [0.0] * int(SR * 0.44)
    _click(out, 0.02, 0.06, 1650, 0.65, 11)   # mag release
    _click(out, 0.14, 0.07, 920, 0.72, 12)    # mag seat
    _click(out, 0.28, 0.06, 2200, 0.85, 13)   # slide pull
    _click(out, 0.35, 0.06, 1800, 0.95, 14)   # slide snap forward
    return out


def gen_smg_reload() -> List[float]:
    out = [0.0] * int(SR * 0.48)
    _click(out, 0.01, 0.05, 1900, 0.6, 21)    # mag out
    _click(out, 0.12, 0.06, 1150, 0.78, 22)   # mag in
    _click(out, 0.24, 0.07, 2600, 0.72, 23)   # bolt pull back
    _click(out, 0.34, 0.09, 2050, 1.0, 24)    # HK slap!
    return out


def gen_shotgun_reload() -> List[float]:
    out = [0.0] * int(SR * 0.58)
    _click(out, 0.02, 0.07, 680, 0.75, 31)    # shell feed
    _click(out, 0.18, 0.08, 760, 0.78, 32)    # shell lock
    _click(out, 0.33, 0.09, 1320, 0.92, 33)   # pump back (chk-)
    _click(out, 0.44, 0.10, 980, 1.0, 34)     # pump forward (-chk!)
    return out


def gen_sniper_reload() -> List[float]:
    out = [0.0] * int(SR * 0.64)
    _click(out, 0.02, 0.08, 1520, 0.75, 41)   # bolt lift
    _click(out, 0.13, 0.10, 920, 0.85, 42)    # bolt back
    _click(out, 0.28, 0.09, 640, 0.85, 43)    # heavy mag seat
    _click(out, 0.42, 0.10, 1120, 0.95, 44)   # bolt forward
    _click(out, 0.53, 0.08, 2100, 0.9, 45)    # lock click
    return out


def gen_empty_click() -> List[float]:
    out = [0.0] * int(SR * 0.08)
    _click(out, 0.005, 0.03, 3100, 0.95, 51)
    _click(out, 0.025, 0.025, 1950, 0.55, 52)
    return out


def gen_weapon_switch() -> List[float]:
    out = [0.0] * int(SR * 0.12)
    _click(out, 0.01, 0.04, 1450, 0.65, 61)
    _click(out, 0.055, 0.05, 2500, 0.85, 62)
    return out


# ---------- ENEMY & COMBAT ----------

def gen_enemy_fire_drone() -> List[float]:
    dur = 0.16
    n = int(SR * dur)
    phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        freq = 1650.0 * math.exp(-t * 19.0) + 260.0
        phase += 2.0 * math.pi * freq / SR
        env = min(1.0, t / 0.004) * math.exp(-t * 18.0)
        sq = 1.0 if math.sin(phase) >= 0 else -1.0
        out.append((sq * 0.4 + math.sin(phase) * 0.6) * env)
    return out


def gen_enemy_fire_tank() -> List[float]:
    dur = 0.30
    n = int(SR * dur)
    rng = random.Random(501)
    phase = 0.0
    lp = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        freq = 54.0 + 260.0 * math.exp(-t * 22.0)
        phase += 2.0 * math.pi * freq / SR
        lp += 0.16 * (rng.uniform(-1.0, 1.0) - lp)
        env = min(1.0, t / 0.006) * math.exp(-t * 9.5)
        out.append(math.tanh((math.sin(phase) * 1.1 + lp * 1.3) * 1.2) * env)
    return out


def gen_enemy_fire_carrier() -> List[float]:
    dur = 0.46
    n = int(SR * dur)
    rng = random.Random(502)
    phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        if t < 0.16:
            f = 180.0 + (t / 0.16) * 520.0
            env = (t / 0.16) * 0.65
        else:
            bt = t - 0.16
            f = 65.0 + 420.0 * math.exp(-bt * 12.0)
            env = math.exp(-bt * 6.5)
        phase += 2.0 * math.pi * f / SR
        grit = rng.uniform(-1.0, 1.0) * (0.28 if t >= 0.16 else 0.05)
        out.append(math.tanh((math.sin(phase) * 0.8 + math.sin(phase * 0.5) * 0.5 + grit) * 1.2) * env)
    return out


def gen_enemy_death() -> List[float]:
    dur = 0.40
    n = int(SR * dur)
    rng = random.Random(503)
    lp = phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        lp += 0.14 * (rng.uniform(-1.0, 1.0) - lp)
        boom = lp * math.exp(-t * 8.0) * 1.1
        f = 420.0 * math.exp(-t * 6.5) + 42.0
        phase += 2.0 * math.pi * f / SR
        down = math.sin(phase) * math.exp(-t * 7.0) * 0.72
        crunch = math.sin(2.0 * math.pi * 1420 * t) * math.exp(-t * 45.0) * 0.35
        out.append(math.tanh((boom + down + crunch) * 1.2))
    return out


def gen_tank_rumble() -> List[float]:
    dur = 1.6
    n = int(SR * dur)
    rng = random.Random(504)
    lp = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        chug = 0.65 + 0.35 * math.sin(2.0 * math.pi * (8.0 / dur) * t)
        hum = (
            math.sin(2.0 * math.pi * (55.0 * dur / dur) * t) * 0.55
            + math.sin(2.0 * math.pi * (82.5 * dur / dur) * t) * 0.30
            + math.sin(2.0 * math.pi * (110.0 * dur / dur) * t) * 0.15
        )
        lp += 0.04 * (rng.uniform(-1.0, 1.0) - lp)
        out.append((hum + lp * 0.45) * chug)
    return out


def gen_bullet_impact() -> List[float]:
    dur = 0.14
    n = int(SR * dur)
    rng = random.Random(505)
    out: List[float] = []
    for i in range(n):
        t = i / SR
        ping = math.sin(2.0 * math.pi * (2850.0 - 1100.0 * t * 6.0) * t) * math.exp(-t * 36.0)
        spark = rng.uniform(-1.0, 1.0) * math.exp(-t * 55.0) * 0.6
        thud = math.sin(2.0 * math.pi * 160.0 * t) * math.exp(-t * 40.0) * 0.5
        out.append(ping * 0.42 + spark + thud)
    return out


# ---------- PLAYER / SFX / AMBIENCE ----------

def gen_player_hurt() -> List[float]:
    dur = 0.22
    n = int(SR * dur)
    rng = random.Random(601)
    phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        f = 75.0 + 180.0 * math.exp(-t * 30.0)
        phase += 2.0 * math.pi * f / SR
        thud = math.sin(phase) * math.exp(-t * 18.0) * 0.95
        gasp = rng.uniform(-1.0, 1.0) * math.sin(math.pi * min(1.0, t / 0.16)) * math.exp(-t * 14.0) * 0.38
        out.append(math.tanh((thud + gasp) * 1.25))
    return out


def gen_player_death() -> List[float]:
    dur = 0.56
    n = int(SR * dur)
    rng = random.Random(602)
    lp = phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        lp += 0.08 * (rng.uniform(-1.0, 1.0) - lp)
        f = 220.0 * math.exp(-t * 3.8) + 38.0
        phase += 2.0 * math.pi * f / SR
        drop = math.sin(phase) * math.exp(-t * 3.2) * 0.85
        sub_boom = lp * math.exp(-t * 6.5) * 0.65
        alarm = math.sin(2.0 * math.pi * 620.0 * t) * math.exp(-t * 9.0) * 0.22
        out.append(math.tanh((drop + sub_boom + alarm) * 1.15))
    return out


def gen_footstep(seed: int, base_freq: float) -> List[float]:
    dur = 0.10
    n = int(SR * dur)
    rng = random.Random(seed)
    lp = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        lp += 0.18 * (rng.uniform(-1.0, 1.0) - lp)
        scuff = lp * math.exp(-t * 36.0) * 0.72
        heel = math.sin(2.0 * math.pi * base_freq * t) * math.exp(-t * 50.0) * 0.65
        out.append(scuff + heel)
    return out


def gen_wave_start() -> List[float]:
    dur = 0.46
    n = int(SR * dur)
    out: List[float] = []
    for i in range(n):
        t = i / SR
        env = min(1.0, t / 0.025) * math.exp(-t * 4.2)
        f = 293.66 if t < 0.20 else 440.0
        sig = (
            math.sin(2.0 * math.pi * f * t) * 0.55
            + math.sin(2.0 * math.pi * (f * 1.5) * t) * 0.25
            + math.sin(2.0 * math.pi * (f * 0.5) * t) * 0.25
        )
        out.append(sig * env)
    return out


def gen_headshot_ping() -> List[float]:
    dur = 0.18
    n = int(SR * dur)
    out: List[float] = []
    for i in range(n):
        t = i / SR
        dink = (
            math.sin(2.0 * math.pi * 2680.0 * t) * 0.55
            + math.sin(2.0 * math.pi * 4020.0 * t) * 0.35
            + math.sin(2.0 * math.pi * 1340.0 * t) * 0.25
        ) * math.exp(-t * 26.0)
        out.append(dink)
    return out


def gen_ambient_bed() -> List[float]:
    """Subtle 4.0s seamless tactical sci-fi room/arena ambience loop."""
    dur = 4.0
    n = int(SR * dur)
    rng = random.Random(700)
    lp = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / SR
        # Use exact harmonic multiples of 1/dur (0.25 Hz) so the loop clicks zero times.
        lfo = 0.72 + 0.28 * math.sin(2.0 * math.pi * 0.25 * t)
        pad = (
            math.sin(2.0 * math.pi * 55.0 * t) * 0.34
            + math.sin(2.0 * math.pi * 82.5 * t) * 0.18
            + math.sin(2.0 * math.pi * 110.0 * t) * 0.09
            + math.sin(2.0 * math.pi * 165.0 * t) * 0.05
        )
        pulse = 0.85 + 0.15 * math.sin(2.0 * math.pi * 1.0 * t)
        lp += 0.02 * (rng.uniform(-1.0, 1.0) - lp)
        air = lp * 0.22
        out.append((pad * lfo + air) * pulse)
    return out


def main() -> None:
    files = {
        OUT / "weapons" / "pistol_fire.wav": (gen_pistol_fire(), 0.92),
        OUT / "weapons" / "smg_fire.wav": (gen_smg_fire(), 0.90),
        OUT / "weapons" / "shotgun_fire.wav": (gen_shotgun_fire(), 0.95),
        OUT / "weapons" / "sniper_fire.wav": (gen_sniper_fire(), 0.95),
        OUT / "weapons" / "pistol_reload.wav": (gen_pistol_reload(), 0.85),
        OUT / "weapons" / "smg_reload.wav": (gen_smg_reload(), 0.85),
        OUT / "weapons" / "shotgun_reload.wav": (gen_shotgun_reload(), 0.88),
        OUT / "weapons" / "sniper_reload.wav": (gen_sniper_reload(), 0.88),
        OUT / "weapons" / "empty_click.wav": (gen_empty_click(), 0.82),
        OUT / "weapons" / "weapon_switch.wav": (gen_weapon_switch(), 0.78),
        OUT / "enemy" / "enemy_fire_drone.wav": (gen_enemy_fire_drone(), 0.80),
        OUT / "enemy" / "enemy_fire_tank.wav": (gen_enemy_fire_tank(), 0.90),
        OUT / "enemy" / "enemy_fire_carrier.wav": (gen_enemy_fire_carrier(), 0.92),
        OUT / "enemy" / "enemy_death.wav": (gen_enemy_death(), 0.92),
        OUT / "enemy" / "tank_rumble.wav": (gen_tank_rumble(), 0.42),
        OUT / "enemy" / "bullet_impact.wav": (gen_bullet_impact(), 0.82),
        OUT / "sfx" / "player_hurt.wav": (gen_player_hurt(), 0.88),
        OUT / "sfx" / "player_death.wav": (gen_player_death(), 0.90),
        OUT / "sfx" / "footstep_1.wav": (gen_footstep(711, 118.0), 0.65),
        OUT / "sfx" / "footstep_2.wav": (gen_footstep(712, 98.0), 0.65),
        OUT / "sfx" / "wave_start.wav": (gen_wave_start(), 0.84),
        OUT / "sfx" / "headshot_ping.wav": (gen_headshot_ping(), 0.86),
        OUT / "sfx" / "ambient_bed.wav": (gen_ambient_bed(), 0.34),
    }
    total = 0
    for path, (samples, norm) in files.items():
        _write_wav(path, samples, norm=norm)
        sz = path.stat().st_size
        total += sz
        print(f"wrote {path.relative_to(ROOT)} ({len(samples)/SR:.2f}s, {sz} B)")
    print(f"TOTAL new audio: {len(files)} files, {total/1024:.1f} KB")


if __name__ == "__main__":
    main()
