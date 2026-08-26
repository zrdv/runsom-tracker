import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runsom_tracker/app_controller.dart';
import 'package:runsom_tracker/formatters.dart';
import 'package:runsom_tracker/models/activity_history.dart';
import 'package:runsom_tracker/models/app_data.dart';
import 'package:runsom_tracker/models/wallet_balance.dart';
import 'package:runsom_tracker/models/workout.dart';
import 'package:runsom_tracker/screens/connection_screen.dart';
import 'package:runsom_tracker/screens/history_screen.dart';
import 'package:runsom_tracker/screens/home_screen.dart';
import 'package:runsom_tracker/screens/settings_screen.dart';
import 'package:runsom_tracker/services/native_bridge.dart';
import 'package:runsom_tracker/theme.dart';
import 'package:runsom_tracker/widgets/runsom_widgets.dart';

class FakeHistoryBridge extends NativeBridge {
  FakeHistoryBridge({
    required this.historyResponse,
    this.detailResponse,
    this.walletResponse = const NativeApiResponse(
      httpStatus: 200,
      body: '{"balance_kopecks":25000,"currency":"RUB"}',
      networkFailure: false,
    ),
    this.syncResponse,
  });

  NativeApiResponse historyResponse;
  NativeApiResponse? detailResponse;
  NativeApiResponse walletResponse;
  String? syncResponse;
  String? persistedJson;
  int walletRequestCount = 0;

  @override
  Future<NativeApiResponse> fetchActivityHistory({
    required int page,
    int pageSize = 20,
  }) async => historyResponse;

  @override
  Future<NativeApiResponse> fetchActivityDetail(String id) async =>
      detailResponse ?? historyResponse;

  @override
  Future<NativeApiResponse> fetchWalletBalance() async {
    walletRequestCount += 1;
    return walletResponse;
  }

  @override
  Future<String?> syncActivities() async => syncResponse;

  @override
  Future<void> saveEncryptedData(String json) async => persistedJson = json;
}

Workout sampleActivity({
  DeliveryStatus delivery = DeliveryStatus.syncing,
  ServerActivityStatus server = ServerActivityStatus.processing,
  PayoutStatus payout = PayoutStatus.unknown,
  String? decision,
}) => Workout(
  id: '15c91d7e-56a0-4f6f-a20f-0e546f43dcaa',
  startedAt: DateTime.parse('2026-08-24T07:30:00+03:00'),
  endedAt: DateTime.parse('2026-08-24T09:05:00+03:00'),
  activeDurationSeconds: 5400,
  totalDurationSeconds: 5700,
  steps: 8400,
  pauses: [
    WorkoutPause(
      startedAt: DateTime.parse('2026-08-24T08:00:00+03:00'),
      endedAt: DateTime.parse('2026-08-24T08:05:00+03:00'),
    ),
  ],
  deviceTimezone: 'Europe/Moscow',
  deliveryStatus: delivery,
  serverStatus: server,
  payoutStatus: payout,
  decision: decision,
  payoutAmountKopecks: 150000,
);

void main() {
  test('API activity JSON round-trip preserves state machine', () {
    final activity = sampleActivity(
      delivery: DeliveryStatus.complete,
      server: ServerActivityStatus.accepted,
      payout: PayoutStatus.succeeded,
    );
    final restored = Workout.fromJson(activity.toJson());

    expect(restored.id, activity.id);
    expect(restored.pauses.single.durationSeconds, 300);
    expect(restored.deviceTimezone, 'Europe/Moscow');
    expect(restored.deliveryStatus, DeliveryStatus.complete);
    expect(restored.payoutStatus, PayoutStatus.succeeded);
    expect(activity.toJson()['started_at'], endsWith('Z'));
    expect(
      (activity.toJson()['pauses']! as List).single['started_at'],
      endsWith('Z'),
    );
  });

  test('fresh app requires server and static token', () {
    expect(AppData.initial().settings.isConfigured, isFalse);
    expect(const AppSettings(apiToken: 'secret').isConfigured, isFalse);
    expect(
      const AppSettings(apiToken: 'secret', isAuthorized: true).isConfigured,
      isTrue,
    );
  });

  test('credentials from older build require one auth check', () {
    final restored = AppSettings.fromJson({
      'server_url': 'https://runsom.terminalka.org',
      'api_token': 'previously-saved-token',
    });

    expect(restored.apiToken, 'previously-saved-token');
    expect(restored.isAuthorized, isFalse);
    expect(restored.isConfigured, isFalse);
  });

  test('native auth/check result keeps HTTP failure distinct from network', () {
    final unauthorized = ConnectionCheckResult.fromMap({
      'status': 'unauthorized',
      'httpStatus': 401,
    });
    final unavailable = ConnectionCheckResult.fromMap({
      'status': 'unavailable',
      'technicalMessage': 'DNS: host not found',
    });

    expect(unauthorized.status, ConnectionCheckStatus.unauthorized);
    expect(unauthorized.httpStatus, 401);
    expect(unavailable.status, ConnectionCheckStatus.unavailable);
    expect(unavailable.httpStatus, isNull);
    expect(unauthorized.status, isNot(unavailable.status));
  });

  testWidgets('connection button stays disabled until both fields are filled', (
    tester,
  ) async {
    final controller = AppController(NativeBridge());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRunsomTheme(),
        home: ConnectionScreen(controller: controller),
      ),
    );

    FilledButton button = tester.widget(find.byType(FilledButton));
    expect(button.onPressed, isNull);

    await tester.enterText(find.byType(TextField).last, 'token');
    await tester.pump();
    button = tester.widget(find.byType(FilledButton));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('authorized settings never render the stored token', (
    tester,
  ) async {
    final controller = AppController(NativeBridge())
      ..data = const AppData(
        activities: [],
        settings: AppSettings(
          serverUrl: 'https://runsom.terminalka.org',
          apiToken: 'super-secret-token',
          isAuthorized: true,
        ),
      );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRunsomTheme(),
        home: SettingsScreen(controller: controller),
      ),
    );

    expect(find.byType(TextField), findsNothing);
    expect(find.text('super-secret-token'), findsNothing);
    expect(find.text('https://runsom.terminalka.org'), findsOneWidget);
    expect(find.text('Отключиться от Runsom'), findsOneWidget);
  });

  test(
    'disconnect warning counts every record without completed server flow',
    () {
      final controller = AppController(NativeBridge())
        ..data = AppData(
          activities: [
            sampleActivity(delivery: DeliveryStatus.complete),
            sampleActivity(delivery: DeliveryStatus.pending),
            sampleActivity(delivery: DeliveryStatus.failedPermanently),
          ],
          settings: const AppSettings(apiToken: 'secret', isAuthorized: true),
        );

      expect(controller.discardedOnDisconnectCount, 2);
    },
  );

  test('old simulator data migrates to an empty production queue', () {
    final migrated = AppData.fromJson({
      'schemaVersion': 1,
      'sandboxBalanceCents': 3000000,
      'workouts': [sampleActivity().toJson()],
    });

    expect(migrated.activities, isEmpty);
    expect(migrated.settings.apiToken, isEmpty);
  });

  test('server decisions have Russian product copy', () {
    final rejected = sampleActivity(
      delivery: DeliveryStatus.complete,
      server: ServerActivityStatus.rejected,
      decision: 'insufficient_duration',
    );
    expect(
      activityStatusTitle(rejected),
      'Недостаточно продолжительная активность',
    );
  });

  testWidgets('latest activity separates server processing from payout', (
    tester,
  ) async {
    final activity = sampleActivity();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRunsomTheme(),
        home: Scaffold(
          body: LatestActivityCard(activity: activity, onRetry: () {}),
        ),
      ),
    );

    expect(find.text('Сервер проверяет'), findsOneWidget);
    expect(find.text('8400'), findsOneWidget);
    expect(find.text('1 500 ₽'), findsOneWidget);
  });

  testWidgets('failed delivery exposes copyable diagnostics', (tester) async {
    final activity = Workout(
      id: '15c91d7e-56a0-4f6f-a20f-0e546f43dcaa',
      startedAt: DateTime.utc(2026, 8, 24, 7, 30),
      endedAt: DateTime.utc(2026, 8, 24, 7, 45),
      activeDurationSeconds: 900,
      totalDurationSeconds: 900,
      steps: 0,
      pauses: const [],
      deviceTimezone: 'Europe/Moscow',
      deliveryStatus: DeliveryStatus.failedPermanently,
      lastDeliveryError: 'invalid_request',
      lastRequestMethod: 'POST',
      lastRequestUrl: 'https://runsom.terminalka.org/api/v1/activities',
      lastHttpStatus: 400,
      lastErrorMessage: 'Request body is invalid',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRunsomTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LatestActivityCard(activity: activity, onRetry: () {}),
          ),
        ),
      ),
    );

    expect(find.text('ДИАГНОСТИКА ОТПРАВКИ'), findsOneWidget);
    expect(find.textContaining('HTTP: 400'), findsOneWidget);
    expect(find.text('Повторить сейчас'), findsOneWidget);
  });

  test('history API maps the four product outcomes', () {
    final page = ActivityHistoryPage.fromJson({
      'activities': [
        {
          'id': '10000000-0000-4000-8000-000000000001',
          'outcome': 'paid',
          'simulated': true,
          'finished_at': '2026-08-24T11:40:00+03:00',
          'active_duration_seconds': 6000,
          'paid_amount_kopecks': 150000,
        },
        {
          'id': '20000000-0000-4000-8000-000000000002',
          'outcome': 'not_paid',
          'simulated': false,
          'finished_at': '2026-08-21T09:00:00+03:00',
          'active_duration_seconds': 5400,
          'paid_amount_kopecks': null,
        },
        {
          'id': '30000000-0000-4000-8000-000000000003',
          'outcome': 'rejected',
          'simulated': false,
          'finished_at': '2026-08-18T09:00:00+03:00',
          'active_duration_seconds': 1800,
          'paid_amount_kopecks': null,
        },
        {
          'id': '40000000-0000-4000-8000-000000000004',
          'outcome': 'processing',
          'simulated': false,
          'finished_at': '2026-08-15T09:00:00+03:00',
          'active_duration_seconds': 5700,
          'paid_amount_kopecks': null,
        },
      ],
      'pagination': {'page': 1, 'page_size': 20, 'has_next': false},
    });

    expect(page.activities.map((item) => item.outcome), [
      ActivityOutcome.paid,
      ActivityOutcome.notPaid,
      ActivityOutcome.rejected,
      ActivityOutcome.processing,
    ]);
    expect(page.activities.first.simulated, isTrue);
    expect(formatPayout(page.activities.first.paidAmountKopecks!), '+1 500 ₽');
  });

  test('detail derives paid and rejection state from backend entities', () {
    final paid = ActivityDetail.fromJson({
      'id': '10000000-0000-4000-8000-000000000001',
      'status': 'accepted',
      'started_at': '2026-08-24T10:00:00+03:00',
      'finished_at': '2026-08-24T11:40:00+03:00',
      'server_active_duration_seconds': 6000,
      'steps': 9400,
      'payout': {
        'status': 'succeeded',
        'amount_kopecks': 150000,
        'credited_amount_kopecks': 149900,
      },
    });
    final rejected = ActivityDetail.fromJson({
      'id': '20000000-0000-4000-8000-000000000002',
      'status': 'rejected',
      'started_at': '2026-08-24T08:30:00+03:00',
      'finished_at': '2026-08-24T09:00:00+03:00',
      'server_active_duration_seconds': 1800,
      'steps': 0,
      'decision': 'no_steps',
      'payout': null,
    });

    expect(paid.outcome, ActivityOutcome.paid);
    expect(paid.paidAmountKopecks, 150000);
    expect(rejected.outcome, ActivityOutcome.rejected);
    expect(
      historyReasonText(rejected.outcome, rejected.reasonCode),
      'Во время активности не зафиксированы шаги',
    );
  });

  test(
    'server history is encrypted-cache-ready and survives network errors',
    () async {
      final bridge = FakeHistoryBridge(
        historyResponse: const NativeApiResponse(
          httpStatus: 200,
          networkFailure: false,
          body:
              '{"activities":[{"id":"10000000-0000-4000-8000-000000000001","outcome":"paid","simulated":false,"finished_at":"2026-08-24T11:40:00+03:00","active_duration_seconds":6000,"paid_amount_kopecks":150000}],"pagination":{"page":1,"page_size":20,"has_next":false}}',
        ),
      );
      final controller = AppController(bridge)
        ..data = const AppData(
          activities: [],
          settings: AppSettings(
            serverUrl: 'https://runsom.terminalka.org',
            apiToken: 'secret',
            isAuthorized: true,
          ),
        );

      await controller.refreshHistory();
      expect(controller.historyActivities, hasLength(1));
      expect(bridge.persistedJson, contains('history_cache'));

      bridge.historyResponse = const NativeApiResponse(
        httpStatus: null,
        body: null,
        networkFailure: true,
        errorCode: 'dns_error',
      );
      await controller.refreshHistory();
      expect(controller.historyActivities, hasLength(1));
      expect(controller.historyError, contains('сохранённые данные'));
    },
  );

  testWidgets('history renders year and month and opens server detail', (
    tester,
  ) async {
    const summaryJson =
        '{"activities":[{"id":"10000000-0000-4000-8000-000000000001","outcome":"paid","simulated":true,"finished_at":"2026-08-24T11:40:00+03:00","active_duration_seconds":6000,"paid_amount_kopecks":150000}],"pagination":{"page":1,"page_size":20,"has_next":false}}';
    final bridge = FakeHistoryBridge(
      historyResponse: const NativeApiResponse(
        httpStatus: 200,
        body: summaryJson,
        networkFailure: false,
      ),
      detailResponse: const NativeApiResponse(
        httpStatus: 200,
        networkFailure: false,
        body:
            '{"id":"10000000-0000-4000-8000-000000000001","status":"simulated","started_at":"2026-08-24T10:00:00+03:00","finished_at":"2026-08-24T11:40:00+03:00","server_active_duration_seconds":6000,"steps":9400,"payout":{"status":"succeeded","amount_kopecks":150000,"credited_amount_kopecks":150000}}',
      ),
    );
    final controller = AppController(bridge)
      ..data = const AppData(
        activities: [],
        settings: AppSettings(
          serverUrl: 'https://runsom.terminalka.org',
          apiToken: 'secret',
          isAuthorized: true,
        ),
      );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildRunsomTheme(),
        home: Scaffold(body: HistoryScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2026'), findsOneWidget);
    expect(find.text('Август'), findsOneWidget);
    expect(find.text('ОПЛАЧЕНО'), findsOneWidget);
    expect(find.text('+1 500 ₽'), findsOneWidget);

    await tester.tap(find.text('ОПЛАЧЕНО'));
    await tester.pumpAndSettle();

    expect(find.text('Оплачено'), findsOneWidget);
    expect(find.text('Выплата успешно выполнена.'), findsOneWidget);
    expect(find.text('СИМУЛЯЦИЯ'), findsOneWidget);
    expect(find.text('9400'), findsOneWidget);
  });

  test(
    'wallet formats rubles without fractions and kopecks below one ruble',
    () {
      expect(formatWalletBalance(324499), '3 244 руб.');
      expect(formatWalletBalance(25000), '250 руб.');
      expect(formatWalletBalance(99), '99 коп.');
      expect(formatWalletBalance(0), '0 руб.');
    },
  );

  test(
    'wallet keeps the last successful balance after a temporary error',
    () async {
      final bridge = FakeHistoryBridge(
        historyResponse: const NativeApiResponse(
          httpStatus: 200,
          body:
              '{"activities":[],"pagination":{"page":1,"page_size":20,"has_next":false}}',
          networkFailure: false,
        ),
      );
      final controller = AppController(bridge)
        ..data = const AppData(
          activities: [],
          settings: AppSettings(
            serverUrl: 'https://runsom.terminalka.org',
            apiToken: 'secret',
            isAuthorized: true,
          ),
        );

      expect(await controller.refreshWallet(), isTrue);
      expect(controller.walletBalance?.balanceKopecks, 25000);
      expect(bridge.persistedJson, contains('wallet_cache'));

      bridge.walletResponse = const NativeApiResponse(
        httpStatus: 502,
        body:
            '{"error":{"code":"wallet_unavailable","message":"Wallet balance is temporarily unavailable"}}',
        networkFailure: false,
        errorCode: 'wallet_unavailable',
        errorMessage: 'Wallet balance is temporarily unavailable',
      );
      expect(await controller.refreshWallet(), isFalse);
      expect(controller.walletBalance?.balanceKopecks, 25000);
      expect(controller.walletError, isNotNull);
    },
  );

  testWidgets('home hides the wallet balance during an active workout', (
    tester,
  ) async {
    final controller = AppController(NativeBridge())
      ..data = AppData(
        activities: const [],
        settings: const AppSettings(
          serverUrl: 'https://runsom.terminalka.org',
          apiToken: 'secret',
          isAuthorized: true,
        ),
        walletCache: WalletBalanceCache(
          serverUrl: 'https://runsom.terminalka.org',
          balance: const WalletBalance(balanceKopecks: 25000, currency: 'RUB'),
          updatedAt: DateTime.parse('2026-08-26T10:00:00+03:00'),
        ),
      );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildRunsomTheme(),
        home: HomeScreen(controller: controller),
      ),
    );
    expect(find.text('250 руб.'), findsOneWidget);

    controller.activeWorkout = ActiveWorkout(
      id: '10000000-0000-4000-8000-000000000001',
      startedAt: DateTime.parse('2026-08-26T10:00:00+03:00'),
      endedAt: DateTime.parse('2026-08-26T10:10:00+03:00'),
      activeSeconds: 600,
      totalSeconds: 600,
      isPaused: false,
      steps: 1000,
      hasStepSensor: true,
      motionSeconds: 500,
      trackingGapSeconds: 0,
      timeChanged: false,
      pauses: const [],
      deviceTimezone: 'Europe/Moscow',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRunsomTheme(),
        home: HomeScreen(controller: controller),
      ),
    );
    expect(find.text('250 руб.'), findsNothing);
    expect(find.text('АКТИВНОЕ ВРЕМЯ'), findsOneWidget);
  });

  test('a local transition to paid refreshes the wallet once', () async {
    final paidActivity = sampleActivity(
      delivery: DeliveryStatus.complete,
      server: ServerActivityStatus.accepted,
      payout: PayoutStatus.succeeded,
    );
    final bridge = FakeHistoryBridge(
      historyResponse: const NativeApiResponse(
        httpStatus: 200,
        body:
            '{"activities":[],"pagination":{"page":1,"page_size":20,"has_next":false}}',
        networkFailure: false,
      ),
      syncResponse: jsonEncode(
        AppData(
          activities: [paidActivity],
          settings: const AppSettings(
            serverUrl: 'https://runsom.terminalka.org',
            apiToken: 'secret',
            isAuthorized: true,
          ),
        ).toJson(),
      ),
    );
    final controller = AppController(bridge)
      ..data = AppData(
        activities: [sampleActivity()],
        settings: const AppSettings(
          serverUrl: 'https://runsom.terminalka.org',
          apiToken: 'secret',
          isAuthorized: true,
        ),
      );

    await controller.syncNow();
    for (
      var attempt = 0;
      attempt < 10 && controller.walletBalance == null;
      attempt += 1
    ) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(bridge.walletRequestCount, 1);
    expect(controller.walletBalance?.balanceKopecks, 25000);
  });
}
