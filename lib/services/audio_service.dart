import 'dart:io';
import 'dart:async';
import 'dart:typed_data';
import 'package:sound_stream/sound_stream.dart';

class AudioService {
  Socket? _socket;
  final RecorderStream _recorder = RecorderStream();
  StreamSubscription? _audioSubscription;
  bool _isRecording = false;

  bool get isConnected => _socket != null;
  bool get isRecording => _isRecording;

  Future<void> initialize() async {
    await _recorder.initialize();
  }

  Future<void> connect(String host, int port) async {
    if (isConnected) return;

    try {
      print('Audio: Connecting to $host:$port...');
      _socket = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
      print('Audio: Connected');
    } catch (e) {
      print('Audio Connection Failed: $e');
      rethrow;
    }
  }

  Future<void> startStreaming() async {
    if (_isRecording || _socket == null) return;

    try {
      _audioSubscription = _recorder.audioStream.listen((data) {
        if (_socket != null) {
          try {
            _socket!.add(data);
          } catch (e) {
            print("Error sending audio data: $e");
            stopStreaming();
          }
        }
      });

      await _recorder.start();
      _isRecording = true;
      print("Audio Streaming Started");
    } catch (e) {
      print("Failed to start audio stream: $e");
    }
  }

  Future<void> stopStreaming() async {
    if (!_isRecording) return;

    await _recorder.stop();
    _audioSubscription?.cancel();
    _audioSubscription = null;
    _isRecording = false;
    print("Audio Streaming Stopped");
  }

  void disconnect() {
    stopStreaming();
    _socket?.destroy();
    _socket = null;
    print('Audio Disconnected');
  }

  void dispose() {
    disconnect();
  }
}
