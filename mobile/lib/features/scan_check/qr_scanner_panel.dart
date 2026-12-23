import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/parsers/image_intelligence_pipeline.dart';
import '../../core/theme/daylight_stone_theme.dart';

enum QrCameraStatus {
  stopped,
  starting,
  running,
  permissionDenied,
  error,
}

@immutable
class QrCameraSnapshot {
  const QrCameraSnapshot({
    this.status = QrCameraStatus.stopped,
    this.torchAvailable = false,
    this.torchEnabled = false,
    this.errorCode,
  });

  final QrCameraStatus status;
  final bool torchAvailable;
  final bool torchEnabled;
  final MobileScannerErrorCode? errorCode;

  bool get hasError =>
      status == QrCameraStatus.permissionDenied ||
      status == QrCameraStatus.error;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QrCameraSnapshot &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          torchAvailable == other.torchAvailable &&
          torchEnabled == other.torchEnabled &&
          errorCode == other.errorCode;

  @override
  int get hashCode =>
      Object.hash(status, torchAvailable, torchEnabled, errorCode);
}

/// Abstraction over live camera + gallery QR scanning so widgets can be tested
/// cleanly without native Android camera hardware.
abstract class QrScanGateway {
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  });

  Future<void> setCameraActive(bool active);

  Future<String?> pickAndDecodeGalleryQr();

  Future<String?> decodeImageFile(String path);

  Future<String?> retrieveLostGalleryQr();

  void dispose();
}

/// Hardware lifecycle extension implemented by [MobileScannerQrGateway] and
/// test camera fakes to expose start/stop, running state, permission errors,
/// and torch controls cleanly.
abstract interface class QrScannerLifecycleAdapter {
  ValueListenable<QrCameraSnapshot> get cameraSnapshot;
  Future<void> stopCamera();
  Future<void> toggleTorch();
}

/// Optional rich extraction pipeline extension implemented by [MobileScannerQrGateway]
/// so Gallery QR pick seamlessly falls back to OCR without breaking legacy test stubs.
abstract interface class QrImageIntelligenceGateway {
  Future<ImageExtractionResult?> pickAndExtractGalleryImage();
  Future<ImageExtractionResult> extractFromImageFile(String path);
}

class MobileScannerQrGateway
    implements
        QrScanGateway,
        QrScannerLifecycleAdapter,
        QrImageIntelligenceGateway {
  MobileScannerQrGateway({
    ImagePicker? imagePicker,
    ImageIntelligencePipeline? imagePipeline,
  })  : _imagePicker = imagePicker ?? ImagePicker(),
        _customImagePipeline = imagePipeline;

  final ImagePicker _imagePicker;
  final ImageIntelligencePipeline? _customImagePipeline;
  final ValueNotifier<QrCameraSnapshot> _snapshot =
      ValueNotifier<QrCameraSnapshot>(const QrCameraSnapshot());

  MobileScannerController? _controller;
  String? _lastDetectedRaw;
  DateTime? _lastDetectedAt;

  bool _isDisposed = false;
  bool _desiredActive = false;
  bool _stopInFlight = false;
  bool _pendingStopAfterStart = false;

  @override
  ValueListenable<QrCameraSnapshot> get cameraSnapshot => _snapshot;

  MobileScannerController _ensureController() {
    final existing = _controller;
    if (existing != null) {
      return existing;
    }
    final created = MobileScannerController(
      autoStart: true,
      formats: const [BarcodeFormat.qrCode],
      detectionSpeed: DetectionSpeed.normal,
    );
    created.addListener(_syncControllerSnapshot);
    _controller = created;
    return created;
  }

  void _syncControllerSnapshot() {
    if (_isDisposed) return;
    final controller = _controller;
    if (controller == null) return;

    final state = controller.value;
    if (_pendingStopAfterStart && !state.isStarting) {
      _pendingStopAfterStart = false;
      if (!_desiredActive && state.isRunning) {
        unawaited(stopCamera());
        return;
      }
    }

    if (!_desiredActive && state.isRunning && !_stopInFlight) {
      unawaited(stopCamera());
      return;
    }

    final error = state.error;
    final QrCameraStatus status;
    if (error != null) {
      status = error.errorCode == MobileScannerErrorCode.permissionDenied
          ? QrCameraStatus.permissionDenied
          : QrCameraStatus.error;
    } else if (state.isRunning) {
      status = QrCameraStatus.running;
    } else if (state.isStarting) {
      status = QrCameraStatus.starting;
    } else {
      status = QrCameraStatus.stopped;
    }

    _updateSnapshot(
      QrCameraSnapshot(
        status: status,
        torchAvailable: state.torchState != TorchState.unavailable,
        torchEnabled: state.torchState == TorchState.on,
        errorCode: error?.errorCode,
      ),
    );
  }

  void _updateSnapshot(QrCameraSnapshot next) {
    if (_isDisposed || _snapshot.value == next) return;
    _snapshot.value = next;
  }

  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) {
    _desiredActive = isActive;
    final controller = _ensureController();
    return _MobileScannerPreviewFrame(
      controller: controller,
      onRetryCamera: () => setCameraActive(true),
      onDetect: (capture) {
        final raw = capture.barcodes
            .map((b) => b.rawValue?.trim())
            .whereType<String>()
            .firstWhere((v) => v.isNotEmpty, orElse: () => '');
        if (raw.isEmpty) return;

        final now = DateTime.now();
        if (_lastDetectedRaw == raw &&
            _lastDetectedAt != null &&
            now.difference(_lastDetectedAt!) < const Duration(seconds: 3)) {
          return;
        }
        _lastDetectedRaw = raw;
        _lastDetectedAt = now;
        onQrDetected(raw);
      },
    );
  }

  @override
  Future<void> setCameraActive(bool active) async {
    if (_isDisposed) return;
    if (!active) {
      await stopCamera();
      return;
    }

    _desiredActive = true;
    _pendingStopAfterStart = false;

    final controller = _controller;
    if (controller == null) return;
    if (controller.value.isRunning || controller.value.isStarting) {
      _syncControllerSnapshot();
      return;
    }

    try {
      await controller.start();
    } on MobileScannerException {
      // Permission / initialization errors surface cleanly in controller.value.error.
    } finally {
      _syncControllerSnapshot();
    }
  }

  @override
  Future<void> stopCamera() async {
    if (_isDisposed) return;
    _desiredActive = false;

    final controller = _controller;
    if (controller == null) {
      _updateSnapshot(const QrCameraSnapshot(status: QrCameraStatus.stopped));
      return;
    }

    if (controller.value.isStarting) {
      _pendingStopAfterStart = true;
      return;
    }

    if (!controller.value.isRunning) {
      if (!controller.value.hasCameraPermission &&
          controller.value.error != null) {
        _syncControllerSnapshot();
      } else {
        _updateSnapshot(const QrCameraSnapshot(status: QrCameraStatus.stopped));
      }
      return;
    }

    if (_stopInFlight) return;
    _stopInFlight = true;
    try {
      await controller.stop();
    } on MobileScannerException {
      // Controller may already be stopping or unattached during teardown.
    } finally {
      _stopInFlight = false;
      if (!_isDisposed) {
        if (controller.value.error != null) {
          _syncControllerSnapshot();
        } else {
          _updateSnapshot(const QrCameraSnapshot(status: QrCameraStatus.stopped));
        }
      }
    }
  }

  @override
  Future<void> toggleTorch() async {
    if (_isDisposed) return;
    final controller = _controller;
    if (controller == null || !controller.value.isRunning) return;
    try {
      await controller.toggleTorch();
    } on MobileScannerException {
      // Torch hardware may be unavailable or transitioning cleanly.
    }
  }

  @override
  Future<String?> pickAndDecodeGalleryQr() async {
    final extracted = await pickAndExtractGalleryImage();
    if (extracted == null) return null;
    if (extracted.qrRaw != null && extracted.qrRaw!.isNotEmpty) {
      return extracted.qrRaw;
    }
    final candidate = extracted.extractedTextResult?.primaryCandidate;
    if (candidate != null && candidate.isPayableUpiCandidate) {
      return candidate.normalizedUri;
    }
    return '';
  }

  @override
  Future<String?> decodeImageFile(String path) async {
    final extracted = await extractFromImageFile(path);
    if (extracted.qrRaw != null && extracted.qrRaw!.isNotEmpty) {
      return extracted.qrRaw;
    }
    final candidate = extracted.extractedTextResult?.primaryCandidate;
    if (candidate != null && candidate.isPayableUpiCandidate) {
      return candidate.normalizedUri;
    }
    return '';
  }

  @override
  Future<ImageExtractionResult?> pickAndExtractGalleryImage() async {
    final file = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (file == null) {
      return null;
    }
    return extractFromImageFile(file.path);
  }

  @override
  Future<ImageExtractionResult> extractFromImageFile(String path) {
    final pipeline = _customImagePipeline ??
        ImageIntelligencePipeline(
          nativeQrDecoder: MobileScannerNativeQrDecoder(
            controller: _ensureController(),
          ),
        );
    return pipeline.extractFromFile(path, preferOcr: false);
  }

  @override
  Future<String?> retrieveLostGalleryQr() async {
    final response = await _imagePicker.retrieveLostData();
    if (response.isEmpty) {
      return null;
    }
    final files = response.files;
    final recovered =
        (files != null && files.isNotEmpty) ? files.first : response.file;
    if (recovered == null) {
      return null;
    }
    return decodeImageFile(recovered.path);
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_syncControllerSnapshot);
    if (controller != null) {
      unawaited(controller.dispose());
    }
    _snapshot.dispose();
  }
}

final qrScanGatewayProvider = Provider.autoDispose<QrScanGateway>((ref) {
  final gateway = MobileScannerQrGateway();
  ref.onDispose(gateway.dispose);
  return gateway;
});

enum _ScannerPauseReason {
  inactivityTimeout,
  backgrounded,
  typingPasteLink,
  pickingGallery,
  routeOrTabHidden,
}

/// Lifecycle-aware QR scanner surface enforcing a strict 10-second inactivity
/// shutoff and immediate sensor stop across all non-scanning states.
class QrScannerPanel extends StatefulWidget {
  const QrScannerPanel({
    super.key,
    required this.gateway,
    required this.isRouteVisible,
    required this.isBusyAnalyzing,
    required this.isGalleryPicking,
    required this.pasteFocusNode,
    required this.onQrDetected,
    this.idleDuration = const Duration(seconds: 10),
    this.showFloatingChrome = false,
    this.onClose,
    this.onGalleryPressed,
    this.onPastePressed,
  });

  final QrScanGateway gateway;
  final bool isRouteVisible;
  final bool isBusyAnalyzing;
  final bool isGalleryPicking;
  final FocusNode pasteFocusNode;
  final void Function(String rawValue) onQrDetected;
  final Duration idleDuration;
  final bool showFloatingChrome;
  final VoidCallback? onClose;
  final VoidCallback? onGalleryPressed;
  final VoidCallback? onPastePressed;

  @override
  State<QrScannerPanel> createState() => _QrScannerPanelState();
}

class _QrScannerPanelState extends State<QrScannerPanel>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  Timer? _idleTimer;
  late int _secondsRemaining;

  _ScannerPauseReason? _pauseReason;
  bool _idleTimedOut = false;
  bool _pausedByLifecycle = false;
  bool _isBackgrounded = false;
  bool _lastCanRunCamera = false;
  bool _snappingLock = false;

  QrScannerLifecycleAdapter? get _lifecycleAdapter {
    final gateway = widget.gateway;
    if (gateway case final QrScannerLifecycleAdapter adapter) {
      return adapter;
    }
    return null;
  }

  bool get _canAttemptCamera =>
      widget.isRouteVisible &&
      !widget.isBusyAnalyzing &&
      !widget.isGalleryPicking &&
      !widget.pasteFocusNode.hasFocus &&
      !_isBackgrounded &&
      !_idleTimedOut &&
      !_pausedByLifecycle &&
      _pauseReason == null;

  @override
  void initState() {
    super.initState();
    _secondsRemaining = widget.idleDuration.inSeconds;
    WidgetsBinding.instance.addObserver(this);
    widget.pasteFocusNode.addListener(_onPasteFocusChanged);
    _lifecycleAdapter?.cameraSnapshot.addListener(_onCameraSnapshotChanged);

    _lastCanRunCamera = _canAttemptCamera;
    if (_canAttemptCamera) {
      _activateCameraAndTimerIfReady();
    }
  }

  @override
  void didUpdateWidget(covariant QrScannerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.gateway != widget.gateway) {
      if (oldWidget.gateway case final QrScannerLifecycleAdapter oldAdapter) {
        oldAdapter.cameraSnapshot.removeListener(_onCameraSnapshotChanged);
      }
      _lifecycleAdapter?.cameraSnapshot.addListener(_onCameraSnapshotChanged);
    }

    if (oldWidget.pasteFocusNode != widget.pasteFocusNode) {
      oldWidget.pasteFocusNode.removeListener(_onPasteFocusChanged);
      widget.pasteFocusNode.addListener(_onPasteFocusChanged);
    }

    // Leaving tab / pushing route above Scan.
    if (oldWidget.isRouteVisible && !widget.isRouteVisible) {
      _pauseForNonScanning(_ScannerPauseReason.routeOrTabHidden);
      return;
    }

    // Returning to Scan tab or popping Verdict/Dossier.
    if (!oldWidget.isRouteVisible && widget.isRouteVisible) {
      if (_pauseReason == _ScannerPauseReason.routeOrTabHidden &&
          !_idleTimedOut &&
          !_pausedByLifecycle &&
          !widget.pasteFocusNode.hasFocus &&
          !widget.isGalleryPicking &&
          !widget.isBusyAnalyzing) {
        _pauseReason = null;
      }
    }

    // Opening Gallery picker stops camera immediately.
    if (!oldWidget.isGalleryPicking && widget.isGalleryPicking) {
      _pauseForNonScanning(_ScannerPauseReason.pickingGallery);
      return;
    }

    // Stopping while analysis/navigation is in-flight.
    if (!oldWidget.isBusyAnalyzing && widget.isBusyAnalyzing) {
      _pauseForNonScanning(_ScannerPauseReason.routeOrTabHidden);
      return;
    }

    if (oldWidget.isBusyAnalyzing &&
        !widget.isBusyAnalyzing &&
        widget.isRouteVisible &&
        _pauseReason == _ScannerPauseReason.routeOrTabHidden &&
        !_idleTimedOut &&
        !_pausedByLifecycle) {
      _pauseReason = null;
    }

    final nextCanRun = _canAttemptCamera;
    if (nextCanRun != _lastCanRunCamera) {
      _lastCanRunCamera = nextCanRun;
      if (nextCanRun) {
        _activateCameraAndTimerIfReady();
      } else {
        unawaited(_stopGatewayCamera());
        _cancelIdleTimer();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _isBackgrounded = true;
      _cancelIdleTimer();

      final snapshot = _lifecycleAdapter?.cameraSnapshot.value;
      if (snapshot == null || !snapshot.hasError) {
        _pausedByLifecycle = true;
        if (!_idleTimedOut) {
          _pauseReason = _ScannerPauseReason.backgrounded;
        }
      }
      _lastCanRunCamera = false;
      unawaited(_stopGatewayCamera());
      if (mounted) {
        setState(() {});
      }
    } else if (state == AppLifecycleState.resumed) {
      _isBackgrounded = false;
      // Intentionally remain paused with "Tap to Resume" if backgrounded or timed out.
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _onPasteFocusChanged() {
    if (!mounted) return;
    if (widget.pasteFocusNode.hasFocus) {
      _pauseForNonScanning(_ScannerPauseReason.typingPasteLink);
    } else if (_canAttemptCamera && !_lastCanRunCamera) {
      setState(_activateCameraAndTimerIfReady);
    }
  }

  void _onCameraSnapshotChanged() {
    if (!mounted) return;
    final snapshot = _lifecycleAdapter?.cameraSnapshot.value;
    if (snapshot == null) return;

    if (snapshot.hasError) {
      // Never run the idle timer loop while camera permission is denied or errored.
      _cancelIdleTimer();
      setState(() {});
      return;
    }

    if (snapshot.status == QrCameraStatus.running && _canAttemptCamera) {
      if (_idleTimer == null) {
        _startIdleTimer();
      }
      setState(() {});
    } else if (snapshot.status == QrCameraStatus.stopped) {
      _cancelIdleTimer();
      setState(() {});
    }
  }

  void _pauseForNonScanning(_ScannerPauseReason reason) {
    _cancelIdleTimer();
    if (!_idleTimedOut) {
      _pauseReason = reason;
    }
    _lastCanRunCamera = false;
    unawaited(_stopGatewayCamera());
    if (mounted) {
      setState(() {});
    }
  }

  void _activateCameraAndTimerIfReady() {
    _lastCanRunCamera = true;
    unawaited(widget.gateway.setCameraActive(true));
    final adapter = _lifecycleAdapter;
    if (adapter == null) {
      // Stateless test stub without hardware snapshot starts countdown immediately.
      _startIdleTimer();
    } else if (adapter.cameraSnapshot.value.status == QrCameraStatus.running) {
      _startIdleTimer();
    }
  }

  Future<void> _stopGatewayCamera() async {
    final adapter = _lifecycleAdapter;
    if (adapter != null) {
      await adapter.stopCamera();
    } else {
      await widget.gateway.setCameraActive(false);
    }
  }

  void _startIdleTimer() {
    _idleTimer?.cancel();
    _secondsRemaining = widget.idleDuration.inSeconds;
    _idleTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_secondsRemaining <= 1) {
        timer.cancel();
        _idleTimer = null;
        _onIdleTimeout();
        return;
      }

      setState(() {
        _secondsRemaining--;
      });
    });
  }

  void _cancelIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  void _onIdleTimeout() {
    if (!mounted) return;
    _idleTimedOut = true;
    _pauseReason = _ScannerPauseReason.inactivityTimeout;
    _lastCanRunCamera = false;
    unawaited(_stopGatewayCamera());
    setState(() {
      _secondsRemaining = 0;
    });
  }

  void _resetTimerOnUserActivity() {
    if (!mounted || !_canAttemptCamera) return;
    final adapter = _lifecycleAdapter;
    if (adapter != null &&
        adapter.cameraSnapshot.value.status != QrCameraStatus.running) {
      return;
    }
    setState(() {
      _secondsRemaining = widget.idleDuration.inSeconds;
    });
    _startIdleTimer();
  }

  void _onTapToResume() {
    if (!mounted) return;
    if (widget.pasteFocusNode.hasFocus) {
      widget.pasteFocusNode.unfocus();
    }
    setState(() {
      _idleTimedOut = false;
      _pausedByLifecycle = false;
      _pauseReason = null;
      _secondsRemaining = widget.idleDuration.inSeconds;
    });
    if (_canAttemptCamera) {
      _activateCameraAndTimerIfReady();
    }
  }

  void _handleQrDetected(String rawValue) {
    if (!mounted) return;
    // Trigger crisp inward bracket snap, stop camera, and forward QR payload.
    setState(() => _snappingLock = true);
    _pauseForNonScanning(_ScannerPauseReason.routeOrTabHidden);
    widget.onQrDetected(rawValue);
  }

  @override
  void dispose() {
    _cancelIdleTimer();
    WidgetsBinding.instance.removeObserver(this);
    widget.pasteFocusNode.removeListener(_onPasteFocusChanged);
    _lifecycleAdapter?.cameraSnapshot.removeListener(_onCameraSnapshotChanged);
    super.dispose();
  }

  String _pausedMessage() {
    if (_idleTimedOut || _pauseReason == _ScannerPauseReason.inactivityTimeout) {
      return 'Camera paused after 10s';
    }
    return switch (_pauseReason) {
      _ScannerPauseReason.typingPasteLink =>
        'Camera paused while typing UPI link',
      _ScannerPauseReason.backgrounded =>
        'Camera paused while app was in background',
      _ScannerPauseReason.pickingGallery =>
        'Camera paused while picking from gallery',
      _ => 'Camera paused',
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isPaused = !_canAttemptCamera;
    final adapter = _lifecycleAdapter;
    final snapshot = adapter?.cameraSnapshot.value;
    final isCameraRunning = adapter == null
        ? !isPaused
        : snapshot?.status == QrCameraStatus.running;
    final showCountdownPill =
        !isPaused &&
        isCameraRunning &&
        _idleTimer != null &&
        _secondsRemaining > 0 &&
        _secondsRemaining <= 5;
    final safeTop = MediaQuery.paddingOf(context).top;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    final Widget coreSurface = isPaused
        ? _CameraPausedCard(
            message: _pausedMessage(),
            onResume: _onTapToResume,
          )
        : Listener(
            key: const Key('scanner_live_surface'),
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _resetTimerOnUserActivity(),
            child: ColoredBox(
              color: Colors.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.gateway.buildCameraPreview(
                    isActive: _canAttemptCamera,
                    onQrDetected: _handleQrDetected,
                  ),
                  IgnorePointer(
                    child: AnimatedPadding(
                      duration: const Duration(milliseconds: 160),
                      curve: AppMotion.crispCurve,
                      padding: EdgeInsets.all(_snappingLock ? 18 : 0),
                      child: const CustomPaint(
                        painter: _LiveCornerBracketsPainter(),
                      ),
                    ),
                  ),
                  if (!widget.showFloatingChrome) ...[
                    if (showCountdownPill)
                      Positioned(
                        top: 12,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: _ScannerStatusPill(
                            pillKey: const Key('scanner_autosleep_pill'),
                            label: 'Auto-sleep in ${_secondsRemaining}s',
                            isCountdown: true,
                          ),
                        ),
                      ),
                    if (adapter != null &&
                        snapshot != null &&
                        snapshot.status == QrCameraStatus.running &&
                        snapshot.torchAvailable)
                      Positioned(
                        top: 12,
                        right: 12,
                        child: _ScannerCircleButton(
                          buttonKey: const Key('scanner_torch_button'),
                          icon: snapshot.torchEnabled
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          tooltip: 'Flash',
                          onTap: () {
                            _resetTimerOnUserActivity();
                            unawaited(adapter.toggleTorch());
                          },
                        ),
                      ),
                  ],
                ],
              ),
            ),
          );

    if (!widget.showFloatingChrome) {
      return SizedBox(
        height: 236,
        width: double.infinity,
        child: coreSurface,
      );
    }

    final countdownFraction = showCountdownPill
        ? (_secondsRemaining / 5.0).clamp(0.0, 1.0)
        : 0.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        coreSurface,
        // Top floating circular controls & compact center status pill
        Positioned(
          top: safeTop + 12,
          left: 16,
          right: 16,
          child: Row(
            children: [
              _ScannerCircleButton(
                buttonKey: const Key('scanner_close_button'),
                icon: Icons.close_rounded,
                tooltip: 'Close scanner',
                onTap: () {
                  _pauseForNonScanning(_ScannerPauseReason.routeOrTabHidden);
                  widget.onClose?.call();
                },
              ),
              Expanded(
                child: Center(
                  child: _ScannerStatusPill(
                    pillKey: showCountdownPill
                        ? const Key('scanner_autosleep_pill')
                        : const Key('scanner_status_pill'),
                    label: showCountdownPill
                        ? 'Auto-sleep in ${_secondsRemaining}s'
                        : (isPaused ? 'Paused' : 'Scanning…'),
                    isCountdown: showCountdownPill,
                  ),
                ),
              ),
              if (adapter != null &&
                  snapshot != null &&
                  snapshot.status == QrCameraStatus.running &&
                  snapshot.torchAvailable)
                _ScannerCircleButton(
                  buttonKey: const Key('scanner_torch_button'),
                  icon: snapshot.torchEnabled
                      ? Icons.flash_on_rounded
                      : Icons.flash_off_rounded,
                  tooltip: 'Flash',
                  onTap: () {
                    _resetTimerOnUserActivity();
                    unawaited(adapter.toggleTorch());
                  },
                )
              else
                const SizedBox(width: 44, height: 44),
            ],
          ),
        ),
        // Bottom floating 3-slot #121212 pill dock [Gallery | Shutter Ring | Paste]
        Positioned(
          left: 24,
          right: 24,
          bottom: safeBottom + 20,
          child: Center(
            child: Container(
              key: const Key('scanner_bottom_dock'),
              height: 66,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: AppColors.ink,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const Key('scanner_dock_gallery_button'),
                    tooltip: 'Gallery image',
                    onPressed: widget.isGalleryPicking || widget.isBusyAnalyzing
                        ? null
                        : () {
                            _pauseForNonScanning(
                              _ScannerPauseReason.pickingGallery,
                            );
                            widget.onGalleryPressed?.call();
                          },
                    icon: const Icon(
                      Icons.photo_library_outlined,
                      color: AppColors.card,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  GestureDetector(
                    key: const Key('scanner_shutter_button'),
                    onTap: () {
                      if (isPaused) {
                        _onTapToResume();
                      } else {
                        _resetTimerOnUserActivity();
                      }
                    },
                    child: SizedBox(
                      width: 50,
                      height: 50,
                      child: CustomPaint(
                        painter: _ShutterCountdownRingPainter(
                          countdownFraction: countdownFraction,
                          isPaused: isPaused,
                        ),
                        child: Center(
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: const BoxDecoration(
                              color: AppColors.card,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              isPaused
                                  ? Icons.play_arrow_rounded
                                  : Icons.qr_code_scanner_rounded,
                              size: 20,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  IconButton(
                    key: const Key('scanner_dock_paste_button'),
                    tooltip: 'Paste link or ID',
                    onPressed: widget.isBusyAnalyzing
                        ? null
                        : () {
                            _pauseForNonScanning(
                              _ScannerPauseReason.typingPasteLink,
                            );
                            widget.onPastePressed?.call();
                          },
                    icon: const Icon(
                      Icons.content_paste_rounded,
                      color: AppColors.card,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ScannerCircleButton extends StatelessWidget {
  const _ScannerCircleButton({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card.withValues(alpha: 0.94),
      shape: const CircleBorder(
        side: BorderSide(color: AppColors.hairline),
      ),
      child: InkWell(
        key: buttonKey,
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 20, color: AppColors.ink),
          ),
        ),
      ),
    );
  }
}

class _ScannerStatusPill extends StatelessWidget {
  const _ScannerStatusPill({
    required this.pillKey,
    required this.label,
    this.isCountdown = false,
  });

  final Key pillKey;
  final String label;
  final bool isCountdown;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: pillKey,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.card.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isCountdown ? AppColors.accent : AppColors.hairline,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: isCountdown ? AppColors.accent : AppColors.safeText,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppText.mono(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShutterCountdownRingPainter extends CustomPainter {
  const _ShutterCountdownRingPainter({
    required this.countdownFraction,
    required this.isPaused,
  });

  final double countdownFraction;
  final bool isPaused;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 2;

    final trackPaint = Paint()
      ..color = AppColors.card.withValues(alpha: isPaused ? 0.35 : 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, radius, trackPaint);

    if (countdownFraction > 0) {
      final arcPaint = Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -1.57079632679,
        6.28318530718 * countdownFraction,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ShutterCountdownRingPainter oldDelegate) {
    return oldDelegate.countdownFraction != countdownFraction ||
        oldDelegate.isPaused != isPaused;
  }
}

class _LiveCornerBracketsPainter extends CustomPainter {
  const _LiveCornerBracketsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const arm = 26.0;
    const cornerRadius = 14.0;
    final boxSize = (size.width < size.height ? size.width : size.height) * 0.62;
    final clampedSize = boxSize.clamp(140.0, 260.0);
    final left = (size.width - clampedSize) / 2;
    final top = (size.height - clampedSize) / 2;
    final right = left + clampedSize;
    final bottom = top + clampedSize;

    final bracketPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.94)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    final path = Path()
      // Top-left
      ..moveTo(left, top + arm)
      ..lineTo(left, top + cornerRadius)
      ..arcToPoint(
        Offset(left + cornerRadius, top),
        radius: const Radius.circular(cornerRadius),
      )
      ..lineTo(left + arm, top)
      // Top-right
      ..moveTo(right - arm, top)
      ..lineTo(right - cornerRadius, top)
      ..arcToPoint(
        Offset(right, top + cornerRadius),
        radius: const Radius.circular(cornerRadius),
      )
      ..lineTo(right, top + arm)
      // Bottom-left
      ..moveTo(left, bottom - arm)
      ..lineTo(left, bottom - cornerRadius)
      ..arcToPoint(
        Offset(left + cornerRadius, bottom),
        radius: const Radius.circular(cornerRadius),
        clockwise: false,
      )
      ..lineTo(left + arm, bottom)
      // Bottom-right
      ..moveTo(right - arm, bottom)
      ..lineTo(right - cornerRadius, bottom)
      ..arcToPoint(
        Offset(right, bottom - cornerRadius),
        radius: const Radius.circular(cornerRadius),
        clockwise: false,
      )
      ..lineTo(right, bottom - arm);

    canvas.drawPath(path, bracketPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CameraPausedCard extends StatelessWidget {
  const _CameraPausedCard({
    required this.message,
    required this.onResume,
  });

  final String message;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('scanner_paused_card'),
      color: AppColors.canvas.withValues(alpha: 0.92),
      child: InkWell(
        onTap: onResume,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: const Icon(
                    Icons.videocam_off_outlined,
                    size: 24,
                    color: AppColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  key: const Key('scanner_asleep_pill'),
                  textAlign: TextAlign.center,
                  style: AppText.sans(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  key: const Key('scanner_resume_button'),
                  onPressed: onResume,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.ink,
                    foregroundColor: AppColors.card,
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: Text(
                    'Tap to resume',
                    style: AppText.sans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.card,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileScannerPreviewFrame extends StatelessWidget {
  const _MobileScannerPreviewFrame({
    required this.controller,
    required this.onDetect,
    required this.onRetryCamera,
  });

  final MobileScannerController controller;
  final void Function(BarcodeCapture capture) onDetect;
  final VoidCallback onRetryCamera;

  @override
  Widget build(BuildContext context) {
    return MobileScanner(
      controller: controller,
      onDetect: onDetect,
      tapToFocus: true,
      useAppLifecycleState: false,
      placeholderBuilder: (context) => Container(
        color: AppColors.subtleSurface,
        alignment: Alignment.center,
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(height: 8),
            Text(
              'Starting camera...',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
      errorBuilder: (context, error) {
        final isDenied =
            error.errorCode == MobileScannerErrorCode.permissionDenied;
        return Container(
          color: AppColors.subtleSurface,
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isDenied
                    ? Icons.no_photography_outlined
                    : Icons.videocam_off_outlined,
                size: 32,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 8),
              Text(
                isDenied
                    ? 'Camera permission is denied. Enable it in settings or use Gallery QR / Paste Link below.'
                    : 'Camera preview unavailable (${error.errorCode.name}). Use Gallery QR or Paste Link below.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: onRetryCamera,
                child: const Text('Retry Camera'),
              ),
            ],
          ),
        );
      },
    );
  }
}
