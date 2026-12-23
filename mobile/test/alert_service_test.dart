import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/data/models/models.dart';

class _RecordingNotificationGateway implements NotificationGateway {
  final List<String> events = [];
  final List<AndroidNotificationChannel> createdChannels = [];
  final List<({int id, String? title, String? body, NotificationDetails? details, String? payload})>
      shownNotifications = [];

  bool permissionRequested = false;
  bool permissionGrantResponse = true;
  bool enabledResponse = true;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async {
    events.add('initialize');
    return true;
  }

  @override
  Future<void> createAndroidChannel(AndroidNotificationChannel channel) async {
    events.add('createChannel:${channel.id}');
    createdChannels.add(channel);
  }

  @override
  Future<bool?> requestAndroidNotificationsPermission() async {
    permissionRequested = true;
    return permissionGrantResponse;
  }

  @override
  Future<bool?> areAndroidNotificationsEnabled() async => enabledResponse;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    events.add('show:$id');
    shownNotifications.add((
      id: id,
      title: title,
      body: body,
      details: notificationDetails,
      payload: payload,
    ));
  }
}

void main() {
  RiskVerdict verdictFor(RiskTier tier, int score) {
    return RiskVerdict(
      txId: 'TXN_${tier.name}',
      riskScore: score,
      riskTier: tier,
      recommendedAction: switch (tier) {
        RiskTier.low => RecommendedAction.allow,
        RiskTier.medium => RecommendedAction.countdown30s,
        RiskTier.high => RecommendedAction.hold1Hr,
      },
      verifiedLegalName: 'Test Account',
      communityStatus: CommunityStatus.unverifiedCaution,
      reasonCodes: const [
        ReasonCode(
          code: 'SIGNAL',
          label: 'Suspicious pattern detected',
          points: 40,
        ),
      ],
      latencyMs: 3.1,
      payeeVpa: 'besc0m@okaxis',
    );
  }

  test('registers silent IMPORTANCE_HIGH channels BEFORE showing notifications', () async {
    final gateway = _RecordingNotificationGateway();
    final triggeredHaptics = <RiskTier>[];
    final service = AlertService(
      gateway: gateway,
      onTriggerHaptics: (tier) async => triggeredHaptics.add(tier),
    );

    await service.showRiskAlert(verdictFor(RiskTier.medium, 56));
    await service.showRiskAlert(verdictFor(RiskTier.high, 88));

    expect(gateway.events.take(4).toList(), [
      'initialize',
      'createChannel:${AlertService.mediumChannelId}',
      'createChannel:${AlertService.highChannelId}',
      'show:1001',
    ]);

    for (final channel in gateway.createdChannels) {
      expect(channel.importance, Importance.high);
      expect(channel.playSound, isFalse);
      expect(channel.sound, isNull);
      expect(channel.enableVibration, isTrue);
    }

    // Distinct subtle vibration patterns for Medium vs High risk.
    expect(
      gateway.createdChannels[0].vibrationPattern,
      AlertService.mediumVibrationPattern,
    );
    expect(
      gateway.createdChannels[1].vibrationPattern,
      AlertService.highVibrationPattern,
    );
    expect(
      gateway.createdChannels[0].vibrationPattern,
      isNot(equals(gateway.createdChannels[1].vibrationPattern)),
    );

    expect(gateway.shownNotifications, hasLength(2));
    expect(
      gateway.shownNotifications[0].details?.android?.playSound,
      isFalse,
    );
    expect(
      gateway.shownNotifications[0].details?.android?.sound,
      isNull,
    );
    expect(
      gateway.shownNotifications[0].details?.android?.channelId,
      AlertService.mediumChannelId,
    );
    expect(
      gateway.shownNotifications[1].details?.android?.channelId,
      AlertService.highChannelId,
    );
    expect(triggeredHaptics, [RiskTier.medium, RiskTier.high]);
  });

  test('does not emit heads-up alert for LOW risk and exposes Android 13+ permission helper', () async {
    final gateway = _RecordingNotificationGateway();
    final service = AlertService(
      gateway: gateway,
      onTriggerHaptics: (_) async {},
    );

    await service.showRiskAlert(verdictFor(RiskTier.low, 12));
    expect(gateway.shownNotifications, isEmpty);

    final granted = await service.requestNotificationPermission();
    expect(granted, isTrue);
    expect(gateway.permissionRequested, isTrue);
    expect(await service.areNotificationsEnabled(), isTrue);
  });
}
