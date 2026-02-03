import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import '../providers/location_provider.dart';
import '../providers/tcp_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../providers/auth_provider.dart' as app_auth;
import '../services/messaging_service.dart';

class GuardianDashboard extends StatefulWidget {
  const GuardianDashboard({super.key});

  @override
  State<GuardianDashboard> createState() => _GuardianDashboardState();
}

class _GuardianDashboardState extends State<GuardianDashboard> {
  GoogleMapController? _mapController;
  bool _showMap = true;

  @override
  @override
  Widget build(BuildContext context) {
    final locationProvider = Provider.of<LocationProvider>(context);
    final tcpProvider = Provider.of<TcpProvider>(context);
    final theme = Theme.of(context);

    // Collect Markers
    final Set<Marker> markers = {};

    // 1. My Location (Guardian) - Blue
    if (locationProvider.current != null) {
      markers.add(Marker(
        markerId: const MarkerId('me'),
        position: LatLng(locationProvider.current!.latitude, locationProvider.current!.longitude),
        infoWindow: const InfoWindow(title: 'You (Guardian)'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
      ));
    }

    // 2. Pi Location (Device) - Red
    if (tcpProvider.deviceLocation != null) {
      markers.add(Marker(
        markerId: const MarkerId('pi'),
        position: tcpProvider.deviceLocation!,
        infoWindow: const InfoWindow(title: 'Pi Device'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
      ));
    }

    return Scaffold(
      extendBodyBehindAppBar: _showMap,
      appBar: AppBar(
        title: const Text('Guardian Dashboard'),
        backgroundColor: _showMap ? Colors.transparent : null,
        elevation: _showMap ? 0 : null, 
        actions: [
          IconButton(
            icon: Container(
              padding: const EdgeInsets.all(8),
              decoration: _showMap ? BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)) : null,
              child: Icon(_showMap ? Icons.list : Icons.map, color: _showMap ? Colors.white : theme.iconTheme.color),
            ),
            onPressed: () {
              setState(() {
                _showMap = !_showMap;
              });
            },
          )
        ],
        iconTheme: IconThemeData(color: _showMap ? Colors.white : theme.iconTheme.color),
        titleTextStyle: TextStyle(color: _showMap ? Colors.white : theme.textTheme.titleLarge?.color, fontSize: 20, fontWeight: FontWeight.bold),
      ),
      body: Column(
        children: [
          // Top Half: Map (if toggle is on)
          if (_showMap)
            Expanded(
              flex: 3,
              child: GoogleMap(
                initialCameraPosition: const CameraPosition(
                  target: LatLng(37.42796133580664, -122.085749655962),
                  zoom: 14,
                ),
                onMapCreated: (controller) => _mapController = controller,
                markers: markers,
                myLocationEnabled: true,
                myLocationButtonEnabled: false,
                padding: const EdgeInsets.only(top: 80, bottom: 20),
              ),
            ),

          // Bottom Half: Alerts List
          Expanded(
            flex: 2,
            child: Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.background,
                borderRadius: _showMap ? const BorderRadius.vertical(top: Radius.circular(24)) : null,
                boxShadow: _showMap ? [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 10, offset: const Offset(0, -5))] : null,
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                         Text("Recent Alerts", style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                         Chip(
                           label: Text("${markers.length} Active"),
                           backgroundColor: theme.colorScheme.primaryContainer,
                           labelStyle: TextStyle(color: theme.colorScheme.onPrimaryContainer),
                         ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance.collection('alerts').orderBy('createdAt', descending: true).limit(50).snapshots(),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                        final docs = snapshot.data!.docs;
                        if (docs.isEmpty) return Center(child: Text("No alerts yet", style: theme.textTheme.bodyLarge));
                        return ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          separatorBuilder: (c, i) => const SizedBox(height: 8),
                          itemCount: docs.length,
                          itemBuilder: (context, i) {
                            final d = docs[i];
                            final type = d['type'] ?? '';
                            final isDanger = type.toString().toLowerCase().contains('danger') || type.toString().toLowerCase().contains('fall');
                            
                            return Card(
                              elevation: 0,
                              color: isDanger ? Colors.red.withOpacity(0.1) : theme.colorScheme.surfaceVariant.withOpacity(0.3),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(color: isDanger ? Colors.red.withOpacity(0.3) : Colors.transparent),
                              ),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: isDanger ? Colors.red.withOpacity(0.2) : theme.colorScheme.primaryContainer,
                                  child: Icon(
                                    isDanger ? Icons.warning_amber_rounded : Icons.notifications_none,
                                    color: isDanger ? Colors.red : theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                                title: Text(d['message'] ?? 'Alert', style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text(d['deviceId'] ?? 'Unknown Device'),
                                trailing: Text(
                                  type, 
                                  style: TextStyle(
                                    color: isDanger ? Colors.red : theme.colorScheme.primary,
                                    fontWeight: FontWeight.bold
                                  )
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.send_rounded),
        label: const Text('Message Device'),
        onPressed: () async {
            final controller = TextEditingController();
            final message = await showDialog<String>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Send message'),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller, 
                      decoration: InputDecoration(
                        labelText: 'Message',
                        filled: true,
                        fillColor: theme.colorScheme.surfaceVariant.withOpacity(0.5),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Send')),
                ],
              ),
            );

            if (message != null && message.trim().isNotEmpty) {
              if (!context.mounted) return;
              final guardianId = context.read<app_auth.AuthProvider>().currentUser?.userId ?? 'guardian-unknown';
              final targetDevice = context.read<app_auth.AuthProvider>().currentUser?.linkedDeviceId ?? 'device-unknown';
              
              // Send via Firebase
              await MessagingService().sendMessage(fromUserId: guardianId, toDeviceId: targetDevice, message: message);
              
              // Also send via TCP if connected!
              if (tcpProvider.isConnected) {
                tcpProvider.sendMessage("MSG:$message");
              }
            }
        },
      ),
    );
  }
}
