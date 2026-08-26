import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models/app_data.dart';
import 'models/activity_history.dart';
import 'models/wallet_balance.dart';
import 'models/workout.dart';
import 'services/native_bridge.dart';

class HistoryRequestException implements Exception {
  const HistoryRequestException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AppController extends ChangeNotifier {
  AppController(this.bridge);

  final NativeBridge bridge;
  AppData data = AppData.initial();
  ActiveWorkout? activeWorkout;
  String? startupMessage;
  bool busy = false;
  bool historyLoading = false;
  bool historyLoadingMore = false;
  String? historyError;
  bool walletLoading = false;
  String? walletError;
  bool _syncing = false;
  bool _walletRefreshPending = false;
  Timer? _ticker;
  DateTime _nextSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _fastPollingUntil = DateTime.fromMillisecondsSinceEpoch(0);

  bool get isConfigured => data.settings.isConfigured;

  WalletBalance? get walletBalance =>
      data.walletCache.matchesServer(data.settings.serverUrl)
      ? data.walletCache.balance
      : null;

  DateTime? get walletUpdatedAt =>
      data.walletCache.matchesServer(data.settings.serverUrl)
      ? data.walletCache.updatedAt
      : null;

  List<ActivityHistoryItem> get historyActivities =>
      data.historyCache.matchesServer(data.settings.serverUrl)
      ? data.historyCache.activities
      : const [];

  DateTime? get historyUpdatedAt =>
      data.historyCache.matchesServer(data.settings.serverUrl)
      ? data.historyCache.updatedAt
      : null;

  bool get historyHasNext =>
      data.historyCache.matchesServer(data.settings.serverUrl) &&
      data.historyCache.hasNext;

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
    final paidBefore = _paidLocalActivityIds();
    await _loadData();
    final becamePaid = _hasNewPaidLocalActivity(paidBefore);
    await refreshActiveWorkout();
    final message = await bridge.consumeStartupMessage();
    if (message != null) startupMessage = message;
    notifyListeners();
    if (isConfigured) unawaited(syncNow());
    if (becamePaid) unawaited(refreshWallet());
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
      historyCache: data.historyCache.matchesServer(normalizedUrl)
          ? data.historyCache
          : const ActivityHistoryCache(),
      walletCache: data.walletCache.matchesServer(normalizedUrl)
          ? data.walletCache
          : const WalletBalanceCache(),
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
    walletError = null;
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
    final paidBefore = _paidLocalActivityIds();
    var becamePaid = false;
    _syncing = true;
    notifyListeners();
    try {
      final raw = await bridge.syncActivities();
      if (raw != null && raw.isNotEmpty) {
        data = AppData.fromJson(
          Map<String, Object?>.from(jsonDecode(raw) as Map),
        );
        becamePaid = _hasNewPaidLocalActivity(paidBefore);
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
      if (becamePaid) unawaited(refreshWallet());
    }
  }

  Future<bool> refreshWallet() async {
    if (!isConfigured) return false;
    if (walletLoading) {
      _walletRefreshPending = true;
      return false;
    }
    final requestedServer = data.settings.serverUrl;
    walletLoading = true;
    walletError = null;
    notifyListeners();
    try {
      final response = await bridge.fetchWalletBalance();
      final json = await _decodeApiResponse(
        response,
        notFoundMessage: 'Endpoint баланса не найден. Проверьте версию Runsom.',
      );
      final WalletBalance balance;
      try {
        balance = WalletBalance.fromJson(json);
      } on Object {
        throw const HistoryRequestException(
          'Сервер вернул баланс в неизвестном формате.',
        );
      }
      if (balance.currency != 'RUB') {
        throw HistoryRequestException(
          'Runsom вернул неподдерживаемую валюту: ${balance.currency}.',
        );
      }
      if (!isConfigured || data.settings.serverUrl != requestedServer) {
        return false;
      }
      data = data.copyWith(
        walletCache: WalletBalanceCache(
          serverUrl: data.settings.serverUrl,
          balance: balance,
          updatedAt: DateTime.now(),
        ),
      );
      await _persist();
      return true;
    } on HistoryRequestException catch (error) {
      walletError = error.message;
      return false;
    } finally {
      walletLoading = false;
      notifyListeners();
      if (_walletRefreshPending) {
        _walletRefreshPending = false;
        unawaited(refreshWallet());
      }
    }
  }

  Future<void> refreshHistory() async {
    if (!isConfigured || historyLoading) return;
    historyLoading = true;
    historyError = null;
    notifyListeners();
    try {
      final previousOutcomes = {
        for (final item in historyActivities) item.id: item.outcome,
      };
      final page = await _fetchHistoryPage(1);
      final becamePaid = page.activities.any(
        (item) =>
            item.outcome == ActivityOutcome.paid &&
            previousOutcomes[item.id] != null &&
            previousOutcomes[item.id] != ActivityOutcome.paid,
      );
      final oldItems = historyActivities;
      final freshIds = page.activities.map((item) => item.id).toSet();
      final merged = [
        ...page.activities,
        ...oldItems.where((item) => !freshIds.contains(item.id)),
      ];
      final oldNextPage =
          data.historyCache.matchesServer(data.settings.serverUrl)
          ? data.historyCache.nextPage
          : 1;
      data = data.copyWith(
        historyCache: ActivityHistoryCache(
          serverUrl: data.settings.serverUrl,
          activities: merged,
          details: data.historyCache.matchesServer(data.settings.serverUrl)
              ? data.historyCache.details
              : const {},
          updatedAt: DateTime.now(),
          nextPage: oldNextPage > 1 ? oldNextPage : 2,
          hasNext: page.hasNext,
        ),
      );
      await _persist();
      if (becamePaid) unawaited(refreshWallet());
    } on HistoryRequestException catch (error) {
      historyError = error.message;
    } finally {
      historyLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadMoreHistory() async {
    if (!isConfigured ||
        historyLoading ||
        historyLoadingMore ||
        !historyHasNext) {
      return;
    }
    historyLoadingMore = true;
    notifyListeners();
    try {
      final cache = data.historyCache;
      final page = await _fetchHistoryPage(cache.nextPage);
      final ids = cache.activities.map((item) => item.id).toSet();
      final merged = [
        ...cache.activities,
        ...page.activities.where((item) => ids.add(item.id)),
      ];
      data = data.copyWith(
        historyCache: cache.copyWith(
          activities: merged,
          updatedAt: DateTime.now(),
          nextPage: cache.nextPage + 1,
          hasNext: page.hasNext,
        ),
      );
      historyError = null;
      await _persist();
    } on HistoryRequestException catch (error) {
      historyError = error.message;
    } finally {
      historyLoadingMore = false;
      notifyListeners();
    }
  }

  ActivityDetail? cachedActivityDetail(String id) =>
      data.historyCache.matchesServer(data.settings.serverUrl)
      ? data.historyCache.details[id]
      : null;

  Future<ActivityDetail> refreshActivityDetail(String id) async {
    final previousOutcome =
        cachedActivityDetail(id)?.outcome ??
        historyActivities.where((item) => item.id == id).firstOrNull?.outcome;
    final response = await bridge.fetchActivityDetail(id);
    final json = await _decodeApiResponse(response);
    final ActivityDetail detail;
    try {
      detail = ActivityDetail.fromJson(json);
    } on Object {
      throw const HistoryRequestException(
        'Сервер вернул подробности в неизвестном формате.',
      );
    }
    final cache = data.historyCache.matchesServer(data.settings.serverUrl)
        ? data.historyCache
        : ActivityHistoryCache(serverUrl: data.settings.serverUrl);
    final details = {...cache.details, detail.id: detail};
    final activities = cache.activities
        .map((item) {
          if (item.id != detail.id) return item;
          return item.copyWith(
            outcome: detail.outcome,
            simulated: detail.simulated,
            finishedAt: detail.finishedAt ?? item.finishedAt,
            activeDurationSeconds: detail.activeDurationSeconds > 0
                ? detail.activeDurationSeconds
                : item.activeDurationSeconds,
            paidAmountKopecks: detail.paidAmountKopecks,
            clearPaidAmount: detail.paidAmountKopecks == null,
          );
        })
        .toList(growable: false);
    data = data.copyWith(
      historyCache: cache.copyWith(
        activities: activities,
        details: details,
        updatedAt: DateTime.now(),
      ),
    );
    await _persist();
    notifyListeners();
    if (detail.outcome == ActivityOutcome.paid &&
        previousOutcome != null &&
        previousOutcome != ActivityOutcome.paid) {
      unawaited(refreshWallet());
    }
    return detail;
  }

  Future<ActivityHistoryPage> _fetchHistoryPage(int page) async {
    final response = await bridge.fetchActivityHistory(page: page);
    final json = await _decodeApiResponse(response);
    try {
      return ActivityHistoryPage.fromJson(json);
    } on Object {
      throw const HistoryRequestException(
        'Сервер вернул историю в неизвестном формате.',
      );
    }
  }

  Future<Map<String, Object?>> _decodeApiResponse(
    NativeApiResponse response, {
    String? notFoundMessage,
  }) async {
    if (response.isSuccess && response.body != null) {
      try {
        return Map<String, Object?>.from(jsonDecode(response.body!) as Map);
      } on FormatException {
        throw const HistoryRequestException(
          'Сервер вернул ответ в неизвестном формате.',
        );
      }
    }
    if (response.httpStatus == 401) {
      await _loadData();
      notifyListeners();
      throw const HistoryRequestException(
        'API-токен больше не принимается сервером.',
      );
    }
    if (response.httpStatus == 404) {
      throw HistoryRequestException(
        notFoundMessage ??
            'Активность не найдена или версия Runsom несовместима.',
      );
    }
    if (response.networkFailure || response.httpStatus == null) {
      throw const HistoryRequestException(
        'Нет связи с сервером. Показаны сохранённые данные.',
      );
    }
    if (response.httpStatus case final status? when status >= 500) {
      throw const HistoryRequestException(
        'Runsom временно недоступен. Показаны сохранённые данные.',
      );
    }
    throw HistoryRequestException(
      response.errorMessage?.trim().isNotEmpty == true
          ? 'Сервер отклонил запрос: ${response.errorMessage}'
          : 'Не удалось получить данные с сервера.',
    );
  }

  Set<String> _paidLocalActivityIds() => data.activities
      .where((item) => item.payoutStatus == PayoutStatus.succeeded)
      .map((item) => item.id)
      .toSet();

  bool _hasNewPaidLocalActivity(Set<String> previous) => data.activities.any(
    (item) =>
        item.payoutStatus == PayoutStatus.succeeded &&
        !previous.contains(item.id),
  );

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
