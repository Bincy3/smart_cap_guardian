import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../services/tcp_service.dart';
import '../services/alert_service.dart';

class TcpProvider with ChangeNotifier {
  final TcpService _tcpService = TcpService();
  String _status = "Disconnected";
  final List<String> _messages = [];
  LatLng? _deviceLocation;

  String get status => _status;
  List<String> get messages => _messages;
  bool get isConnected => _tcpService.isConnected;
  LatLng? get deviceLocation => _deviceLocation;

  TcpProvider() {
    _tcpService.messageStream.listen((message) {
      if (message.startsWith("LOCATION:")) {
        _parseLocation(message);
      } else if (message.startsWith("SOS")) {
        print("SOS Received from Pi!");
        
        // Parse "SOS:NUMBER"
        String? contactNumber;
        if (message.contains(':')) {
           final parts = message.split(':');
           if (parts.length > 1) {
             contactNumber = parts[1].trim();
           }
        }

        // Trigger generic SOS - can pass extra data if sent from Pi
        // e.g. SOS:lat,lng
        Map<String, dynamic> extra = {};
        if (_deviceLocation != null) {
          extra['lat'] = _deviceLocation!.latitude;
          extra['lng'] = _deviceLocation!.longitude;
        }
        if (contactNumber != null && contactNumber.isNotEmpty) {
          extra['phone'] = contactNumber;
        }
        
        // Use a dummy deviceId or fetch real one if available. 
        // Ideally TcpProvider should know the device ID or get it from Auth/User provider.
        // For now using 'smart-cap-pi' as placeholder or we can leave it empty if service handles it.
        AlertService().sendSos(
          deviceId: 'smart-cap-pi', 
          message: 'Help! SOS Button pressed on Smart Cap!',
          extra: extra
        );
      } else {
        _messages.add("Server: $message");
      }
      notifyListeners();
    });
  }

  void _parseLocation(String message) {
    try {
      // Format: LOCATION:lat,lng
      final parts = message.split(':')[1].split(',');
      final lat = double.parse(parts[0].trim());
      final lng = double.parse(parts[1].trim());
      _deviceLocation = LatLng(lat, lng);
      // print("Debug: Updated Device Location: $_deviceLocation");
    } catch (e) {
      print("Error parsing location: $e");
    }
  }

  Future<void> connect(String host, int port) async {
    try {
      _status = "Connecting...";
      notifyListeners();
      
      await _tcpService.connect(host, port);
      
      _status = "Connected to $host:$port";
      _messages.clear(); // Optional: clear previous session messages
      notifyListeners();
    } catch (e) {
      _status = "Connection Failed: $e";
      notifyListeners();
    }
  }

  void disconnect() {
    _tcpService.disconnect();
    _status = "Disconnected";
    notifyListeners();
  }

  void sendMessage(String message) {
    if (isConnected) {
      _tcpService.sendMessage(message);
      _messages.add("Me: $message");
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _tcpService.dispose();
    super.dispose();
  }
}
