import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

class AlertService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<void> sendSos({required String deviceId, required String message, Map<String, dynamic>? extra}) async {
    final payload = {
      'deviceId': deviceId,
      'message': message,
      'type': 'SOS',
      'createdAt': FieldValue.serverTimestamp(),
      'extra': extra ?? {},
    };
    try {
      await _db.collection('alerts').add(payload);
      if (kDebugMode) print('SOS sent: $payload');
      // Build SMS message body
      final String messageBody = () {
        var m = message;
        if (extra != null) {
          if (extra.containsKey('lat') && extra.containsKey('lng')) {
            m += '\nLocation: ${extra['lat']}, ${extra['lng']}';
          }
          if (extra.containsKey('phone')) {
            m += '\nContact: ${extra['phone']}';
          }
        }
        return m;
      }();

      // helper to open sms composer
      Future<void> openSms(String phone, String body) async {
        final uri = Uri.parse('sms:$phone?body=${Uri.encodeComponent(body)}');
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri);
        } else {
          if (kDebugMode) print('Cannot launch SMS for $phone');
        }
      }

      // Collect recipient phones: prefer extra.phone then guardians linked to device
      final List<String> phones = [];
      if (extra != null && extra['phone'] is String && (extra['phone'] as String).isNotEmpty) {
        phones.add(extra['phone'] as String);
      }
      try {
        final q = await _db
            .collection('users')
            .where('linkedDeviceId', isEqualTo: deviceId)
            .where('role', isEqualTo: 'guardian')
            .get();
        for (final doc in q.docs) {
          final data = doc.data();
          final phone = data['phone'];
          if (phone is String && phone.isNotEmpty && !phones.contains(phone)) phones.add(phone);
        }
      } catch (e) {
        if (kDebugMode) print('Error looking up guardian phones: $e');
      }

      for (final p in phones) {
        try {
          await openSms(p, messageBody);
        } catch (e) {
          if (kDebugMode) print('Error launching SMS for $p: $e');
        }
      }
    } catch (e) {
      if (kDebugMode) print('Error sending SOS: $e');
      rethrow;
    }
  }
}
