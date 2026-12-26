import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

void main() {
  runApp(const AgroNoyaApp());
}

class AgroNoyaApp extends StatelessWidget {
  const AgroNoyaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AgroNoya Voice',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32)),
        useMaterial3: true,
      ),
      home: const VoiceHomePage(),
    );
  }
}

class VoiceHomePage extends StatefulWidget {
  const VoiceHomePage({super.key});

  @override
  State<VoiceHomePage> createState() => _VoiceHomePageState();
}

class _VoiceHomePageState extends State<VoiceHomePage> {
  final TextEditingController _urlController = TextEditingController(
    text: 'https://trip-das-branches-retailers.trycloudflare.com',
  );
  final TextEditingController _ttsController = TextEditingController(
    text: 'مرحبا بك في تطبيق أغرونويا',
  );

  final AudioRecorder _audioRecorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();

  bool _isRecording = false;
  bool _isLoadingStt = false;
  bool _isLoadingTts = false;
  String _transcription = '';
  String _statusMessage = 'Prêt';

  @override
  void dispose() {
    _urlController.dispose();
    _ttsController.dispose();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  String get _baseUrl => _urlController.text.trim().replaceAll(RegExp(r'/$'), '');

  // --- 1. SILMA TTS (Texte -> Audio) ---
  Future<void> _speakText() async {
    final text = _ttsController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _isLoadingTts = true;
      _statusMessage = 'Génération de la voix (SILMA)...';
    });

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/tts'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'text': text}),
      );

      if (response.statusCode == 200) {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/silma_out.wav');
        await file.writeAsBytes(response.bodyBytes);

        await _audioPlayer.stop();
        await _audioPlayer.play(DeviceFileSource(file.path));

        setState(() {
          _statusMessage = 'Lecture audio en cours...';
        });
      } else {
        setState(() {
          _statusMessage = 'Erreur TTS (${response.statusCode}) : ${response.body}';
        });
      }
    } catch (e) {
      setState(() {
        _statusMessage = 'Erreur réseau TTS : $e';
      });
    } finally {
      setState(() {
        _isLoadingTts = false;
      });
    }
  }

  // --- 2. Whisper STT (Audio -> Texte) ---
  Future<void> _toggleRecording() async {
    try {
      if (_isRecording) {
        final path = await _audioRecorder.stop();
        setState(() {
          _isRecording = false;
        });

        if (path != null) {
          await _sendAudioToWhisper(path);
        }
      } else {
        if (await _audioRecorder.hasPermission()) {
          final dir = await getTemporaryDirectory();
          final filePath = '${dir.path}/recorded_audio.m4a';

          await _audioRecorder.start(
            const RecordConfig(encoder: AudioEncoder.aacLc),
            path: filePath,
          );

          setState(() {
            _isRecording = true;
            _statusMessage = 'Enregistrement en cours... Appuyez pour arrêter.';
          });
        } else {
          setState(() {
            _statusMessage = 'Permission micro refusée.';
          });
        }
      }
    } catch (e) {
      setState(() {
        _isRecording = false;
        _statusMessage = 'Erreur micro : $e';
      });
    }
  }

  Future<void> _sendAudioToWhisper(String filePath) async {
    setState(() {
      _isLoadingStt = true;
      _statusMessage = 'Transcription en cours (Whisper)...';
    });

    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$_baseUrl/api/stt'),
      );
      request.files.add(await http.MultipartFile.fromPath('file', filePath));

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        setState(() {
          _transcription = (data['text'] ?? data['transcription'] ?? data.toString()).toString();
          _statusMessage = 'Transcription terminée.';
        });
      } else {
        setState(() {
          _statusMessage = 'Erreur STT (${response.statusCode}) : ${response.body}';
        });
      }
    } catch (e) {
      setState(() {
        _statusMessage = 'Erreur réseau STT : $e';
      });
    } finally {
      setState(() {
        _isLoadingStt = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AgroNoya Voice'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Champ URL Cloudflare
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: 'URL du serveur (Cloudflare)',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.link),
              ),
            ),
            const SizedBox(height: 20),

            // Section Whisper STT
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Reconnaissance vocale (Whisper STT)',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _isLoadingStt ? null : _toggleRecording,
                      icon: Icon(_isRecording ? Icons.stop : Icons.mic),
                      label: Text(_isRecording ? 'Arrêter & Transcrire' : 'Enregistrer'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isRecording ? Colors.red : const Color(0xFF2E7D32),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                    if (_isLoadingStt) ...[
                      const SizedBox(height: 12),
                      const Center(child: CircularProgressIndicator()),
                    ],
                    if (_transcription.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _transcription,
                          textDirection: TextDirection.rtl,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Section SILMA TTS
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Synthèse vocale (SILMA TTS)',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _ttsController,
                      maxLines: 3,
                      textDirection: TextDirection.rtl,
                      decoration: const InputDecoration(
                        hintText: 'اكتب النص هنا...',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _isLoadingTts ? null : _speakText,
                      icon: const Icon(Icons.volume_up),
                      label: Text(_isLoadingTts ? 'Génération...' : 'Lire avec SILMA'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1565C0),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Barre de statut
            Text(
              'Statut : $_statusMessage',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade700),
            ),
          ],
        ),
      ),
    );
  }
}
