import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class DeviceStatusScreen extends StatelessWidget {
  final String deviceId;
  const DeviceStatusScreen({super.key, required this.deviceId});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Device Status'), elevation: 0, backgroundColor: Colors.transparent),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('devices').doc(deviceId).snapshots(),
        builder: (context, snap) {
           if (snap.hasError) return Center(child: Text('Error', style: TextStyle(color: theme.colorScheme.error)));
           if (!snap.hasData) return const Center(child: CircularProgressIndicator());
           final data = snap.data!.data() ?? {};
           final lastLoc = data['lastLocation'] ?? {};
           final isOnline = data['online'] == true;

           return Padding(
             padding: const EdgeInsets.all(16.0),
             child: Column(
               crossAxisAlignment: CrossAxisAlignment.stretch,
               children: [
                 Card(
                   child: Padding(
                     padding: const EdgeInsets.all(16.0),
                     child: Column(
                       crossAxisAlignment: CrossAxisAlignment.start,
                       children: [
                         Row(
                           children: [
                             CircleAvatar(
                               backgroundColor: theme.colorScheme.primaryContainer,
                               child: Icon(Icons.perm_device_information, color: theme.colorScheme.primary),
                             ),
                             const SizedBox(width: 16),
                             Column(
                               crossAxisAlignment: CrossAxisAlignment.start,
                               children: [
                                 Text('Device ID', style: theme.textTheme.bodySmall),
                                 Text(deviceId, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                               ],
                             ),
                           ],
                         ),
                       ],
                     ),
                   ),
                 ),
                 const SizedBox(height: 16),
                 Row(
                   children: [
                     Expanded(
                       child: _buildStatusCard(theme, Icons.battery_std, 'Battery', data['battery']?.toString() ?? 'Unknown'),
                     ),
                     const SizedBox(width: 16),
                     Expanded(
                       child: _buildStatusCard(
                         theme, 
                         Icons.wifi, 
                         'Status', 
                         isOnline ? 'Online' : 'Offline',
                         color: isOnline ? Colors.green : Colors.grey,
                       ),
                     ),
                   ],
                 ),
                 const SizedBox(height: 16),
                 Card(
                   child: Padding(
                     padding: const EdgeInsets.all(16),
                     child: Column(
                       crossAxisAlignment: CrossAxisAlignment.start,
                       children: [
                         Row(children: [Icon(Icons.location_on, color: theme.colorScheme.primary), const SizedBox(width: 8), const Text("Last Location")]),
                         const Divider(),
                         Text('Latitude: ${lastLoc['lat'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w500)),
                         Text('Longitude: ${lastLoc['lng'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w500)),
                       ],
                     ),
                   ),
                 ),
               ],
             ),
           );
        },
      ),
    );
  }

  Widget _buildStatusCard(ThemeData theme, IconData icon, String title, String value, {Color? color}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Icon(icon, size: 32, color: color ?? theme.colorScheme.primary),
            const SizedBox(height: 8),
            Text(title, style: theme.textTheme.bodySmall),
            Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}
