import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static Future<void> initialize() async {
    // Request notification permission
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );

    print('Notification permissions: ${settings.authorizationStatus}');

    // Initialize local notifications
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    
    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings();

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(initSettings);

    // Handle foreground messages
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      _handleForegroundMessage(message);
    });

    // Handle background message tap
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleMessageTap(message);
    });
  }

  static Future<String?> getDeviceToken() async {
    return await _messaging.getToken();
  }

  static void _handleForegroundMessage(RemoteMessage message) {
    print('Foreground message: ${message.notification?.title}');

    _localNotifications.show(
      message.hashCode,
      message.notification?.title ?? 'Alert',
      message.notification?.body ?? 'New alert received',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'emergency_alerts',
          'Emergency Alerts',
          channelDescription: 'Alerts for emergencies',
          importance: Importance.max,
          priority: Priority.high,
          sound: RawResourceAndroidNotificationSound('siren'),
        ),
        iOS: DarwinNotificationDetails(
          sound: 'siren.aiff',
        ),
      ),
    );
  }

  static void _handleMessageTap(RemoteMessage message) {
    print('Message tapped: ${message.data}');
    // Navigate to alert details screen
  }

  static Future<void> showEmergencyAlert({
    required String title,
    required String body,
    required String alertType,
  }) async {
    await _localNotifications.show(
      DateTime.now().millisecond,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'emergency_alerts',
          'Emergency Alerts',
          channelDescription: 'Critical alerts',
          importance: Importance.max,
          priority: Priority.high,
          enableVibration: true,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('siren'),
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: 'siren.aiff',
        ),
      ),
    );
  }
}