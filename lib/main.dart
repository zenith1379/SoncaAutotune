import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

void main() {
  runApp(const SoncaAutotuneApp());
}

class SoncaAutotuneApp extends StatelessWidget {
  const SoncaAutotuneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Sonca Autotune',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0E7C7B),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F7F9),
        useMaterial3: true,
      ),
      home: const StudioPage(),
    );
  }
}

class StudioPage extends StatefulWidget {
  const StudioPage({super.key});

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  final _beatUrlController = TextEditingController(
    text: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
  );
  final _serverUrlController = TextEditingController(
    text: 'http://10.0.2.2:8000',
  );
  final _recorder = AudioRecorder();
  final _beatPlayer = AudioPlayer();
  final _vocalPlayer = AudioPlayer();
  final _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 10)));

  String? _beatPath;
  String? _rawVocalPath;
  String? _processedVocalPath;
  String _status = 'Download a beat to start.';
  bool _isDownloading = false;
  bool _isRecording = false;
  bool _isUploading = false;
  bool _isPlayingMix = false;
  double _downloadProgress = 0;
  double _effectMix = 0.35;
  String _selectedKey = 'C';
  String _selectedScale = 'major';

  @override
  void initState() {
    super.initState();
    _configureAudioSession();
    _beatPlayer.playerStateStream.listen(_syncPlaybackState);
    _vocalPlayer.playerStateStream.listen(_syncPlaybackState);
  }

  Future<void> _configureAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(
      const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
        avAudioSessionCategoryOptions:
            AVAudioSessionCategoryOptions.defaultToSpeaker,
        avAudioSessionMode: AVAudioSessionMode.defaultMode,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.music,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: true,
      ),
    );
  }

  void _syncPlaybackState(PlayerState _) {
    final playing = _beatPlayer.playing || _vocalPlayer.playing;
    if (playing != _isPlayingMix && mounted) {
      setState(() => _isPlayingMix = playing);
    }
  }

  Future<Directory> get _audioDirectory async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}takes');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _downloadBeat() async {
    final url = _beatUrlController.text.trim();
    if (url.isEmpty) {
      _setStatus('Paste an MP3 backing track URL first.');
      return;
    }

    setState(() {
      _isDownloading = true;
      _downloadProgress = 0;
      _status = 'Downloading beat...';
    });

    try {
      final dir = await _audioDirectory;
      final path = '${dir.path}${Platform.pathSeparator}backing_track.mp3';
      await _dio.download(
        url,
        path,
        onReceiveProgress: (received, total) {
          if (total > 0 && mounted) {
            setState(() => _downloadProgress = received / total);
          }
        },
      );
      await _beatPlayer.setFilePath(path);
      setState(() {
        _beatPath = path;
        _status = 'Beat ready. Record a vocal take.';
      });
    } catch (error) {
      _setStatus('Beat download failed: $error');
    } finally {
      if (mounted) {
        setState(() => _isDownloading = false);
      }
    }
  }

  Future<void> _startRecording() async {
    final beatPath = _beatPath;
    if (beatPath == null) {
      _setStatus('Download the beat before recording.');
      return;
    }

    final micPermission = await Permission.microphone.request();
    if (!micPermission.isGranted || !await _recorder.hasPermission()) {
      _setStatus('Microphone permission is required.');
      return;
    }

    final dir = await _audioDirectory;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final vocalPath = '${dir.path}${Platform.pathSeparator}vocal_$stamp.wav';

    try {
      await _stopMix();
      await _beatPlayer.setFilePath(beatPath);
      await _beatPlayer.seek(Duration.zero);
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: vocalPath,
      );
      unawaited(_beatPlayer.play());
      setState(() {
        _isRecording = true;
        _rawVocalPath = vocalPath;
        _processedVocalPath = null;
        _status = 'Recording vocal while beat plays...';
      });
    } catch (error) {
      _setStatus('Could not start recording: $error');
    }
  }

  Future<void> _stopRecording() async {
    try {
      final path = await _recorder.stop();
      await _beatPlayer.stop();
      setState(() {
        _isRecording = false;
        _rawVocalPath = path ?? _rawVocalPath;
        _status = 'Vocal saved. Play the synced mix or process it.';
      });
    } catch (error) {
      _setStatus('Could not stop recording: $error');
    }
  }

  Future<void> _playMix({bool processed = false}) async {
    final beatPath = _beatPath;
    final vocalPath = processed ? _processedVocalPath : _rawVocalPath;
    if (beatPath == null || vocalPath == null) {
      _setStatus('A beat and vocal take are required for playback.');
      return;
    }

    try {
      await _stopMix();
      await Future.wait([
        _beatPlayer.setFilePath(beatPath),
        _vocalPlayer.setFilePath(vocalPath),
      ]);
      await Future.wait([
        _beatPlayer.seek(Duration.zero),
        _vocalPlayer.seek(Duration.zero),
      ]);
      unawaited(_beatPlayer.play());
      unawaited(_vocalPlayer.play());
      setState(() {
        _isPlayingMix = true;
        _status = processed
            ? 'Playing beat with processed vocal.'
            : 'Playing beat with raw vocal.';
      });
    } catch (error) {
      _setStatus('Playback failed: $error');
    }
  }

  Future<void> _stopMix() async {
    await Future.wait([_beatPlayer.stop(), _vocalPlayer.stop()]);
    if (mounted) {
      setState(() => _isPlayingMix = false);
    }
  }

  Future<void> _processVocal() async {
    final rawVocalPath = _rawVocalPath;
    if (rawVocalPath == null) {
      _setStatus('Record a vocal take before processing.');
      return;
    }

    final serverUrl = _serverUrlController.text.trim().replaceAll(
      RegExp(r'/+$'),
      '',
    );
    if (serverUrl.isEmpty) {
      _setStatus('Enter the Python server URL.');
      return;
    }

    setState(() {
      _isUploading = true;
      _status = 'Uploading vocal for pitch correction and effects...';
    });

    try {
      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(
          rawVocalPath,
          filename: rawVocalPath.split(Platform.pathSeparator).last,
        ),
        'key': _selectedKey,
        'scale': _selectedScale,
        'effect_mix': _effectMix.toStringAsFixed(2),
      });
      final response = await _dio.post<List<int>>(
        '$serverUrl/process',
        data: formData,
        options: Options(responseType: ResponseType.bytes),
      );
      final dir = await _audioDirectory;
      final path = '${dir.path}${Platform.pathSeparator}processed_vocal.wav';
      await File(path).writeAsBytes(response.data ?? const []);
      setState(() {
        _processedVocalPath = path;
        _status = 'Processed vocal received. Play the processed mix.';
      });
    } catch (error) {
      _setStatus('Processing failed: $error');
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
      }
    }
  }

  void _setStatus(String value) {
    if (mounted) {
      setState(() => _status = value);
    }
  }

  @override
  void dispose() {
    _beatUrlController.dispose();
    _serverUrlController.dispose();
    _recorder.dispose();
    _beatPlayer.dispose();
    _vocalPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canRecord = _beatPath != null && !_isRecording && !_isDownloading;
    final canPlayRaw = _beatPath != null && _rawVocalPath != null;
    final canPlayProcessed = _beatPath != null && _processedVocalPath != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sonca Autotune'),
        actions: [
          IconButton(
            tooltip: _isPlayingMix ? 'Stop playback' : 'Playback idle',
            onPressed: _isPlayingMix ? _stopMix : null,
            icon: const Icon(Icons.stop_circle_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Mobile vocal studio',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            _Section(
              title: 'Beat',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _beatUrlController,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'MP3 beat URL',
                      prefixIcon: Icon(Icons.link),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _isDownloading ? null : _downloadBeat,
                    icon: const Icon(Icons.download),
                    label: Text(
                      _isDownloading ? 'Downloading' : 'Download MP3',
                    ),
                  ),
                  if (_isDownloading) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: _downloadProgress),
                  ],
                ],
              ),
            ),
            _Section(
              title: 'Record',
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: canRecord ? _startRecording : null,
                      icon: const Icon(Icons.mic),
                      label: const Text('Record'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isRecording ? _stopRecording : null,
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop'),
                    ),
                  ),
                ],
              ),
            ),
            _Section(
              title: 'Process',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _serverUrlController,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Python server URL',
                      prefixIcon: Icon(Icons.cloud_upload_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedKey,
                          decoration: const InputDecoration(
                            labelText: 'Key',
                            border: OutlineInputBorder(),
                          ),
                          items:
                              const [
                                    'C',
                                    'C#',
                                    'D',
                                    'D#',
                                    'E',
                                    'F',
                                    'F#',
                                    'G',
                                    'G#',
                                    'A',
                                    'A#',
                                    'B',
                                  ]
                                  .map(
                                    (keyName) => DropdownMenuItem(
                                      value: keyName,
                                      child: Text(keyName),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _selectedKey = value);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedScale,
                          decoration: const InputDecoration(
                            labelText: 'Scale',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'major',
                              child: Text('Major'),
                            ),
                            DropdownMenuItem(
                              value: 'minor',
                              child: Text('Minor'),
                            ),
                            DropdownMenuItem(
                              value: 'chromatic',
                              child: Text('Chromatic'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _selectedScale = value);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.tune),
                      Expanded(
                        child: Slider(
                          value: _effectMix,
                          min: 0,
                          max: 1,
                          divisions: 20,
                          label: _effectMix.toStringAsFixed(2),
                          onChanged: (value) {
                            setState(() => _effectMix = value);
                          },
                        ),
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: _isUploading || _rawVocalPath == null
                        ? null
                        : _processVocal,
                    icon: const Icon(Icons.auto_fix_high),
                    label: Text(_isUploading ? 'Processing' : 'Auto-tune + FX'),
                  ),
                ],
              ),
            ),
            _Section(
              title: 'Playback',
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: canPlayRaw ? () => _playMix() : null,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Raw mix'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: canPlayProcessed
                        ? () => _playMix(processed: true)
                        : null,
                    icon: const Icon(Icons.graphic_eq),
                    label: const Text('Processed mix'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isPlayingMix ? _stopMix : null,
                    icon: const Icon(Icons.stop),
                    label: const Text('Stop'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _status,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (_rawVocalPath != null)
              _PathLine(label: 'Raw vocal', path: _rawVocalPath!),
            if (_processedVocalPath != null)
              _PathLine(label: 'Processed vocal', path: _processedVocalPath!),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _PathLine extends StatelessWidget {
  const _PathLine({required this.label, required this.path});

  final String label;
  final String path;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        '$label: $path',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}
