# Sonca Autotune

Flutter mobile vocal recorder with a Python audio-processing backend.

## Step 1: Flutter Record And Playback

The app in `lib/main.dart` can:

- download an MP3 backing track into app-local storage;
- play the beat while recording the microphone to a WAV file;
- save the raw vocal take locally;
- play a synchronized mix by starting the beat player and vocal player together;
- upload the raw vocal to the backend and save the processed WAV response.

Default test beat:

```text
https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3
```

Run the app:

```powershell
flutter pub get
flutter run
```

Android emulator backend URL:

```text
http://10.0.2.2:8000
```

Real phone backend URL:

```text
http://YOUR_COMPUTER_LAN_IP:8000
```

ngrok backend URL:

```powershell
ngrok http 8000
```

Paste the HTTPS forwarding URL into the app's Python server URL field.

## Step 2: Python Backend Effects

The FastAPI server is in `backend/app`. It accepts a vocal file at `POST /process`, applies echo and reverb with Spotify's `pedalboard`, and returns `processed_vocal.wav`.

Start the backend:

```powershell
cd backend
.\run_server.ps1
```

Manual setup:

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

Health check:

```powershell
curl http://127.0.0.1:8000/health
```

## Step 3: Server-Side Auto-Tune

`backend/app/audio_processing.py` contains a lightweight pitch-correction stage:

1. Load the vocal as mono 44.1 kHz audio.
2. Estimate vocal pitch frames with `librosa.yin`.
3. Snap the median pitch offset toward the selected key and scale.
4. Shift the vocal with `librosa.effects.pitch_shift`.
5. Add delay and reverb with `pedalboard`.

This is a practical starter module, not a commercial Auto-Tune clone. For stronger hard-tune behavior, replace `pitch_correct()` with a frame-based pitch tracker plus phase-vocoder or PSOLA resynthesis.

## Step 4: Offline Dart FFI Direction

A production offline pipeline should move DSP into a native library and call it from Flutter via Dart FFI:

1. Rewrite the pitch correction and effects in C++ using a DSP stack such as JUCE, Rubber Band Library, SoundTouch, or a custom phase-vocoder.
2. Expose a small C ABI, for example:

```cpp
extern "C" int process_vocal_file(
    const char* input_path,
    const char* output_path,
    const char* key,
    const char* scale,
    float effect_mix);
```

3. Build per platform:

- Android: CMake + Android NDK into `.so` files for `arm64-v8a` and `armeabi-v7a`.
- iOS: Xcode static or dynamic framework with bitcode-free modern settings.

4. Load from Dart:

```dart
final dylib = DynamicLibrary.open('libsonca_dsp.so');
```

5. Keep file-based processing first. Move to streaming buffers only after latency, CPU, and thermal behavior are measured on target devices.

## Notes

- Generated takes are stored in app-local documents storage under `takes/`.
- The local mix is synchronized playback, not an exported mixed-down file.
- Use headphones while recording to avoid beat bleed into the microphone.
- Windows desktop plugin builds require Windows Developer Mode because Flutter plugins use symlinks.
