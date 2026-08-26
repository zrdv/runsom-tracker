enum ActivityOutcome { processing, paid, notPaid, rejected }

ActivityOutcome parseActivityOutcome(Object? raw) => switch (raw) {
  'paid' => ActivityOutcome.paid,
  'not_paid' || 'notPaid' => ActivityOutcome.notPaid,
  'rejected' => ActivityOutcome.rejected,
  _ => ActivityOutcome.processing,
};

String activityOutcomeApiValue(ActivityOutcome outcome) => switch (outcome) {
  ActivityOutcome.processing => 'processing',
  ActivityOutcome.paid => 'paid',
  ActivityOutcome.notPaid => 'not_paid',
  ActivityOutcome.rejected => 'rejected',
};

DateTime? _date(Object? raw) =>
    raw is String && raw.isNotEmpty ? DateTime.tryParse(raw) : null;

int? _integer(Object? raw) => (raw as num?)?.toInt();

class ActivityHistoryItem {
  const ActivityHistoryItem({
    required this.id,
    required this.outcome,
    required this.simulated,
    required this.finishedAt,
    required this.activeDurationSeconds,
    this.paidAmountKopecks,
  });

  final String id;
  final ActivityOutcome outcome;
  final bool simulated;
  final DateTime finishedAt;
  final int activeDurationSeconds;
  final int? paidAmountKopecks;

  ActivityHistoryItem copyWith({
    ActivityOutcome? outcome,
    bool? simulated,
    DateTime? finishedAt,
    int? activeDurationSeconds,
    int? paidAmountKopecks,
    bool clearPaidAmount = false,
  }) => ActivityHistoryItem(
    id: id,
    outcome: outcome ?? this.outcome,
    simulated: simulated ?? this.simulated,
    finishedAt: finishedAt ?? this.finishedAt,
    activeDurationSeconds: activeDurationSeconds ?? this.activeDurationSeconds,
    paidAmountKopecks: clearPaidAmount
        ? null
        : paidAmountKopecks ?? this.paidAmountKopecks,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'outcome': activityOutcomeApiValue(outcome),
    'simulated': simulated,
    'finished_at': finishedAt.toIso8601String(),
    'active_duration_seconds': activeDurationSeconds,
    'paid_amount_kopecks': paidAmountKopecks,
  };

  factory ActivityHistoryItem.fromJson(Map<String, Object?> json) {
    final finishedAt = _date(json['finished_at']);
    if (json['id'] is! String || finishedAt == null) {
      throw const FormatException('Invalid activity history item');
    }
    return ActivityHistoryItem(
      id: json['id']! as String,
      outcome: parseActivityOutcome(json['outcome']),
      simulated: json['simulated'] as bool? ?? false,
      finishedAt: finishedAt,
      activeDurationSeconds:
          _integer(json['active_duration_seconds'])?.clamp(0, 43200) ?? 0,
      paidAmountKopecks: _integer(json['paid_amount_kopecks']),
    );
  }
}

class ActivityHistoryPage {
  const ActivityHistoryPage({
    required this.activities,
    required this.page,
    required this.pageSize,
    required this.hasNext,
  });

  final List<ActivityHistoryItem> activities;
  final int page;
  final int pageSize;
  final bool hasNext;

  factory ActivityHistoryPage.fromJson(Map<String, Object?> json) {
    final pagination = Map<String, Object?>.from(
      (json['pagination'] as Map?) ?? const {},
    );
    return ActivityHistoryPage(
      activities: ((json['activities'] as List?) ?? const [])
          .map(
            (item) => ActivityHistoryItem.fromJson(
              Map<String, Object?>.from(item as Map),
            ),
          )
          .toList(growable: false),
      page: _integer(pagination['page']) ?? 1,
      pageSize: _integer(pagination['page_size']) ?? 20,
      hasNext: pagination['has_next'] as bool? ?? false,
    );
  }
}

class ActivityDetail {
  const ActivityDetail({
    required this.id,
    required this.outcome,
    required this.simulated,
    required this.startedAt,
    required this.finishedAt,
    required this.activeDurationSeconds,
    required this.steps,
    this.paidAmountKopecks,
    this.reasonCode,
  });

  final String id;
  final ActivityOutcome outcome;
  final bool simulated;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final int activeDurationSeconds;
  final int steps;
  final int? paidAmountKopecks;
  final String? reasonCode;

  bool get isProcessing => outcome == ActivityOutcome.processing;

  Map<String, Object?> toJson() => {
    'id': id,
    'outcome': activityOutcomeApiValue(outcome),
    'simulated': simulated,
    'started_at': startedAt?.toIso8601String(),
    'finished_at': finishedAt?.toIso8601String(),
    'active_duration_seconds': activeDurationSeconds,
    'steps': steps,
    'paid_amount_kopecks': paidAmountKopecks,
    'reason_code': reasonCode,
  };

  factory ActivityDetail.fromJson(Map<String, Object?> json) {
    final payout = json['payout'] is Map
        ? Map<String, Object?>.from(json['payout']! as Map)
        : const <String, Object?>{};
    final rawStatus = json['status'] as String?;
    final payoutStatus = payout['status'] as String?;
    final explicitOutcome = json['outcome'];
    final outcome = explicitOutcome != null
        ? parseActivityOutcome(explicitOutcome)
        : switch (rawStatus) {
            'rejected' => ActivityOutcome.rejected,
            'simulated' =>
              payoutStatus == 'not_paid'
                  ? ActivityOutcome.notPaid
                  : ActivityOutcome.paid,
            'accepted' when payoutStatus == 'succeeded' => ActivityOutcome.paid,
            'accepted' when payoutStatus == 'not_paid' =>
              ActivityOutcome.notPaid,
            _ => ActivityOutcome.processing,
          };
    final paidAmount =
        _integer(json['paid_amount_kopecks']) ??
        (outcome == ActivityOutcome.paid
            ? _integer(payout['amount_kopecks']) ??
                  _integer(json['reward_amount_kopecks']) ??
                  _integer(payout['credited_amount_kopecks'])
            : null);
    final duration =
        _integer(json['server_active_duration_seconds']) ??
        _integer(json['active_duration_seconds']) ??
        0;
    final reason = outcome == ActivityOutcome.rejected
        ? json['decision'] as String?
        : outcome == ActivityOutcome.notPaid
        ? (payout['failure_reason'] ?? json['failure_reason']) as String?
        : null;
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('Invalid activity detail');
    }
    return ActivityDetail(
      id: id,
      outcome: outcome,
      simulated: json['simulated'] as bool? ?? rawStatus == 'simulated',
      startedAt: _date(json['started_at']),
      finishedAt: _date(json['finished_at']),
      activeDurationSeconds: duration.clamp(0, 43200),
      steps: (_integer(json['steps']) ?? 0).clamp(0, 1000000),
      paidAmountKopecks: paidAmount,
      reasonCode: reason,
    );
  }
}

class ActivityHistoryCache {
  const ActivityHistoryCache({
    this.serverUrl = '',
    this.activities = const [],
    this.details = const {},
    this.updatedAt,
    this.nextPage = 1,
    this.hasNext = true,
  });

  final String serverUrl;
  final List<ActivityHistoryItem> activities;
  final Map<String, ActivityDetail> details;
  final DateTime? updatedAt;
  final int nextPage;
  final bool hasNext;

  bool matchesServer(String value) =>
      serverUrl.isNotEmpty &&
      serverUrl == value.trim().replaceFirst(RegExp(r'/+$'), '');

  ActivityHistoryCache copyWith({
    String? serverUrl,
    List<ActivityHistoryItem>? activities,
    Map<String, ActivityDetail>? details,
    DateTime? updatedAt,
    int? nextPage,
    bool? hasNext,
  }) => ActivityHistoryCache(
    serverUrl: serverUrl ?? this.serverUrl,
    activities: activities ?? this.activities,
    details: details ?? this.details,
    updatedAt: updatedAt ?? this.updatedAt,
    nextPage: nextPage ?? this.nextPage,
    hasNext: hasNext ?? this.hasNext,
  );

  Map<String, Object?> toJson() => {
    'server_url': serverUrl,
    'activities': activities.map((item) => item.toJson()).toList(),
    'details': details.map((key, value) => MapEntry(key, value.toJson())),
    'updated_at': updatedAt?.toIso8601String(),
    'next_page': nextPage,
    'has_next': hasNext,
  };

  factory ActivityHistoryCache.fromJson(Map<String, Object?> json) {
    final detailsJson = Map<String, Object?>.from(
      (json['details'] as Map?) ?? const {},
    );
    return ActivityHistoryCache(
      serverUrl: json['server_url'] as String? ?? '',
      activities: ((json['activities'] as List?) ?? const [])
          .map(
            (item) => ActivityHistoryItem.fromJson(
              Map<String, Object?>.from(item as Map),
            ),
          )
          .toList(growable: false),
      details: {
        for (final entry in detailsJson.entries)
          if (entry.value is Map)
            entry.key: ActivityDetail.fromJson(
              Map<String, Object?>.from(entry.value! as Map),
            ),
      },
      updatedAt: _date(json['updated_at']),
      nextPage: (_integer(json['next_page']) ?? 1).clamp(1, 1000000),
      hasNext: json['has_next'] as bool? ?? true,
    );
  }
}
