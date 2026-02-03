import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class DeviceStatusProvider extends ChangeNotifier {
  final String deviceId;
  Timer? _heartbeat;
  bool _online = true;
  int? _batteryLevel;

  DeviceStatusProvider({required this.deviceId}) {
    _init();
  }

  int? get batteryLevel => _batteryLevel;
  bool get online => _online;

  Future<void> _init() async {
    // Devices (IoT cap) should push real battery levels. App will report online heartbeat.
    _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) async {
      _online = true;
      await _writeStatus();
    });
    await _writeStatus();
  }

  Future<void> _writeStatus() async {
    try {
      await FirebaseFirestore.instance.collection('devices').doc(deviceId).set({
        'battery': _batteryLevel,
        'online': _online,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      if (kDebugMode) print('Device status write error: $e');
    }
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
    super.dispose();
  }
}
