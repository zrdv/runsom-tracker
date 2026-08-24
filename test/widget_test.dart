import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runsom_tracker/app_controller.dart';
import 'package:runsom_tracker/formatters.dart';
import 'package:runsom_tracker/models/app_data.dart';
import 'package:runsom_tracker/models/workout.dart';
import 'package:runsom_tracker/screens/connection_screen.dart';
import 'package:runsom_tracker/screens/settings_screen.dart';
import 'package:runsom_tracker/services/native_bridge.dart';
import 'package:runsom_tracker/theme.dart';
import 'package:runsom_tracker/widgets/runsom_widgets.dart';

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
}
