import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../data/models/risk_verdict.dart';

/// Platform abstraction over [FlutterLocalNotificationsPlugin] for unit tests.
abstract class NotificationGateway {
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  });

  Future<void> createAndroidChannel(AndroidNotificationChannel channel);

  Future<bool?> requestAndroidNotificationsPermission();

  Future<bool?> areAndroidNotificationsEnabled();

  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  });
}

class PluginNotificationGateway implements NotificationGateway {
  PluginNotificationGateway({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) {
    return _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: onDidReceiveNotificationResponse,
    );
  }

  @override
  Future<void> createAndroidChannel(AndroidNotificationChannel channel) async {
    await _android?.createNotificationChannel(channel);
  }

  @override
  Future<bool?> requestAndroidNotificationsPermission() async {
    final android = _android;
    if (android == null) {
      return true;
    }
    return android.requestNotificationsPermission();
  }

  @override
  Future<bool?> areAndroidNotificationsEnabled() async {
    final android = _android;
    if (android == null) {
      return true;
    }
    return android.areNotificationsEnabled();
  }

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) {
    return _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: notificationDetails,
      payload: payload,
    );
  }
}

/// Manages silent `IMPORTANCE_HIGH` heads-up risk banners and optional haptics.
///
/// Android 8+ locks sound and vibration settings when a channel is created, so
/// Medium and High risk alerts use separate channels whose `playSound: false`
/// and `sound: null` settings invoke `setSound(null, null)` before registration.
class AlertService {
  AlertService({
    NotificationGateway? gateway,
    Future<void> Function(RiskTier tier)? onTriggerHaptics,
  })  : _gateway = gateway ?? PluginNotificationGateway(),
        _onTriggerHaptics = onTriggerHaptics ?? _defaultHaptics;

  static const String mediumChannelId = 'upi_shield_medium_risk';
  static const String highChannelId = 'upi_shield_high_risk';

  static final Int64List mediumVibrationPattern = Int64List.fromList(
    const [0, 120],
  );
  static final Int64List highVibrationPattern = Int64List.fromList(
    const [0, 140, 90, 180],
  );

  static final AndroidNotificationChannel mediumChannel =
      AndroidNotificationChannel(
    mediumChannelId,
    'UPI Risk Caution (Medium)',
    description: 'Silent heads-up alerts for medium-risk UPI transactions.',
    importance: Importance.high,
    playSound: false,
    sound: null,
    enableVibration: true,
    vibrationPattern: mediumVibrationPattern,
  );

  static final AndroidNotificationChannel highChannel =
      AndroidNotificationChannel(
    highChannelId,
    'UPI Critical Risk Alerts (High)',
    description: 'Silent heads-up alerts for high-risk UPI transactions.',
    importance: Importance.high,
    playSound: false,
    sound: null,
    enableVibration: true,
    vibrationPattern: highVibrationPattern,
  );

  final NotificationGateway _gateway;
  final Future<void> Function(RiskTier tier) _onTriggerHaptics;
  bool _initialized = false;
  int _nextNotificationId = 1001;

  bool get isInitialized => _initialized;

  Future<void> initialize({
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async {
    if (_initialized) {
      return;
    }

    await _gateway.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: onDidReceiveNotificationResponse,
    );

    // Register silent channels BEFORE any notification is posted.
    await _gateway.createAndroidChannel(mediumChannel);
    await _gateway.createAndroidChannel(highChannel);
    _initialized = true;
  }

  /// Requests Android 13+ `POST_NOTIFICATIONS` runtime permission.
  Future<bool> requestNotificationPermission() async {
    await initialize();
    final granted = await _gateway.requestAndroidNotificationsPermission();
    return granted ?? true;
  }

  /// Checks whether notifications are currently permitted by the OS.
  Future<bool> areNotificationsEnabled() async {
    final enabled = await _gateway.areAndroidNotificationsEnabled();
    return enabled ?? true;
  }

  /// Emits a silent heads-up banner for Medium/High risk verdicts.
  Future<void> showRiskAlert(
    RiskVerdict verdict, {
    bool enableHaptics = true,
  }) async {
    if (verdict.riskTier == RiskTier.low) {
      return;
    }

    await initialize();

    if (enableHaptics) {
      await _onTriggerHaptics(verdict.riskTier);
    }

    final isHigh = verdict.riskTier == RiskTier.high;
    final channel = isHigh ? highChannel : mediumChannel;
    final title = isHigh
        ? 'High UPI Risk (${verdict.riskScore}/100) — Hold Recommended'
        : 'Caution (${verdict.riskScore}/100) — Verify Payee';
    final topReason = verdict.reasonCodes.isNotEmpty
        ? verdict.reasonCodes.first.label
        : verdict.verifiedLegalName;
    final payeeLabel =
        verdict.payeeVpa.isNotEmpty ? '${verdict.payeeVpa}: ' : '';

    await _gateway.show(
      id: _nextNotificationId++,
      title: title,
      body: '$payeeLabel$topReason',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          playSound: false,
          sound: null,
          enableVibration: true,
          vibrationPattern: channel.vibrationPattern,
          onlyAlertOnce: true,
        ),
      ),
      payload: verdict.txId,
    );
  }

  static Future<void> _defaultHaptics(RiskTier tier) async {
    if (tier == RiskTier.high) {
      await HapticFeedback.heavyImpact();
    } else if (tier == RiskTier.medium) {
      await HapticFeedback.mediumImpact();
    }
  }
}
