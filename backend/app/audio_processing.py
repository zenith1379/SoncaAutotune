from __future__ import annotations

import math
from pathlib import Path

import librosa
import numpy as np
import soundfile as sf
from pedalboard import Delay, Gain, Pedalboard, Reverb

KEY_TO_SEMITONE = {
    "C": 0,
    "C#": 1,
    "DB": 1,
    "D": 2,
    "D#": 3,
    "EB": 3,
    "E": 4,
    "F": 5,
    "F#": 6,
    "GB": 6,
    "G": 7,
    "G#": 8,
    "AB": 8,
    "A": 9,
    "A#": 10,
    "BB": 10,
    "B": 11,
}

SCALES = {
    "major": (0, 2, 4, 5, 7, 9, 11),
    "minor": (0, 2, 3, 5, 7, 8, 10),
    "chromatic": tuple(range(12)),
}


def process_vocal(
    input_path: Path,
    output_path: Path,
    *,
    key: str = "C",
    scale: str = "major",
    effect_mix: float = 0.35,
) -> None:
    audio, sample_rate = librosa.load(input_path, sr=44100, mono=True)
    if audio.size == 0:
        raise ValueError("Uploaded audio is empty")

    corrected = pitch_correct(audio, sample_rate, key=key, scale=scale)
    wet = apply_effects(corrected, sample_rate, effect_mix=effect_mix)
    sf.write(output_path, wet, sample_rate, subtype="PCM_16")


def pitch_correct(
    audio: np.ndarray,
    sample_rate: int,
    *,
    key: str,
    scale: str,
    correction_strength: float = 0.85,
) -> np.ndarray:
    """Apply lightweight global pitch correction toward the nearest key tones."""

    target_classes = _target_pitch_classes(key, scale)
    frame_pitches = librosa.yin(
        audio,
        fmin=librosa.note_to_hz("C2"),
        fmax=librosa.note_to_hz("C6"),
        sr=sample_rate,
        frame_length=2048,
        hop_length=512,
    )
    voiced = frame_pitches[np.isfinite(frame_pitches) & (frame_pitches > 0)]
    if voiced.size < 8:
        return audio

    semitone_offsets = []
    for hz in voiced:
        midi = 69 + 12 * math.log2(float(hz) / 440.0)
        nearest_target = _nearest_allowed_midi(midi, target_classes)
        semitone_offsets.append(nearest_target - midi)

    median_offset = float(np.median(semitone_offsets)) * correction_strength
    median_offset = float(np.clip(median_offset, -2.0, 2.0))
    if abs(median_offset) < 0.05:
        return audio

    return librosa.effects.pitch_shift(
        y=audio,
        sr=sample_rate,
        n_steps=median_offset,
        bins_per_octave=12,
    )


def apply_effects(
    audio: np.ndarray,
    sample_rate: int,
    *,
    effect_mix: float,
) -> np.ndarray:
    mix = float(np.clip(effect_mix, 0.0, 1.0))
    board = Pedalboard(
        [
            Delay(delay_seconds=0.22, feedback=0.25, mix=mix * 0.45),
            Reverb(room_size=0.45, damping=0.35, wet_level=mix, dry_level=1.0),
            Gain(gain_db=-1.0),
        ]
    )
    processed = board(audio.astype(np.float32), sample_rate)
    return np.clip(processed, -1.0, 1.0)


def _target_pitch_classes(key: str, scale: str) -> set[int]:
    root = KEY_TO_SEMITONE.get(key.strip().upper(), 0)
    intervals = SCALES.get(scale.strip().lower(), SCALES["major"])
    return {(root + interval) % 12 for interval in intervals}


def _nearest_allowed_midi(midi: float, pitch_classes: set[int]) -> float:
    base = round(midi)
    candidates = [
        note
        for note in range(base - 12, base + 13)
        if note % 12 in pitch_classes
    ]
    return float(min(candidates, key=lambda note: abs(note - midi)))
