import 'package:flutter/services.dart';

import '../models/workout.dart';

class NativeApiResponse {
  const NativeApiResponse({
    required this.httpStatus,
    required this.body,
    required this.networkFailure,
    this.errorCode,
    this.errorMessage,
  });

  final int? httpStatus;
  final String? body;
  final bool networkFailure;
  final String? errorCode;
  final String? errorMessage;

  bool get isSuccess =>
      httpStatus != null && httpStatus! >= 200 && httpStatus! < 300;

  factory NativeApiResponse.fromMap(Map<Object?, Object?> map) =>
      NativeApiResponse(
        httpStatus: (map['httpStatus'] as num?)?.toInt(),
        body: map['body'] as String?,
        networkFailure: map['networkFailure'] as bool? ?? false,
        errorCode: map['errorCode'] as String?,
        errorMessage: map['errorMessage'] as String?,
      );
}

enum ConnectionCheckStatus {
  success,
  invalidAddress,
  unauthorized,
  incompatible,
  unavailable,
  serverError,
}

class ConnectionCheckResult {
  const ConnectionCheckResult({
    required this.status,
    this.httpStatus,
    this.technicalMessage,
  });

  final ConnectionCheckStatus status;
  final int? httpStatus;
  final String? technicalMessage;

  bool get isSuccess => status == ConnectionCheckStatus.success;

  factory ConnectionCheckResult.fromMap(Map<Object?, Object?> map) {
    final rawStatus = map['status'] as String?;
    return ConnectionCheckResult(
      status: ConnectionCheckStatus.values.firstWhere(
        (value) => value.name == rawStatus,
        orElse: () => ConnectionCheckStatus.serverError,
      ),
      httpStatus: (map['httpStatus'] as num?)?.toInt(),
      technicalMessage: map['technicalMessage'] as String?,
    );
  }
}

class NativeBridge {
  static const _channel = MethodChannel('ru.runsom.tracker/native');

  Future<String?> loadEncryptedData() =>
      _channel.invokeMethod<String>('loadEncryptedData');

  Future<void> saveEncryptedData(String json) =>
      _channel.invokeMethod<void>('saveEncryptedData', {'json': json});

  Future<ActiveWorkout?> getActiveWorkout() async {
    final map = await _channel.invokeMapMethod<Object?, Object?>(
      'getActiveWorkout',
    );
    return map == null || map['active'] != true
        ? null
        : ActiveWorkout.fromMap(map);
  }

  Future<void> startWorkout(String id) =>
      _channel.invokeMethod<void>('startWorkout', {'id': id});

  Future<void> pauseWorkout() => _channel.invokeMethod<void>('pauseWorkout');

  Future<void> resumeWorkout() => _channel.invokeMethod<void>('resumeWorkout');

  Future<ActiveWorkout?> finishWorkout() async {
    final map = await _channel.invokeMapMethod<Object?, Object?>(
      'finishWorkout',
    );
    return map == null || map['active'] != true
        ? null
        : ActiveWorkout.fromMap(map);
  }

  Future<void> cancelWorkout() => _channel.invokeMethod<void>('cancelWorkout');

  Future<bool> hasNotificationPermission() async =>
      await _channel.invokeMethod<bool>('hasNotificationPermission') ?? false;

  Future<bool> requestNotificationPermission() async =>
      await _channel.invokeMethod<bool>('requestNotificationPermission') ??
      false;

  Future<bool> requestActivityPermission() async =>
      await _channel.invokeMethod<bool>('requestActivityPermission') ?? false;

  Future<bool> isIgnoringBatteryOptimizations() async =>
      await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
      false;

  Future<void> openBatterySettings() =>
      _channel.invokeMethod<void>('openBatterySettings');

  Future<String?> consumeStartupMessage() =>
      _channel.invokeMethod<String>('consumeStartupMessage');

  Future<void> scheduleUpload() =>
      _channel.invokeMethod<void>('scheduleUpload');

  Future<String?> syncActivities() =>
      _channel.invokeMethod<String>('syncActivities');

  Future<void> retryActivity(String id) =>
      _channel.invokeMethod<void>('retryActivity', {'id': id});

  Future<ConnectionCheckResult> checkConnection(
    String serverUrl,
    String token,
  ) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'checkConnection',
      {'serverUrl': serverUrl, 'token': token},
    );
    return ConnectionCheckResult.fromMap(result ?? const {});
  }

  Future<String?> disconnectConnection() =>
      _channel.invokeMethod<String>('disconnectConnection');

  Future<NativeApiResponse> fetchActivityHistory({
    required int page,
    int pageSize = 20,
  }) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'fetchActivityHistory',
      {'page': page, 'pageSize': pageSize},
    );
    return NativeApiResponse.fromMap(result ?? const {});
  }

  Future<NativeApiResponse> fetchActivityDetail(String id) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'fetchActivityDetail',
      {'id': id},
    );
    return NativeApiResponse.fromMap(result ?? const {});
  }

  Future<NativeApiResponse> fetchWalletBalance() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'fetchWalletBalance',
    );
    return NativeApiResponse.fromMap(result ?? const {});
  }
}
