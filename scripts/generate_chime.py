#!/usr/bin/env python3
"""
Generates a gentle, original, warm 3-note chime (~2.6s) owned by Waqtu
and converts it to Core Audio Format (.caf, IMA4) suitable for both in-app
playback and macOS UNNotificationSound (< 30s limit).
"""
import math
import os
import struct
import subprocess
import tempfile
import wave

SAMPLE_RATE = 44100
DURATION = 2.6

# Gentle warm triad (D5, A5, D6) with soft harmonic overtones & smooth decay
NOTES = [
    (0.00, 587.33, 0.34, 1.8),  # D5
    (0.24, 880.00, 0.28, 1.8),  # A5
    (0.50, 1174.66, 0.22, 2.0), # D6
]


def synthesize() -> bytes:
    total_samples = int(SAMPLE_RATE * DURATION)
    frames = bytearray(total_samples * 2)

    for i in range(total_samples):
        t = i / SAMPLE_RATE
        sample = 0.0
        for start, freq, amp, decay in NOTES:
            dt = t - start
            if dt < 0.0:
                continue
            # Soft 12ms attack to avoid any click, then exponential bell decay
            attack = min(1.0, dt / 0.012)
            env = attack * math.exp(-dt * (3.6 / decay))
            # Fundamental + gentle 2nd & 3rd partials for warm bell timber
            tone = (
                0.76 * math.sin(2.0 * math.pi * freq * dt)
                + 0.18 * math.sin(2.0 * math.pi * (freq * 2.0) * dt) * math.exp(-dt * 2.5)
                + 0.06 * math.sin(2.0 * math.pi * (freq * 3.0) * dt) * math.exp(-dt * 4.5)
            )
            sample += amp * env * tone

        # Gentle fade-out over the last 120ms
        tail = DURATION - t
        if tail < 0.12:
            sample *= max(0.0, tail / 0.12)

        clamped = max(-0.95, min(0.95, sample))
        struct.pack_into("<h", frames, i * 2, int(clamped * 32767))

    return bytes(frames)


def main() -> None:
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_path = os.path.join(repo_root, "Waqtu", "Resources", "chime.caf")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)

    pcm = synthesize()
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        wav_path = tmp.name

    try:
        with wave.open(wav_path, "wb") as wf:
            wf.setnchannels(1)
            wf.setsampwidth(2)
            wf.setframerate(SAMPLE_RATE)
            wf.writeframes(pcm)

        subprocess.run(
            ["afconvert", wav_path, out_path, "-d", "ima4", "-f", "caff"],
            check=True,
        )
        size_kb = os.path.getsize(out_path) / 1024.0
        print(f"Generated {out_path} ({size_kb:.1f} KB, {DURATION:.1f}s)")
    finally:
        if os.path.exists(wav_path):
            os.remove(wav_path)


if __name__ == "__main__":
    main()
