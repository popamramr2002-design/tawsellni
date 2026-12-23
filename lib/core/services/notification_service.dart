import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../observability/app_logger.dart';

/// Push + local notifications.
///
/// FCM needs `google-services.json` / `GoogleService-Info.plist` (never committed).
/// When Firebase is not configured the service stays silent instead of crashing the
/// app, and in-app notification rows still work through the database table.
/// Top-level background message handler (required by firebase_messaging).
@pragma('vm:entry-point')
Future<void> _firebaseBackgroundHandler(RemoteMessage message) async {
  // Best-effort: surface the notification locally so the user sees it.
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Already initialised or unavailable.
  }
}

class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  bool _initialised = false;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'tawsellni_default',
    'عمهم',
    description: 'تحديثات الطلبات والرحلات والوثائق',
    importance: Importance.high,
  );

  Future<void> initialise() async {
    if (_initialised) return;
    _initialised = true;
    try {
      const InitializationSettings settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _local.initialize(settings);
      await _local
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_channel);
      await _local
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (error) {
      AppLogger.instance.warning('local notifications unavailable', error: error);
    }

    if (kIsWeb) return;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      // Top-level background handler registered lazily; keeps the VM from
      // crashing when Firebase is not configured.
      FirebaseMessaging.onBackgroundMessage(_firebaseBackgroundHandler);
      await FirebaseMessaging.instance.requestPermission();
      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
    } catch (error) {
      AppLogger.instance.warning('firebase messaging unavailable', error: error);
    }
  }

  Future<String?> token() async {
    if (kIsWeb) return null;
    try {
      if (Firebase.apps.isEmpty) return null;
      return await FirebaseMessaging.instance.getToken();
    } catch (error, stack) {
      // No token means push is off for this device, which the app survives; it
      // is still worth a line, because "no push since yesterday" is otherwise
      // undiagnosable.
      AppLogger.instance.error('push_token_failed', error: error, stack: stack);
      return null;
    }
  }

  Future<void> _onForegroundMessage(RemoteMessage message) async {
    final RemoteNotification? notification = message.notification;
    if (notification == null) return;
    await show(
      title: notification.title ?? 'عمهم',
      body: notification.body ?? '',
      payload: jsonEncode(message.data),
    );
  }

  Future<void> show({required String title, required String body, String? payload}) async {
    try {
      await _local.show(
        title.hashCode,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.id,
            _channel.name,
            channelDescription: _channel.description,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        payload: payload,
      );
    } catch (error) {
      AppLogger.instance.warning('notification show failed', error: error);
    }
  }
}
