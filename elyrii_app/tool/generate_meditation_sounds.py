#!/usr/bin/env python3
"""Generate pure musical zen meditation audio assets in F major.

Uses only the Python standard library and deterministic additive synthesis
(zero noise, zero hiss, zero clipping).
Output format: 44100 Hz, mono, 16-bit signed PCM WAV.
"""

from __future__ import annotations

import math
from pathlib import Path
import struct
import wave

SAMPLE_RATE = 44100

AMBIENT_DURATION_S = 30.0
INHALE_DURATION_S = 2.60
EXHALE_DURATION_S = 2.80
BELL_DURATION_S = 3.20

AMBIENT_PEAK_TARGET = 10360  # ~ -10 dBFS
CHIME_PEAK_TARGET = 14600  # ~ -7 dBFS
BELL_PEAK_TARGET = 16384  # ~ -6 dBFS
CLIP_THRESHOLD = 32700

CHIME_ATTACK_MS = 35.0
BELL_ATTACK_MS = 25.0
END_FADE_MS = 40.0


def _normalize_to_int16(samples: list[float], peak_target: int) -> list[int]:
    max_abs = max((abs(s) for s in samples), default=0.0)
    if max_abs == 0.0:
        return [0] * len(samples)
    scale = peak_target / max_abs
    result: list[int] = []
    for s in samples:
        v = int(round(s * scale))
        if v > 32767:
            v = 32767
        elif v < -32768:
            v = -32768
        result.append(v)
    return result


def _apply_end_fade(samples: list[float], fade_ms: float) -> None:
    n = len(samples)
    fade_samples = min(n, int(round(fade_ms * 0.001 * SAMPLE_RATE)))
    if fade_samples <= 1:
        if n > 0:
            samples[-1] = 0.0
        return
    cos = math.cos
    pi = math.pi
    start = n - fade_samples
    denom = float(fade_samples - 1)
    for j in range(fade_samples):
        p = j / denom
        samples[start + j] *= 0.5 * (1.0 + cos(pi * p))
    samples[0] = 0.0
    samples[-1] = 0.0


def _quantize_cycles(freq_hz: float, duration_s: float) -> int:
    return max(1, int(round(freq_hz * duration_s)))


def _generate_ambient_zen() -> list[int]:
    """Generate a 30.00 s mathematically seamless Fmaj9 harmonic drone."""
    n = int(round(AMBIENT_DURATION_S * SAMPLE_RATE))
    sin = math.sin
    two_pi = 2.0 * math.pi
    inv_n = 1.0 / n

    # Exact integer cycles over 30.0 s so phase wraps identically at sample n.
    # F2 (sub-octave), F3, C4, G4, A4, C5 -> warm Fmaj9 / open-fifth pad.
    k_f2 = _quantize_cycles(87.307, AMBIENT_DURATION_S)
    k_f3 = _quantize_cycles(174.614, AMBIENT_DURATION_S)
    k_c4 = _quantize_cycles(261.626, AMBIENT_DURATION_S)
    k_g4 = _quantize_cycles(391.995, AMBIENT_DURATION_S)
    k_a4 = _quantize_cycles(440.000, AMBIENT_DURATION_S)
    k_c5 = _quantize_cycles(523.251, AMBIENT_DURATION_S)

    # Gentle slow chorus twin on F3 (+1 cycle / 30 s = 0.0333 Hz) for organic warmth.
    k_f3_detune = k_f3 + 1

    # Angular increments per sample.
    w_f2 = two_pi * k_f2 * inv_n
    w_f3 = two_pi * k_f3 * inv_n
    w_f3_d = two_pi * k_f3_detune * inv_n
    w_f3_h2 = two_pi * (2 * k_f3) * inv_n
    w_c4 = two_pi * k_c4 * inv_n
    w_c4_h2 = two_pi * (2 * k_c4) * inv_n
    w_g4 = two_pi * k_g4 * inv_n
    w_a4 = two_pi * k_a4 * inv_n
    w_c5 = two_pi * k_c5 * inv_n

    # Slow LFOs whose periods evenly divide 30.0 s:
    # 15.0 s (2 cycles), 10.0 s (3 cycles), 7.5 s (4 cycles), 6.0 s (5 cycles).
    w_lfo_15 = two_pi * 2 * inv_n
    w_lfo_10 = two_pi * 3 * inv_n
    w_lfo_75 = two_pi * 4 * inv_n
    w_lfo_6 = two_pi * 5 * inv_n

    raw = [0.0] * n
    for i in range(n):
        lfo15 = 0.5 + 0.5 * sin(w_lfo_15 * i + 0.25)
        lfo10 = 0.5 + 0.5 * sin(w_lfo_10 * i + 1.40)
        lfo75 = 0.5 + 0.5 * sin(w_lfo_75 * i + 2.60)
        lfo6 = 0.5 + 0.5 * sin(w_lfo_6 * i + 4.10)

        a_f2 = 0.14 * (0.85 + 0.15 * lfo15)
        a_f3 = 0.34 * (0.82 + 0.18 * lfo15)
        a_f3_d = 0.10 * (0.70 + 0.30 * lfo10)
        a_c4 = 0.28 * (0.78 + 0.22 * lfo10)
        a_g4 = 0.14 * (0.55 + 0.45 * lfo75)
        a_a4 = 0.17 * (0.60 + 0.40 * lfo15)
        a_c5 = 0.075 * (0.45 + 0.55 * lfo6)

        # Gentle warmth overtones breathing slowly with the LFOs.
        warmth = 0.045 * (0.50 + 0.50 * lfo10) * sin(w_f3_h2 * i + 0.4)
        warmth += 0.025 * (0.45 + 0.55 * lfo75) * sin(w_c4_h2 * i + 1.1)

        raw[i] = (
            a_f2 * sin(w_f2 * i)
            + a_f3 * sin(w_f3 * i + 0.3)
            + a_f3_d * sin(w_f3_d * i + 1.7)
            + a_c4 * sin(w_c4 * i + 0.9)
            + a_g4 * sin(w_g4 * i + 2.1)
            + a_a4 * sin(w_a4 * i + 3.4)
            + a_c5 * sin(w_c5 * i + 0.6)
            + warmth
        )

    mean = sum(raw) * inv_n
    if mean != 0.0:
        raw = [s - mean for s in raw]

    quantized = _normalize_to_int16(raw, AMBIENT_PEAK_TARGET)

    # Rotate circularly to the cleanest zero-crossing so initial playback
    # starts quietly while preserving the exact periodic seam.
    best_k = min(
        range(n),
        key=lambda idx: (
            abs(quantized[idx]),
            abs(quantized[idx] - quantized[(idx - 1) % n]),
        ),
    )
    if best_k != 0:
        quantized = quantized[best_k:] + quantized[:best_k]

    return quantized


def _add_bowl_note(
    buffer: list[float],
    *,
    freq_hz: float,
    start_s: float,
    weight: float,
    attack_ms: float,
    tau_fundamental: float,
    tau_h2: float,
    tau_h3: float,
    h2_weight: float = 0.22,
    h3_weight: float = 0.06,
    h3_ratio: float = 2.998,
) -> None:
    sin = math.sin
    cos = math.cos
    exp = math.exp
    pi = math.pi
    two_pi = 2.0 * pi

    n = len(buffer)
    start_idx = max(0, int(round(start_s * SAMPLE_RATE)))
    attack_s = attack_ms * 0.001
    inv_sr = 1.0 / SAMPLE_RATE

    w1 = two_pi * freq_hz
    w2 = two_pi * (2.0 * freq_hz)
    w3 = two_pi * (h3_ratio * freq_hz)

    inv_tau1 = 1.0 / tau_fundamental
    inv_tau2 = 1.0 / tau_h2
    inv_tau3 = 1.0 / tau_h3

    for i in range(start_idx, n):
        dt = (i - start_idx) * inv_sr
        if dt < attack_s:
            attack = 0.5 * (1.0 - cos(pi * (dt / attack_s)))
        else:
            attack = 1.0

        val = (
            exp(-dt * inv_tau1) * sin(w1 * dt)
            + h2_weight * exp(-dt * inv_tau2) * sin(w2 * dt)
            + h3_weight * exp(-dt * inv_tau3) * sin(w3 * dt)
        )
        buffer[i] += weight * attack * val


def _generate_chime_inhale() -> list[int]:
    """Generate a 2.60 s warm rising two-note harmonic bowl chime (F4 -> A4)."""
    n = int(round(INHALE_DURATION_S * SAMPLE_RATE))
    raw = [0.0] * n

    # F4 softly blooming at t=0.00 s, followed by A4 blooming gently at t=0.22 s.
    _add_bowl_note(
        raw,
        freq_hz=349.23,
        start_s=0.00,
        weight=0.88,
        attack_ms=CHIME_ATTACK_MS,
        tau_fundamental=0.78,
        tau_h2=0.42,
        tau_h3=0.20,
    )
    _add_bowl_note(
        raw,
        freq_hz=440.00,
        start_s=0.22,
        weight=1.00,
        attack_ms=CHIME_ATTACK_MS,
        tau_fundamental=0.82,
        tau_h2=0.45,
        tau_h3=0.22,
    )

    _apply_end_fade(raw, END_FADE_MS)
    return _normalize_to_int16(raw, CHIME_PEAK_TARGET)


def _generate_chime_exhale() -> list[int]:
    """Generate a 2.80 s warm resolving descending bowl chime (A4 -> F4 + C4)."""
    n = int(round(EXHALE_DURATION_S * SAMPLE_RATE))
    raw = [0.0] * n

    # A4 at t=0.00 s resolving to F4 at t=0.24 s with soft warm C4 underneath.
    _add_bowl_note(
        raw,
        freq_hz=440.00,
        start_s=0.00,
        weight=0.82,
        attack_ms=CHIME_ATTACK_MS,
        tau_fundamental=0.80,
        tau_h2=0.42,
        tau_h3=0.20,
    )
    _add_bowl_note(
        raw,
        freq_hz=349.23,
        start_s=0.24,
        weight=1.00,
        attack_ms=CHIME_ATTACK_MS,
        tau_fundamental=0.95,
        tau_h2=0.50,
        tau_h3=0.24,
    )
    _add_bowl_note(
        raw,
        freq_hz=261.63,
        start_s=0.24,
        weight=0.38,
        attack_ms=CHIME_ATTACK_MS + 10.0,
        tau_fundamental=1.05,
        tau_h2=0.50,
        tau_h3=0.20,
        h2_weight=0.16,
        h3_weight=0.03,
    )

    _apply_end_fade(raw, END_FADE_MS)
    return _normalize_to_int16(raw, CHIME_PEAK_TARGET)


def _generate_bell() -> list[int]:
    """Generate a 3.20 s Tibetan singing bowl in F major."""
    n = int(round(BELL_DURATION_S * SAMPLE_RATE))
    sin = math.sin
    cos = math.cos
    exp = math.exp
    pi = math.pi
    two_pi = 2.0 * pi
    inv_sr = 1.0 / SAMPLE_RATE
    attack_s = BELL_ATTACK_MS * 0.001

    f4 = 349.23
    f4_beat = 350.60
    c5 = 523.25
    rim = 2.756 * f4
    h2 = 2.0 * f4

    w_f4 = two_pi * f4
    w_beat = two_pi * f4_beat
    w_c5 = two_pi * c5
    w_rim = two_pi * rim
    w_h2 = two_pi * h2

    raw = [0.0] * n
    for i in range(n):
        t = i * inv_sr
        if t < attack_s:
            attack = 0.5 * (1.0 - cos(pi * (t / attack_s)))
        else:
            attack = 1.0

        raw[i] = attack * (
            1.00 * exp(-t / 1.18) * sin(w_f4 * t)
            + 0.55 * exp(-t / 1.12) * sin(w_beat * t)
            + 0.24 * exp(-t / 0.72) * sin(w_c5 * t)
            + 0.14 * exp(-t / 0.28) * sin(w_rim * t)
            + 0.09 * exp(-t / 0.50) * sin(w_h2 * t)
        )

    _apply_end_fade(raw, END_FADE_MS)
    return _normalize_to_int16(raw, BELL_PEAK_TARGET)


def _write_wav(path: Path, samples: list[int]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(struct.pack(f"<{len(samples)}h", *samples))


def _verify_wav(
    path: Path,
    *,
    expected_duration_s: float,
    check_loop: bool = False,
) -> None:
    with wave.open(str(path), "rb") as wf:
        assert wf.getnchannels() == 1, f"{path.name}: expected mono"
        assert wf.getsampwidth() == 2, f"{path.name}: expected 16-bit PCM"
        sr = wf.getframerate()
        assert sr == SAMPLE_RATE, f"{path.name}: expected {SAMPLE_RATE} Hz, got {sr}"
        n_frames = wf.getnframes()
        raw = wf.readframes(n_frames)

    samples = struct.unpack(f"<{n_frames}h", raw)
    duration = n_frames / sr
    peak = max(abs(s) for s in samples)
    clipped = sum(1 for s in samples if abs(s) >= CLIP_THRESHOLD)
    first_sample = samples[0]
    last_sample = samples[-1]

    assert abs(duration - expected_duration_s) < 1e-3, (
        f"{path.name}: expected {expected_duration_s:.2f}s, got {duration:.4f}s"
    )
    assert clipped == 0, f"{path.name}: clipped={clipped}"

    if check_loop:
        seam_jump = abs(first_sample - last_sample)
        print(
            f"{path.name:18s} sr={sr} duration={duration:5.2f}s peak={peak:5d} "
            f"clipped={clipped} first={first_sample:6d} last={last_sample:6d} "
            f"seam_jump={seam_jump}"
        )
        assert abs(first_sample) < 50, (
            f"{path.name}: |first_sample|={abs(first_sample)} >= 50"
        )
        assert seam_jump < 50, f"{path.name}: seam_jump={seam_jump} >= 50"
    else:
        print(
            f"{path.name:18s} sr={sr} duration={duration:5.2f}s peak={peak:5d} "
            f"clipped={clipped} first={first_sample:6d} last={last_sample:6d}"
        )
        assert first_sample == 0 and last_sample == 0, (
            f"{path.name}: non-zero boundary ({first_sample}, {last_sample})"
        )


def main() -> None:
    out_dir = Path(__file__).resolve().parent.parent / "assets" / "sounds"

    ambient_path = out_dir / "ambient_zen.wav"
    _write_wav(ambient_path, _generate_ambient_zen())
    _verify_wav(ambient_path, expected_duration_s=AMBIENT_DURATION_S, check_loop=True)

    inhale_path = out_dir / "chime_inhale.wav"
    _write_wav(inhale_path, _generate_chime_inhale())
    _verify_wav(inhale_path, expected_duration_s=INHALE_DURATION_S)

    exhale_path = out_dir / "chime_exhale.wav"
    _write_wav(exhale_path, _generate_chime_exhale())
    _verify_wav(exhale_path, expected_duration_s=EXHALE_DURATION_S)

    bell_path = out_dir / "bell.wav"
    _write_wav(bell_path, _generate_bell())
    _verify_wav(bell_path, expected_duration_s=BELL_DURATION_S)


if __name__ == "__main__":
    main()
