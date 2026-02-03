import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/alert_provider.dart';
import '../models/alert_model.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  IconData _iconForType(String type) {
    switch (type) {
      case 'sos_pressed':
        return Icons.warning_amber_rounded;
      case 'fall':
        return Icons.health_and_safety_rounded;
      case 'geofence_exit':
        return Icons.location_off_rounded;
      case 'battery_low':
        return Icons.battery_alert_rounded;
      default:
        return Icons.notifications;
    }
  }

  Color _colorForSeverity(String severity) {
    switch (severity) {
      case 'high':
        return Colors.red;
      case 'medium':
        return Colors.orange;
      default:
        return Colors.blue;
    }
  }

  String _titleForType(String type) {
    switch (type) {
      case 'sos_pressed':
        return 'SOS Button Pressed';
      case 'fall':
        return 'Fall Detected';
      case 'geofence_exit':
        return 'Geofence Exited';
      case 'battery_low':
        return 'Battery Low';
      default:
        return 'Notification';
    }
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final alerts = context.watch<AlertProvider>().alerts;
    if (alerts.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: const Center(child: Text('No notifications')),
      );
    }

    // Group alerts by date
    final Map<String, List<AlertModel>> grouped = {};
    for (final alert in alerts) {
      final date = _formatDate(alert.timestamp);
      grouped.putIfAbsent(date, () => []).add(alert);
    }

    final sortedDates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: ListView.builder(
        itemCount: sortedDates.length,
        itemBuilder: (context, dateIdx) {
          final date = sortedDates[dateIdx];
          final dayAlerts = grouped[date]!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  date,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.blueGrey),
                ),
              ),
              ...dayAlerts.map((alert) => Card(
                    color: alert.read ? Colors.white : Colors.blue[50],
                    elevation: alert.severity == 'high' ? 4 : 1,
                    margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: _colorForSeverity(alert.severity).withOpacity(0.15),
                        child: Icon(_iconForType(alert.type), color: _colorForSeverity(alert.severity)),
                      ),
                      title: Text(_titleForType(alert.type),
                          style: TextStyle(
                            fontWeight: alert.severity == 'high' ? FontWeight.bold : FontWeight.w600,
                            color: _colorForSeverity(alert.severity),
                          )),
                      subtitle: Text(
                        '${alert.timestamp.hour.toString().padLeft(2, '0')}:${alert.timestamp.minute.toString().padLeft(2, '0')} - Severity: ${alert.severity[0].toUpperCase()}${alert.severity.substring(1)}',
                        style: const TextStyle(fontSize: 13),
                      ),
                      trailing: alert.read
                          ? null
                          : const Icon(Icons.fiber_new, color: Colors.green),
                    ),
                  )),
            ],
          );
        },
      ),
    );
  }
}
