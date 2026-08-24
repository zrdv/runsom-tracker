enum DeliveryStatus {
  pending,
  sending,
  delivered,
  syncing,
  complete,
  failedPermanently,
}

enum ServerActivityStatus { unknown, processing, rejected, accepted, simulated }

enum PayoutStatus { unknown, pending, prepared, processing, succeeded, notPaid }

String apiDateTime(DateTime value) => value.toUtc().toIso8601String();

class WorkoutPause {
  const WorkoutPause({required this.startedAt, required this.endedAt});

  final DateTime startedAt;
  final DateTime endedAt;

  int get durationSeconds =>
      endedAt.difference(startedAt).inSeconds.clamp(0, 43200);

  Map<String, Object?> toJson() => {
    'started_at': apiDateTime(startedAt),
    'finished_at': apiDateTime(endedAt),
  };

  factory WorkoutPause.fromJson(Map<String, Object?> json) => WorkoutPause(
    startedAt: DateTime.parse(
      (json['started_at'] ?? json['startedAt'])! as String,
    ),
    endedAt: DateTime.parse(
      (json['finished_at'] ?? json['endedAt'])! as String,
    ),
  );
}

class Workout {
  const Workout({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.activeDurationSeconds,
    required this.totalDurationSeconds,
    required this.steps,
    required this.pauses,
    required this.deviceTimezone,
    this.deliveryStatus = DeliveryStatus.pending,
    this.lastDeliveryAttemptAt,
    this.lastDeliveryError,
    this.lastRequestMethod,
    this.lastRequestUrl,
    this.lastHttpStatus,
    this.lastErrorMessage,
    this.serverStatus = ServerActivityStatus.unknown,
    this.serverActiveDurationSeconds,
    this.decision,
    this.receivedAt,
    this.payoutStatus = PayoutStatus.unknown,
    this.payoutAmountKopecks,
    this.creditedAmountKopecks,
    this.payoutFailureReason,
    this.lastSyncedAt,
  });

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final int activeDurationSeconds;
  final int totalDurationSeconds;
  final int steps;
  final List<WorkoutPause> pauses;
  final String deviceTimezone;
  final DeliveryStatus deliveryStatus;
  final DateTime? lastDeliveryAttemptAt;
  final String? lastDeliveryError;
  final String? lastRequestMethod;
  final String? lastRequestUrl;
  final int? lastHttpStatus;
  final String? lastErrorMessage;
  final ServerActivityStatus serverStatus;
  final int? serverActiveDurationSeconds;
  final String? decision;
  final DateTime? receivedAt;
  final PayoutStatus payoutStatus;
  final int? payoutAmountKopecks;
  final int? creditedAmountKopecks;
  final String? payoutFailureReason;
  final DateTime? lastSyncedAt;

  bool get isTerminal =>
      deliveryStatus == DeliveryStatus.complete ||
      deliveryStatus == DeliveryStatus.failedPermanently;

  Map<String, Object?> toJson() => {
    'id': id,
    'started_at': apiDateTime(startedAt),
    'finished_at': apiDateTime(endedAt),
    'active_duration_seconds': activeDurationSeconds,
    'total_duration_seconds': totalDurationSeconds,
    'steps': steps,
    'pauses': pauses.map((item) => item.toJson()).toList(),
    'device_timezone': deviceTimezone,
    'schema_version': 1,
    'delivery_status': deliveryStatus.name,
    'last_delivery_attempt_at': lastDeliveryAttemptAt == null
        ? null
        : apiDateTime(lastDeliveryAttemptAt!),
    'last_delivery_error': lastDeliveryError,
    'last_request_method': lastRequestMethod,
    'last_request_url': lastRequestUrl,
    'last_http_status': lastHttpStatus,
    'last_error_message': lastErrorMessage,
    'server_status': serverStatus.name,
    'server_active_duration_seconds': serverActiveDurationSeconds,
    'decision': decision,
    'received_at': receivedAt?.toIso8601String(),
    'payout_status': payoutStatus.name,
    'payout_amount_kopecks': payoutAmountKopecks,
    'credited_amount_kopecks': creditedAmountKopecks,
    'payout_failure_reason': payoutFailureReason,
    'last_synced_at': lastSyncedAt?.toIso8601String(),
  };

  factory Workout.fromJson(Map<String, Object?> json) {
    T enumValue<T extends Enum>(List<T> values, Object? raw, T fallback) =>
        values.firstWhere((value) => value.name == raw, orElse: () => fallback);
    DateTime? optionalDate(Object? raw) =>
        raw is String && raw.isNotEmpty ? DateTime.tryParse(raw) : null;

    return Workout(
      id: json['id']! as String,
      startedAt: DateTime.parse(json['started_at']! as String),
      endedAt: DateTime.parse(json['finished_at']! as String),
      activeDurationSeconds:
          (json['active_duration_seconds'] as num?)?.toInt() ?? 0,
      totalDurationSeconds:
          (json['total_duration_seconds'] as num?)?.toInt() ?? 0,
      steps: (json['steps'] as num?)?.toInt() ?? 0,
      pauses: ((json['pauses'] as List?) ?? const [])
          .map(
            (item) =>
                WorkoutPause.fromJson(Map<String, Object?>.from(item as Map)),
          )
          .toList(growable: false),
      deviceTimezone: json['device_timezone'] as String? ?? 'UTC',
      deliveryStatus: enumValue(
        DeliveryStatus.values,
        json['delivery_status'],
        DeliveryStatus.pending,
      ),
      lastDeliveryAttemptAt: optionalDate(json['last_delivery_attempt_at']),
      lastDeliveryError: json['last_delivery_error'] as String?,
      lastRequestMethod: json['last_request_method'] as String?,
      lastRequestUrl: json['last_request_url'] as String?,
      lastHttpStatus: (json['last_http_status'] as num?)?.toInt(),
      lastErrorMessage: json['last_error_message'] as String?,
      serverStatus: enumValue(
        ServerActivityStatus.values,
        json['server_status'],
        ServerActivityStatus.unknown,
      ),
      serverActiveDurationSeconds:
          (json['server_active_duration_seconds'] as num?)?.toInt(),
      decision: json['decision'] as String?,
      receivedAt: optionalDate(json['received_at']),
      payoutStatus: enumValue(
        PayoutStatus.values,
        json['payout_status'],
        PayoutStatus.unknown,
      ),
      payoutAmountKopecks: (json['payout_amount_kopecks'] as num?)?.toInt(),
      creditedAmountKopecks: (json['credited_amount_kopecks'] as num?)?.toInt(),
      payoutFailureReason: json['payout_failure_reason'] as String?,
      lastSyncedAt: optionalDate(json['last_synced_at']),
    );
  }
}

class ActiveWorkout {
  const ActiveWorkout({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.activeSeconds,
    required this.totalSeconds,
    required this.isPaused,
    required this.steps,
    required this.hasStepSensor,
    required this.motionSeconds,
    required this.trackingGapSeconds,
    required this.timeChanged,
    required this.pauses,
    required this.deviceTimezone,
  });

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final int activeSeconds;
  final int totalSeconds;
  final bool isPaused;
  final int steps;
  final bool hasStepSensor;
  final int motionSeconds;
  final int trackingGapSeconds;
  final bool timeChanged;
  final List<WorkoutPause> pauses;
  final String deviceTimezone;

  factory ActiveWorkout.fromMap(Map<Object?, Object?> map) => ActiveWorkout(
    id: map['id']! as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(
      (map['startedAtMs'] as num).toInt(),
    ),
    endedAt: DateTime.fromMillisecondsSinceEpoch(
      (map['endedAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    ),
    activeSeconds: (map['activeSeconds'] as num?)?.toInt() ?? 0,
    totalSeconds: (map['totalSeconds'] as num?)?.toInt() ?? 0,
    isPaused: map['isPaused'] as bool? ?? false,
    steps: (map['steps'] as num?)?.toInt() ?? 0,
    hasStepSensor: map['hasStepSensor'] as bool? ?? false,
    motionSeconds: (map['motionSeconds'] as num?)?.toInt() ?? 0,
    trackingGapSeconds: (map['trackingGapSeconds'] as num?)?.toInt() ?? 0,
    timeChanged: map['timeChanged'] as bool? ?? false,
    pauses: ((map['pauses'] as List?) ?? const [])
        .map(
          (item) =>
              WorkoutPause.fromJson(Map<String, Object?>.from(item as Map)),
        )
        .toList(growable: false),
    deviceTimezone: map['deviceTimezone'] as String? ?? 'UTC',
  );
}
