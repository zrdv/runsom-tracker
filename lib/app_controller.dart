import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models/app_data.dart';
import 'models/workout.dart';
import 'services/native_bridge.dart';

class AppController extends ChangeNotifier {
  AppController(this.bridge);

  final NativeBridge bridge;
  AppData data = AppData.initial();
  ActiveWorkout? activeWorkout;
  String? startupMessage;
  bool busy = false;
  bool _syncing = false;
  Timer? _ticker;
  DateTime _nextSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _fastPollingUntil = DateTime.fromMillisecondsSinceEpoch(0);

  bool get isConfigured => data.settings.isConfigured;

  List<Workout> get activities {
    final items = [...data.activities];
    items.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return items;
  }

  Workout? get latestActivity => activities.firstOrNull;

  bool get hasUnfinishedSync => data.activities.any((item) => !item.isTerminal);

  bool get hasPollableSync => data.activities.any(
    (item) => !item.isTerminal && item.lastDeliveryError != 'unauthorized',
  );

  int get discardedOnDisconnectCount => data.activities
      .where((item) => item.deliveryStatus != DeliveryStatus.complete)
      .length;

  Future<void> initialize() async {
    try {
      await _loadData();
      activeWorkout = await bridge.getActiveWorkout();
      startupMessage = await bridge.consumeStartupMessage();
      if (isConfigured) unawaited(syncNow());
    } on PlatformException {
      startupMessage =
          'Не удалось прочитать защищённое хранилище. Данные не были изменены.';
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) async {
      await refreshActiveWorkout();
      await _pollIfNeeded();
    });
  }

  Future<void> _loadData() async {
    final raw = await bridge.loadEncryptedData();
    if (raw != null && raw.isNotEmpty) {
      data = AppData.fromJson(
        Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
    }
  }

  Future<void> refreshFromStorage() async {
    await _loadData();
    await refreshActiveWorkout();
    final message = await bridge.consumeStartupMessage();
    if (message != null) startupMessage = message;
    notifyListeners();
    if (isConfigured) unawaited(syncNow());
  }

  Future<void> refreshActiveWorkout() async {
    try {
      final next = await bridge.getActiveWorkout();
      final changed =
          next?.activeSeconds != activeWorkout?.activeSeconds ||
          next?.isPaused != activeWorkout?.isPaused ||
          next?.steps != activeWorkout?.steps ||
          (next == null) != (activeWorkout == null);
      activeWorkout = next;
      if (changed) notifyListeners();
    } on PlatformException {
      // The next lifecycle refresh reconnects to the Android service.
    }
  }

  Future<ConnectionCheckResult> saveConnection(
    String serverUrl,
    String token,
  ) async {
    var normalizedUrl = serverUrl.trim();
    while (normalizedUrl.endsWith('/')) {
      normalizedUrl = normalizedUrl.substring(0, normalizedUrl.length - 1);
    }
    final uri = Uri.tryParse(normalizedUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return const ConnectionCheckResult(
        status: ConnectionCheckStatus.invalidAddress,
      );
    }
    final normalizedToken = token.trim();
    final ConnectionCheckResult check;
    try {
      check = await bridge.checkConnection(normalizedUrl, normalizedToken);
    } on PlatformException catch (error) {
      return ConnectionCheckResult(
        status: ConnectionCheckStatus.unavailable,
        technicalMessage: error.message,
      );
    }
    if (!check.isSuccess) return check;
    data = data.copyWith(
      settings: data.settings.copyWith(
        serverUrl: normalizedUrl,
        apiToken: normalizedToken,
        isAuthorized: true,
      ),
    );
    await _persist();
    notifyListeners();
    await bridge.scheduleUpload();
    unawaited(syncNow());
    return check;
  }

  Future<bool> disconnectConnection() async {
    if (activeWorkout != null) return false;
    final raw = await bridge.disconnectConnection();
    if (raw == null || raw.isEmpty) return false;
    data = AppData.fromJson(Map<String, Object?>.from(jsonDecode(raw) as Map));
    notifyListeners();
    return true;
  }

  Future<void> updateVibration(bool enabled) async {
    data = data.copyWith(
      settings: data.settings.copyWith(vibrationEnabled: enabled),
    );
    await _persist();
    notifyListeners();
  }

  Future<bool> ensureStartPermissions() async {
    if (!await bridge.hasNotificationPermission()) {
      if (!await bridge.requestNotificationPermission()) return false;
    }
    await bridge.requestActivityPermission();
    return true;
  }

  Future<bool> hasBatteryExemption() => bridge.isIgnoringBatteryOptimizations();

  Future<void> openBatterySettings() => bridge.openBatterySettings();

  Future<void> startWorkout() async {
    busy = true;
    notifyListeners();
    try {
      await bridge.startWorkout(_uuidV4());
      activeWorkout = await bridge.getActiveWorkout();
      await _vibrate(HapticFeedback.mediumImpact);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> togglePause() async {
    final workout = activeWorkout;
    if (workout == null) return;
    if (workout.isPaused) {
      await bridge.resumeWorkout();
      await _vibrate(HapticFeedback.mediumImpact);
    } else {
      await bridge.pauseWorkout();
      await _vibrate(HapticFeedback.lightImpact);
      await _vibrate(HapticFeedback.lightImpact);
    }
    await refreshActiveWorkout();
  }

  Future<bool> finishWorkout() async {
    final result = await bridge.finishWorkout();
    activeWorkout = null;
    if (result == null || result.activeSeconds < 600) {
      await bridge.cancelWorkout();
      notifyListeners();
      return false;
    }

    final activity = Workout(
      id: result.id,
      startedAt: result.startedAt,
      endedAt: result.endedAt,
      activeDurationSeconds: result.activeSeconds,
      totalDurationSeconds: result.totalSeconds,
      steps: result.steps,
      pauses: result.pauses,
      deviceTimezone: result.deviceTimezone,
    );
    data = data.copyWith(activities: [activity, ...data.activities]);
    await _persist();
    await _vibrate(HapticFeedback.heavyImpact);
    notifyListeners();

    _fastPollingUntil = DateTime.now().add(const Duration(seconds: 10));
    await bridge.scheduleUpload();
    unawaited(syncNow());
    return true;
  }

  Future<void> retryLatest() async {
    final activity = latestActivity;
    if (activity == null) return;
    await bridge.retryActivity(activity.id);
    await _loadData();
    notifyListeners();
    await bridge.scheduleUpload();
    _fastPollingUntil = DateTime.now().add(const Duration(seconds: 10));
    await syncNow();
  }

  Future<void> syncNow() async {
    if (_syncing || !isConfigured || !hasUnfinishedSync) return;
    _syncing = true;
    notifyListeners();
    try {
      final raw = await bridge.syncActivities();
      if (raw != null && raw.isNotEmpty) {
        data = AppData.fromJson(
          Map<String, Object?>.from(jsonDecode(raw) as Map),
        );
      }
    } on PlatformException {
      // The activity remains on disk and JobScheduler will retry delivery.
    } finally {
      _syncing = false;
      _nextSyncAt = DateTime.now().add(
        DateTime.now().isBefore(_fastPollingUntil)
            ? const Duration(seconds: 1)
            : const Duration(seconds: 5),
      );
      notifyListeners();
    }
  }

  Future<void> _pollIfNeeded() async {
    if (!hasPollableSync || DateTime.now().isBefore(_nextSyncAt)) return;
    await syncNow();
  }

  void clearStartupMessage() {
    startupMessage = null;
    notifyListeners();
  }

  Future<void> _persist() =>
      bridge.saveEncryptedData(jsonEncode(data.toJson()));

  Future<void> _vibrate(Future<void> Function() callback) async {
    if (data.settings.vibrationEnabled) await callback();
  }

  String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((item) => item.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
