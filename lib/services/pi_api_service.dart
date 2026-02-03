import 'dart:convert';
import 'package:http/http.dart' as http;

/// Service class to communicate with Raspberry Pi Flask server
class PiApiService {
  /// ⚠️ Replace with your Raspberry Pi IP if it changes
  static const String baseUrl = "http://172.20.10.5:5000";

  /// GET: Fetch data from Raspberry Pi
  static Future<Map<String, dynamic>> getPiData() async {
    final uri = Uri.parse("$baseUrl/data");

    final response = await http.get(uri).timeout(
      const Duration(seconds: 5),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else {
      throw Exception(
        "Failed to fetch Pi data. Status: ${response.statusCode}",
      );
    }
  }

  /// POST: Send command to Raspberry Pi
  static Future<void> sendCommand(String command) async {
    final uri = Uri.parse("$baseUrl/command");

    final response = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'action': command}),
        )
        .timeout(const Duration(seconds: 5));

    if (response.statusCode != 200) {
      throw Exception(
        "Failed to send command. Status: ${response.statusCode}",
      );
    }
  }
  /// GET: Fetch Raspberry Pi location (latitude, longitude)
  static Future<Map<String, double>> getPiLocation() async {
    final uri = Uri.parse("$baseUrl/location"); // Update endpoint as needed
    final response = await http.get(uri).timeout(const Duration(seconds: 5));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return {
        'latitude': (data['latitude'] as num).toDouble(),
        'longitude': (data['longitude'] as num).toDouble(),
      };
    } else {
      throw Exception("Failed to fetch Pi location. Status: ${response.statusCode}");
    }
  }

  /// GET: Fetch Raspberry Pi camera stream URL
  static Future<String> getPiCameraStreamUrl() async {
    final uri = Uri.parse("$baseUrl/camera_stream"); // Update endpoint as needed
    final response = await http.get(uri).timeout(const Duration(seconds: 5));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['stream_url'] as String;
    } else {
      throw Exception("Failed to fetch Pi camera stream URL. Status: ${response.statusCode}");
    }
  }
}
