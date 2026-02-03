import 'dart:io';
import 'dart:async';
import 'dart:typed_data';

class VideoService {
  Socket? _socket;
  StreamSubscription? _subscription;
  
  final _frameController = StreamController<Uint8List>.broadcast();
  Stream<Uint8List> get frameStream => _frameController.stream;

  bool get isConnected => _socket != null;

  // Buffer to hold incoming chunks
  final List<int> _buffer = [];
  int _expectedSize = -1; // -1 means we are waiting for size header

  Future<void> connect(String host, int port) async {
    if (isConnected) return;

    try {
      print('Video: Connecting to $host:$port...');
      _socket = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
      print('Video: Connected');

      _subscription = _socket!.listen(
        (data) {
          _processData(data);
        },
        onError: (e) {
          print('Video Error: $e');
          disconnect();
        },
        onDone: () {
          print('Video Stream Closed');
          disconnect();
        },
      );
    } catch (e) {
      print('Video Connection Failed: $e');
      rethrow;
    }
  }

  void _processData(Uint8List data) {
    _buffer.addAll(data);
    
    while (true) {
      // 1. Read Size (4 bytes) if we haven't yet
      if (_expectedSize == -1) {
        if (_buffer.length >= 4) {
          final sizeBytes = Uint8List.fromList(_buffer.sublist(0, 4));
          // Decoding Big Endian UInt32
          final byteData = ByteData.sublistView(sizeBytes);
          _expectedSize = byteData.getUint32(0, Endian.big);
          
          // Remove used bytes
          _buffer.removeRange(0, 4);
        } else {
          // Not enough data for header
          break;
        }
      }

      // 2. Read Image Data
      if (_expectedSize != -1) {
        if (_buffer.length >= _expectedSize) {
          final frameData = Uint8List.fromList(_buffer.sublist(0, _expectedSize));
          _frameController.add(frameData);
          
          // Remove used bytes
          _buffer.removeRange(0, _expectedSize);
          
          // Reset for next frame
          _expectedSize = -1;
        } else {
          // Not enough data for full frame
          break;
        }
      }
    }
  }

  void disconnect() {
    _subscription?.cancel();
    _socket?.destroy();
    _socket = null;
    _subscription = null;
    _buffer.clear();
    _expectedSize = -1;
  }

  void dispose() {
    disconnect();
    _frameController.close();
  }
}
