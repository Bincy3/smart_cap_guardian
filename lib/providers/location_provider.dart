import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class LocationProvider extends ChangeNotifier {
  Position? _current;
  StreamSubscription<Position?>? _sub;
  String deviceId;

  LocationProvider({this.deviceId = 'device-unknown'});

  Position? get current => _current;
  // Backwards-compatible API used elsewhere in the app
  Position? get currentLocation => _current;

  Future<void> start() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) return;
    _sub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 5,
      ),
    ).listen((pos) {
      _current = pos;
      notifyListeners();
      _writeToFirestore(pos);
    });
  }

  /// Request a single high-accuracy location reading.
  /// Returns the Position or throws if unavailable.
  Future<Position?> getCurrentLocation({Duration timeout = const Duration(seconds: 10)}) async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      // optionally prompt user to enable location in UI
      return null;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) return null;

    try {
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.bestForNavigation,
        timeLimit: timeout,
      );
      _current = pos;
      notifyListeners();
      // write an immediate single update to Firestore
      await _writeToFirestore(pos);
      return pos;
    } catch (e) {
      if (kDebugMode) print('getCurrentLocation error: $e');
      return null;
    }
  }

  // Compatibility shim
  void startTracking() => start();

  void stopTracking() => stop();

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  Future<void> _writeToFirestore(Position pos) async {
    try {
      await FirebaseFirestore.instance
          .collection('devices')
          .doc(deviceId)
          .collection('locations')
          .add({
        'lat': pos.latitude,
        'lng': pos.longitude,
        'accuracy': pos.accuracy,
        'speed': pos.speed,
        'timestamp': FieldValue.serverTimestamp(),
      });

      await FirebaseFirestore.instance.collection('devices').doc(deviceId).set({
        'lastLocation': {'lat': pos.latitude, 'lng': pos.longitude, 'ts': FieldValue.serverTimestamp()}
      }, SetOptions(merge: true));
    } catch (e) {
      if (kDebugMode) print('Location write error: $e');
    }
  }

  // Also start a message listener for incoming TTS messages for this device
  // void startMessageListener() {}
}
