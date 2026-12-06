#!/usr/bin/env python3
"""Synthesize placeholder V8 engine loops for the phase-1 sound engine.

Writes to EngineSound/Resources/Engines/v8/:
  v8_{rpm}_{on|off}.caf   seamless loops (16-bit PCM, mono, 44.1 kHz)
  pop1.caf, pop2.caf      overrun pops / afterfire
  v8.json                 the engine profile that references them

These are stand-ins. Real recordings replace them by keeping the same file
names (``{engineId}_{rpm}_{on|off}.caf``) and editing the ``loops`` list in the JSON.

Why the loops are click-free: every loop holds an integer number of engine
cycles (one cycle = two crank revolutions = 120/rpm s) and every component -
pulse train, noise, filters - is built circularly over exactly that length
(pulses wrap modulo the loop length, filtering is done in the FFT domain), so
sample L-1 flows into sample 0 exactly as any other pair of neighbours.

Usage: python3 scripts/generate_placeholder_audio.py
Requires numpy and macOS `afconvert`.
"""

import json
import os
import subprocess
import tempfile
import wave

import numpy as np

FS = 44100
ENGINE_ID = "v8"
IDLE_RPM = 800
REDLINE_RPM = 7000
# Adjacent ratio <= ~1.25 so the varispeed rate stays within ~0.8...1.25 while
# crossfading between neighbours (PRD section 4).
LOOP_RPMS = [800, 1000, 1250, 1550, 1950, 2450, 3050, 3800, 4750, 5900, 7000]
LOOP_SECONDS = 1.6
SEED = 20261206

# Cross-plane V8, firing order 1-8-4-3-6-5-7-2, cylinders 1/3/5/7 on the left
# bank. Listening mostly to one bank's tailpipe gives the uneven, loping
# "burble" (strong half-order content) a cross-plane V8 is known for.
FIRING_BANKS = "LRRLRLLR"

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "EngineSound", "Resources", "Engines", ENGINE_ID)


def circular_filter(x, gain_fn):
    """Zero-phase filter applied in the FFT domain (circular, so periodic in, periodic out)."""
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(len(x), 1.0 / FS)
    return np.fft.irfft(spec * gain_fn(freqs), n=len(x))


def periodic_noise(n, rng):
    """White noise that is exactly periodic over n samples (random phases on every bin)."""
    spec = np.exp(1j * rng.uniform(0, 2 * np.pi, n // 2 + 1))
    spec[0] = 0
    x = np.fft.irfft(spec, n=n)
    return x / np.std(x)


def resonance(f, fc, q):
    """Magnitude of a 2nd-order band-pass peak (1 at fc)."""
    f = np.maximum(f, 1e-3)
    return 1.0 / np.sqrt(1.0 + q * q * (f / fc - fc / f) ** 2)


def lowpass(f, fc, order):
    return 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * order))


def highpass(f, fc, order):
    f = np.maximum(f, 1e-3)
    return 1.0 / np.sqrt(1.0 + (fc / f) ** (2 * order))


def make_loop(rpm, on_load, rng):
    x_norm = (rpm - IDLE_RPM) / (REDLINE_RPM - IDLE_RPM)
    cycles = max(2, int(round(LOOP_SECONDS * rpm / 120.0)))
    n = int(round(cycles * 120.0 * FS / rpm))
    cycle_len = n / cycles  # samples per engine cycle (exact rational)
    interval = cycle_len / 8.0

    # --- pulse train: 8 exhaust pulses per cycle --------------------------
    t_attack = max(0.22 * interval, 0.0009 * FS)  # pulse rise (samples)
    width = int(t_attack * 7) + 2
    per_cyl_amp = 1.0 + 0.08 * rng.standard_normal(8)
    per_cyl_shift = 0.025 * rng.standard_normal(8)
    bank_amp = {"L": 1.0, "R": 0.62 if on_load else 0.7}
    pulses = np.zeros(n)
    envelope = np.zeros(n)  # smooth "combustion" envelope used to gate noise
    k = np.arange(width)
    for c in range(cycles):
        for j in range(8):
            jitter = per_cyl_shift[j] + 0.008 * rng.standard_normal()
            t0 = (c * 8 + j + jitter) * interval
            frac = t0 - np.floor(t0)
            tt = (k - frac) / t_attack
            tt = np.maximum(tt, 0.0)
            shape = tt * np.exp(1.0 - tt)  # alpha pulse, smooth attack
            amp = bank_amp[FIRING_BANKS[j]] * per_cyl_amp[j] * (1.0 + 0.07 * rng.standard_normal())
            idx = (int(np.floor(t0)) + k) % n
            pulses[idx] += amp * shape
            envelope[idx] += shape ** 2
    pulses -= pulses.mean()

    # --- exhaust tract: fixed-frequency resonances + load-dependent darkness ---
    fc = (1400 + 0.55 * rpm) if on_load else (450 + 0.14 * rpm)
    def tract(f):
        body = (
            1.0 * resonance(f, 95, 1.6)
            + 0.55 * resonance(f, 240, 2.5)
            + 0.30 * resonance(f, 620, 3.0)
            + (0.22 if on_load else 0.08) * resonance(f, 1500, 2.5)
        )
        return (0.35 + body) * lowpass(f, fc, 2) * highpass(f, 28, 2)
    body = circular_filter(pulses, tract)

    # --- exhaust rasp: noise gated by the pulses (synchronous, periodic) ---
    noise = periodic_noise(n, rng)
    env = circular_filter(envelope, lambda f: lowpass(f, 900, 1))
    env = np.maximum(env, 0)
    env /= env.max() + 1e-12
    rasp_fc = (1800 + 0.5 * rpm) if on_load else (700 + 0.15 * rpm)
    rasp = circular_filter(noise, lambda f: lowpass(f, rasp_fc, 2) * highpass(f, 200, 1)) * (0.25 + env)

    # --- intake / mechanical: 2nd crank order + broadband air at high rpm ---
    t = np.arange(n) / FS
    f_cycle = cycles * FS / n  # exact cycle frequency of this loop
    mech = np.sin(2 * np.pi * 4 * f_cycle * t + 0.3) * 0.5 + np.sin(2 * np.pi * 12 * f_cycle * t + 1.1) * 0.2
    air = circular_filter(periodic_noise(n, rng), lambda f: resonance(f, 900 + 0.3 * rpm, 1.2) * lowpass(f, 5000, 2))

    body /= np.sqrt(np.mean(body ** 2))
    rasp /= np.sqrt(np.mean(rasp ** 2))
    air /= np.sqrt(np.mean(air ** 2))
    if on_load:
        mix = body + (0.22 + 0.25 * x_norm) * rasp + 0.05 * mech + (0.03 + 0.12 * x_norm) * air
    else:
        mix = body + (0.12 + 0.1 * x_norm) * rasp + 0.03 * mech + (0.02 + 0.05 * x_norm) * air
    # Final gentle band-limit so the output stays smooth sample to sample.
    mix = circular_filter(mix, lambda f: lowpass(f, 7000, 3) * highpass(f, 25, 2))

    target_rms = (0.13 + 0.07 * x_norm) if on_load else (0.075 + 0.03 * x_norm)
    mix *= target_rms / np.sqrt(np.mean(mix ** 2))
    peak = np.max(np.abs(mix))
    if peak > 0.9:
        mix *= 0.9 / peak
    return mix


def make_pop(variant, rng):
    n = int(0.4 * FS)
    t = np.arange(n) / FS
    noise = rng.standard_normal(n)
    noise = circular_filter(noise, lambda f: lowpass(f, 2600 if variant == 1 else 3400, 2) * highpass(f, 120, 1))
    noise /= np.std(noise)
    attack = 1.0 - np.exp(-t / 0.0015)
    bang = noise * np.exp(-t / (0.022 if variant == 1 else 0.016))
    thump = np.sin(2 * np.pi * 68 * t) * np.exp(-t / 0.05)
    x = 0.8 * bang + 0.9 * thump
    if variant == 2:  # a second, smaller crackle 45 ms later
        d = int(0.045 * FS)
        x[d:] += 0.5 * bang[: n - d]
    x *= attack
    fade = int(0.03 * FS)
    x[-fade:] *= np.linspace(1.0, 0.0, fade) ** 2
    x = circular_filter(x, lambda f: lowpass(f, 7000, 3))
    x[-fade // 3:] = 0.0
    return 0.8 * x / np.max(np.abs(x))


def write_caf(path, samples):
    pcm = np.clip(np.round(samples * 32767.0), -32768, 32767).astype("<i2")
    with tempfile.TemporaryDirectory() as tmp:
        wav_path = os.path.join(tmp, "tmp.wav")
        with wave.open(wav_path, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(FS)
            w.writeframes(pcm.tobytes())
        if os.path.exists(path):
            os.remove(path)
        subprocess.run(["afconvert", "-f", "caff", "-d", "LEI16", wav_path, path], check=True)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    rng = np.random.default_rng(SEED)
    loops = []
    for rpm in LOOP_RPMS:
        for on_load in (True, False):
            name = f"{ENGINE_ID}_{rpm}_{'on' if on_load else 'off'}.caf"
            data = make_loop(rpm, on_load, rng)
            seam = abs(data[0] - data[-1])
            write_caf(os.path.join(OUT_DIR, name), data)
            loops.append({"rpm": rpm, "load": on_load, "file": name})
            print(f"{name}: {len(data)} samples, peak {np.max(np.abs(data)):.3f}, seam step {seam:.4f}")
    pops = []
    for variant in (1, 2):
        name = f"pop{variant}.caf"
        write_caf(os.path.join(OUT_DIR, name), make_pop(variant, rng))
        pops.append(name)
        print(name)

    profile = {
        "id": ENGINE_ID,
        "name": "V8",
        "cylinders": 8,
        "idleRPM": IDLE_RPM,
        "redlineRPM": REDLINE_RPM,
        "gearRatios": [3.8, 2.3, 1.6, 1.2, 1.0, 0.82],
        "finalDrive": 3.4,
        "shiftUpRPM": {"low": 2500, "high": 6500},
        "shiftDownRPM": 1300,
        "tireRadius": 0.33,
        "loops": loops,
        "popSamples": pops,
    }
    with open(os.path.join(OUT_DIR, f"{ENGINE_ID}.json"), "w") as f:
        json.dump(profile, f, indent=2)
        f.write("\n")
    print(f"wrote {ENGINE_ID}.json")


if __name__ == "__main__":
    main()
