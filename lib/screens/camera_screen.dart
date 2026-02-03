import 'package:flutter/material.dart';
import 'dart:typed_data';
import '../services/video_service.dart';
import '../services/audio_service.dart';
import 'package:provider/provider.dart';
import '../providers/tcp_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:gal/gal.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  final VideoService _videoService = VideoService();
  final AudioService _audioService = AudioService();
  bool _isConnected = false;
  bool _isTalking = false;
  Uint8List? _lastFrame;
  
  // We'll trust the user to manually connect for now, 
  // or auto-connect if we have the IP from settings.
  final TextEditingController _ipController = TextEditingController(text: '192.168.1.100');

  @override
  void initState() {
    super.initState();
    _audioService.initialize();
  }

  Future<void> _connect() async {
    try {
      final ip = _ipController.text;
      await _videoService.connect(ip, 5001);
      // Try connecting audio too, but don't fail if it fails (maybe Pi side not ready?)
      try {
        await _audioService.connect(ip, 5002);
      } catch (e) {
        print("Audio connect warning: $e");
      }
      setState(() {
        _isConnected = true;
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Video Connection Failed: $e')),
      );
    }
  }

  void _disconnect() {
    _videoService.disconnect();
    _audioService.disconnect();
    setState(() {
      _isConnected = false;
    });
  }

  Future<void> _takeScreenshot() async {
    if (_lastFrame == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No video feed to capture!')),
      );
      return;
    }

    try {
      // Gal.putImageBytes expects bytes. Name is optional (timestamp by default).
      // We can specify album too if we want.
      await Gal.putImageBytes(_lastFrame!);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Screenshot saved to Gallery!')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error saving: $e')),
      );
    }
  }

  @override
  void dispose() {
    _videoService.dispose();
    _audioService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text("Live Pi Camera"),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: Colors.black45,
              borderRadius: BorderRadius.circular(12),
            ),
            child: IconButton(
              icon: const Icon(Icons.camera_alt, color: Colors.white),
              tooltip: "Take Screenshot",
              onPressed: _isConnected ? _takeScreenshot : null,
            ),
          ),
        ],
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
      ),
      body: Stack(
        children: [
          // Background / Video Feed
          Container(
            color: Colors.black,
            child: Center(
              child: StreamBuilder<Uint8List>(
                stream: _videoService.frameStream,
                builder: (context, snapshot) {
                  if (!snapshot.hasData || !_isConnected) {
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.videocam_off_outlined, size: 64, color: Colors.white.withOpacity(0.5)),
                        const SizedBox(height: 16),
                        Text(
                          "Camera is offline",
                          style: TextStyle(color: Colors.white.withOpacity(0.5)),
                        ),
                      ],
                    );
                  }
                  
                  // Capture the latest frame for screenshot
                  _lastFrame = snapshot.data;

                  // Gapless playback to reduce flicker
                  return Image.memory(
                    snapshot.data!,
                    gaplessPlayback: true,
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                  );
                },
              ),
            ),
          ),

          // Controls Overlay
          SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Top Connection Bar (Collapsible/Overlay)
                 Padding(
                  padding: const EdgeInsets.only(top: 60, left: 16, right: 16), // Below AppBar
                  child: Card(
                    color: Colors.black.withOpacity(0.6),
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _ipController,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                labelText: 'Pi IP Address',
                                labelStyle: TextStyle(color: Colors.grey.shade400),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: _isConnected ? _disconnect : _connect,
                            icon: Icon(_isConnected ? Icons.stop : Icons.play_arrow),
                            label: Text(_isConnected ? "Stop" : "Stream"),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _isConnected ? Colors.red.shade400 : theme.colorScheme.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            ),
                          )
                        ],
                      ),
                    ),
                  ),
                ),

                // Bottom Controls (PTT)
                if (_isConnected)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 32.0),
                    child: Listener(
                      onPointerDown: (_) async {
                        var status = await Permission.microphone.request();
                        if (status.isGranted) {
                          setState(() => _isTalking = true);
                          await _audioService.startStreaming();
                        } else {
                           ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Microphone permission needed')),
                          );
                        }
                      },
                      onPointerUp: (_) async {
                         setState(() => _isTalking = false);
                         await _audioService.stopStreaming();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: _isTalking ? 100 : 80,
                        height: _isTalking ? 100 : 80,
                        decoration: BoxDecoration(
                          color: _isTalking ? Colors.redAccent : theme.colorScheme.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: (_isTalking ? Colors.redAccent : theme.colorScheme.primary).withOpacity(0.5),
                              blurRadius: 20,
                              spreadRadius: 4,
                            )
                          ],
                          border: Border.all(color: Colors.white, width: 4),
                        ),
                        child: Icon(
                          _isTalking ? Icons.mic : Icons.mic_none,
                          color: Colors.white,
                          size: _isTalking ? 48 : 36,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
