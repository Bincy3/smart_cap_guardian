import 'dart:io';
import 'dart:async';
import 'dart:typed_data';

class TcpService {
  Socket? _socket;
  StreamSubscription? _subscription;
  
  // Stream controller to expose received data to listeners
  final _messageController = StreamController<String>.broadcast();
  Stream<String> get messageStream => _messageController.stream;

  // Connection state
  bool get isConnected => _socket != null;

  Future<void> connect(String host, int port) async {
    if (isConnected) return;

    try {
      print('Connecting to $host:$port...');
      _socket = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
      print('Connected to $host:$port');

      _subscription = _socket!.listen(
        (Uint8List data) {
          final message = String.fromCharCodes(data);
          print('Received: $message');
          _messageController.add(message);
        },
        onError: (error) {
          print('TCP Error: $error');
          disconnect();
        },
        onDone: () {
          print('TCP Connection closed by server');
          disconnect();
        },
      );
    } catch (e) {
      print('Failed to connect: $e');
      rethrow;
    }
  }

  void sendMessage(String message) {
    if (_socket != null) {
      print('Sending: $message');
      _socket!.write(message);
    }
  }

  void disconnect() {
    _subscription?.cancel();
    _socket?.destroy();
    _socket = null;
    _subscription = null;
    print('Disconnected');
  }

  void dispose() {
    disconnect();
    _messageController.close();
  }
}
