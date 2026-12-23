import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/analyze_request.dart';

/// One-tap demo preset parsed from `assets/mock/scenarios.json`.
class DemoScenarioPreset {
  const DemoScenarioPreset({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.rawUri,
    required this.payeeVpa,
    required this.untrustedPn,
    required this.amountInr,
    required this.txnType,
    required this.mcc,
    required this.signaturePresent,
    required this.callerSource,
    required this.defaultContext,
  });

  factory DemoScenarioPreset.fromJson(Map<String, dynamic> json) {
    final req = Map<String, dynamic>.from(json['request'] as Map? ?? const {});
    final ctx = Map<String, dynamic>.from(req['context'] as Map? ?? const {});
    return DemoScenarioPreset(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      rawUri: (req['raw_uri'] ?? '').toString(),
      payeeVpa: (req['payee_vpa'] ?? '').toString(),
      untrustedPn: (req['untrusted_pn'] ?? '').toString(),
      amountInr: (req['amount_inr'] as num?)?.toDouble() ?? 0,
      txnType: (req['txn_type'] ?? 'PAY').toString(),
      mcc: (req['mcc'] ?? '').toString(),
      signaturePresent: req['signature_present'] == true,
      callerSource: (req['caller_source'] ?? 'DEMO_CHIP').toString(),
      defaultContext: AnalyzeContext.fromJson(ctx),
    );
  }

  final String id;
  final String title;
  final String subtitle;
  final String rawUri;
  final String payeeVpa;
  final String untrustedPn;
  final double amountInr;
  final String txnType;
  final String mcc;
  final bool signaturePresent;
  final String callerSource;
  final AnalyzeContext defaultContext;

  AnalyzeRequest toRequest({
    required String txId,
    required DemoContextToggles toggles,
  }) {
    final mergedContext = AnalyzeContext(
      isActiveCall: defaultContext.isActiveCall || toggles.isActiveCall,
      simChanged24h: defaultContext.simChanged24h || toggles.simChanged24h,
      isNewDevice: defaultContext.isNewDevice || toggles.isNewDevice,
      clientCity: defaultContext.clientCity,
      stopSwitchActive:
          defaultContext.stopSwitchActive || toggles.stopSwitchActive,
    );

    return AnalyzeRequest(
      txId: txId,
      rawUri: rawUri,
      payeeVpa: payeeVpa,
      untrustedPn: untrustedPn,
      amountInr: amountInr,
      txnType: txnType,
      mcc: mcc,
      signaturePresent: signaturePresent,
      callerSource: callerSource,
      context: mergedContext,
      timestamp: toggles.effectiveTimestamp(),
    );
  }
}

/// Interactive context overrides toggled in the Scan screen.
class DemoContextToggles {
  const DemoContextToggles({
    this.isActiveCall = false,
    this.simChanged24h = false,
    this.isNewDevice = false,
    this.is3AmClock = false,
    this.stopSwitchActive = false,
  });

  final bool isActiveCall;
  final bool simChanged24h;
  final bool isNewDevice;
  final bool is3AmClock;
  final bool stopSwitchActive;

  int get activeCount =>
      (isActiveCall ? 1 : 0) +
      (simChanged24h ? 1 : 0) +
      (isNewDevice ? 1 : 0) +
      (is3AmClock ? 1 : 0) +
      (stopSwitchActive ? 1 : 0);

  AnalyzeContext toAnalyzeContext() {
    return AnalyzeContext(
      isActiveCall: isActiveCall,
      simChanged24h: simChanged24h,
      isNewDevice: isNewDevice,
      stopSwitchActive: stopSwitchActive,
    );
  }

  DateTime effectiveTimestamp() {
    final now = DateTime.now();
    if (!is3AmClock) {
      // Keep demo daytime scenarios immune to real wall-clock 01:00-04:59 checks
      // unless the user explicitly enables the 3:00 AM Clock context toggle.
      if (now.hour >= 1 && now.hour <= 4) {
        return DateTime(now.year, now.month, now.day, 14, now.minute);
      }
      return now;
    }
    return DateTime(now.year, now.month, now.day, 3, 0);
  }

  DemoContextToggles copyWith({
    bool? isActiveCall,
    bool? simChanged24h,
    bool? isNewDevice,
    bool? is3AmClock,
    bool? stopSwitchActive,
  }) {
    return DemoContextToggles(
      isActiveCall: isActiveCall ?? this.isActiveCall,
      simChanged24h: simChanged24h ?? this.simChanged24h,
      isNewDevice: isNewDevice ?? this.isNewDevice,
      is3AmClock: is3AmClock ?? this.is3AmClock,
      stopSwitchActive: stopSwitchActive ?? this.stopSwitchActive,
    );
  }
}

final demoScenariosProvider = FutureProvider<List<DemoScenarioPreset>>((ref) async {
  final raw = await rootBundle.loadString('assets/mock/scenarios.json');
  final decoded = jsonDecode(raw) as List<dynamic>;
  return decoded
      .whereType<Map>()
      .map((item) => DemoScenarioPreset.fromJson(Map<String, dynamic>.from(item)))
      .toList(growable: false);
});

final demoContextTogglesProvider =
    NotifierProvider<DemoContextTogglesController, DemoContextToggles>(
  DemoContextTogglesController.new,
);

class DemoContextTogglesController extends Notifier<DemoContextToggles> {
  @override
  DemoContextToggles build() => const DemoContextToggles();

  void toggleActiveCall(bool value) =>
      state = state.copyWith(isActiveCall: value);

  void toggleSimSwap(bool value) =>
      state = state.copyWith(simChanged24h: value);

  void toggleNewDevice(bool value) =>
      state = state.copyWith(isNewDevice: value);

  void toggle3AmClock(bool value) =>
      state = state.copyWith(is3AmClock: value);

  void toggleStopSwitch(bool value) =>
      state = state.copyWith(stopSwitchActive: value);
}

/// Tracks whether `/scanner` (live camera) is currently visible as the top route
/// so the camera preview pauses/resumes automatically on route pushes and pops.
final scanRouteVisibleProvider =
    NotifierProvider<ScanRouteVisibleController, bool>(
  ScanRouteVisibleController.new,
);

class ScanRouteVisibleController extends Notifier<bool> {
  @override
  bool build() => true;

  void setVisible(bool visible) {
    if (state != visible) {
      state = visible;
    }
  }
}

/// Simple trigger so the FloatingPillDock `+` button on Home opens the Quick Check sheet.
class HomeQuickCheckTriggerNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void triggerOpen() => state = state + 1;
}

final homeQuickCheckTriggerProvider =
    NotifierProvider<HomeQuickCheckTriggerNotifier, int>(
  HomeQuickCheckTriggerNotifier.new,
);
