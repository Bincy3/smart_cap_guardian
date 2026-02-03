import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:geolocator/geolocator.dart';
import '../services/tcp_service.dart';
import '../services/pi_api_service.dart'; // To get the IP

class LocationMap extends StatefulWidget {
  const LocationMap({super.key});

  @override
  State<LocationMap> createState() => _LocationMapState();
}

class _LocationMapState extends State<LocationMap> {
  GoogleMapController? _mapController;
  final TcpService _tcpService = TcpService();
  
  CameraPosition _cameraPosition = const CameraPosition(
    target: LatLng(37.4219999, -122.0840575), // fallback to Googleplex
    zoom: 14,
  );
  
  Marker? _piMarker;
  bool _loading = true;
  String? _error;
  
  // Extract IP from the PiApiService or use a default
  String get _piIp {
    final uri = Uri.parse(PiApiService.baseUrl);
    return uri.host;
  }

  @override
  void initState() {
    super.initState();
    _requestLocationPermission();
    _connectAndListen();
  }

  Future<void> _requestLocationPermission() async {
    await Permission.location.request();
    // After permission, try to set initial camera to user location
    try {
      Position position = await Geolocator.getCurrentPosition();
      setState(() {
        _cameraPosition = CameraPosition(
          target: LatLng(position.latitude, position.longitude),
          zoom: 15,
        );
      });
      _mapController?.animateCamera(
        CameraUpdate.newCameraPosition(_cameraPosition),
      );
    } catch (e) {
      print("Could not get user location: $e");
    }
  }

  Future<void> _connectAndListen() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      print("Connecting to Pi at $_piIp:5000");
      // Connect to Command Port (5000)
      await _tcpService.connect(_piIp, 5000);
      
      // Listen for updates
      _tcpService.messageStream.listen((message) {
        if (message.startsWith("LOCATION:")) {
          _updatePiLocation(message);
        }
      });
      
      setState(() {
        _loading = false; // Connected
      });

    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Connection failed: $e';
          _loading = false;
        });
      }
    }
  }

  void _updatePiLocation(String message) {
    // Message format: LOCATION:37.1234,-122.5678
    try {
      final parts = message.split(':')[1].split(',');
      final lat = double.parse(parts[0]);
      final lng = double.parse(parts[1]);
      
      final piPos = LatLng(lat, lng);

      setState(() {
        _piMarker = Marker(
          markerId: const MarkerId('pi'),
          position: piPos,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: const InfoWindow(title: 'Raspberry Pi'),
        );
      });

      // Optionally move camera to Pi if users wants tracking
      // But keeping it free allows user to pan between two points.
    } catch (e) {
      print("Error parsing location: $e");
    }
  }

  @override
  void dispose() {
    _tcpService.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        GoogleMap(
          initialCameraPosition: _cameraPosition,
          myLocationEnabled: true, // Show blue dot for phone location
          myLocationButtonEnabled: true, // Allow centering on phone
          markers: _piMarker != null ? {_piMarker!} : {},
          onMapCreated: (controller) => _mapController = controller,
        ),
        if (_loading)
          const Positioned(
            top: 20,
            left: 0,
            right: 0,
            child: Center(
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(strokeWidth: 2),
                      SizedBox(width: 8),
                      Text("Connecting to Pi..."),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_error != null)
          Positioned(
            top: 20,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  "$_error\nEnsure Pi is running pi_main.py and GPS is active.",
                  style: const TextStyle(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
