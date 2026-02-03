import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'tts_service.dart';

class MessagingService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<void> sendMessage({required String fromUserId, required String toDeviceId, required String message}) async {
    final payload = {
      'from': fromUserId,
      'toDevice': toDeviceId,
      'message': message,
      'createdAt': FieldValue.serverTimestamp(),
      'read': false,
    };
    try {
      await _db.collection('messages').add(payload);
      if (kDebugMode) print('Message sent: $payload');
    } catch (e) {
      if (kDebugMode) print('Send message error: $e');
      rethrow;
    }
  }

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>> listenForMessages(String deviceId, {bool autoSpeak = true}) {
    final sub = _db
        .collection('messages')
        .where('toDevice', isEqualTo: deviceId)
        .where('read', isEqualTo: false)
        .snapshots()
        .listen((snap) async {
      for (final doc in snap.docs) {
        final data = doc.data();
        final text = data['message'] ?? '';
        if (autoSpeak) {
          await TtsService().speak(text);
        }
        try {
          await doc.reference.update({'read': true});
        } catch (e) {
          if (kDebugMode) print('Mark read error: $e');
        }
      }
    });
    return sub;
  }
}
