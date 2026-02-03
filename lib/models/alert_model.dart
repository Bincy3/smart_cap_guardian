class AlertModel {
  final String alertId;
  final String userId;
  final String type; // fall, geofence_exit, battery_low, sos_pressed
  final double latitude;
  final double longitude;
  final DateTime timestamp;
  final String severity; // high, medium, low
  final bool read;

  AlertModel({
    required this.alertId,
    required this.userId,
    required this.type,
    required this.latitude,
    required this.longitude,
    required this.timestamp,
    required this.severity,
    required this.read,
  });

  factory AlertModel.fromJson(Map<String, dynamic> json) {
    return AlertModel(
      alertId: json['alertId'],
      userId: json['userId'],
      type: json['type'],
      latitude: json['latitude'],
      longitude: json['longitude'],
      timestamp: DateTime.parse(json['timestamp']),
      severity: json['severity'],
      read: json['read'] ?? false,
    );
  }
}