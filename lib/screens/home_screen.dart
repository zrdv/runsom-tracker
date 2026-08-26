import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../formatters.dart';
import '../models/workout.dart';
import '../theme.dart';
import '../widgets/runsom_widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({required this.controller, super.key});
  final AppController controller;

  Future<void> _refreshBalance(BuildContext context) async {
    final success = await controller.refreshWallet();
    if (!success && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            controller.walletBalance == null
                ? 'Не удалось получить баланс.'
                : 'Не удалось обновить баланс. Последнее значение сохранено.',
          ),
        ),
      );
    }
  }

  Future<void> _start(BuildContext context) async {
    final permissions = await controller.ensureStartPermissions();
    if (!context.mounted) return;
    if (!permissions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Без уведомления Android не даст надёжно вести тренировку.',
          ),
        ),
      );
      return;
    }
    if (!await controller.hasBatteryExemption() && context.mounted) {
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.battery_alert_rounded),
          title: const Text('Redmi может остановить шагомер'),
          content: const Text(
            'Разрешите Runsom Tracker работать без ограничений батареи. '
            'Иначе Android может остановить таймер и датчики в кармане.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Начать всё равно'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Открыть настройки'),
            ),
          ],
        ),
      );
      if (openSettings == true) {
        await controller.openBatterySettings();
        return;
      }
    }
    await controller.startWorkout();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final active = controller.activeWorkout;
      final latest = controller.latestActivity;
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 100),
        children: [
          const RunsomHeader(
            eyebrow: 'Runsom Tracker',
            title: 'Условия сами себя\nне выполнят.',
          ),
          const SizedBox(height: 22),
          if (active == null) ...[
            _WalletBalanceCard(
              balanceKopecks: controller.walletBalance?.balanceKopecks,
              loading: controller.walletLoading,
              error: controller.walletError,
              updatedAt: controller.walletUpdatedAt,
              onRefresh: () => _refreshBalance(context),
            ),
            const SizedBox(height: 12),
            _StartCard(busy: controller.busy, onStart: () => _start(context)),
          ] else
            _ActiveCard(controller: controller, workout: active),
          if (latest != null) ...[
            const SizedBox(height: 28),
            Text(
              'Последняя активность',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 10),
            LatestActivityCard(
              activity: latest,
              onRetry: controller.retryLatest,
            ),
          ],
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFEDEDE8),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.cloud_done_outlined, size: 20),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Интернет во время тренировки не нужен. После финиша запись '
                    'останется на устройстве и отправится при появлении сети.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF647077)),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _WalletBalanceCard extends StatelessWidget {
  const _WalletBalanceCard({
    required this.balanceKopecks,
    required this.loading,
    required this.error,
    required this.updatedAt,
    required this.onRefresh,
  });

  final int? balanceKopecks;
  final bool loading;
  final String? error;
  final DateTime? updatedAt;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final hasBalance = balanceKopecks != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 17),
      decoration: BoxDecoration(
        color: ink,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 17,
                      color: acid,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'В STORAGEWALLET',
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  hasBalance
                      ? formatWalletBalance(balanceKopecks!)
                      : loading
                      ? 'Обновляем…'
                      : 'Баланс недоступен',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    color: hasBalance ? acid : Colors.white,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -.8,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  error != null
                      ? hasBalance
                            ? 'Не удалось обновить · показано последнее значение'
                            : 'Не удалось получить данные от Runsom'
                      : loading && hasBalance
                      ? 'Проверяем актуальную сумму…'
                      : updatedAt == null
                      ? 'Фактический баланс резервного кошелька'
                      : 'Обновлено в ${formatTime(updatedAt!)}',
                  style: TextStyle(
                    color: error != null
                        ? const Color(0xFFFFB273)
                        : Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Обновить баланс',
            onPressed: loading ? null : onRefresh,
            style: IconButton.styleFrom(
              backgroundColor: Colors.white12,
              disabledBackgroundColor: Colors.white10,
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white38,
            ),
            icon: loading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white70,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({required this.busy, required this.onStart});
  final bool busy;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: acid,
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: ink, width: 2),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.directions_run_rounded, size: 38),
        const SizedBox(height: 28),
        Text(
          'Начать отбывать\nсобственные условия.',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 9),
        const Text('Интернет и GPS не нужны. Шагомер останется с вами.'),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: busy ? null : onStart,
          icon: busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.play_arrow_rounded),
          label: const Text('Начать активность'),
        ),
      ],
    ),
  );
}

class _ActiveCard extends StatelessWidget {
  const _ActiveCard({required this.controller, required this.workout});
  final AppController controller;
  final ActiveWorkout workout;

  Future<void> _finish(BuildContext context) async {
    final tooShort = workout.activeSeconds < 600;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          tooShort ? Icons.delete_forever_outlined : Icons.flag_outlined,
        ),
        title: Text(
          tooShort ? 'Тренировка не сохранится' : 'Закончить тренировку?',
        ),
        content: Text(
          tooShort
              ? 'Если закончить тренировку раньше 10 минут, она не будет сохранена.'
              : 'Активность сохранится на устройстве и будет отправлена серверу.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Продолжить'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Закончить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final saved = await controller.finishWorkout();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? 'Активность сохранена и поставлена в очередь.'
              : 'Короткая тренировка отменена.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: ink,
      borderRadius: BorderRadius.circular(30),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: workout.isPaused ? orange : acid,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                workout.isPaused ? 'ПАУЗА' : 'В ДВИЖЕНИИ',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1,
                ),
              ),
            ),
            const Spacer(),
            Text(
              formatTime(workout.startedAt),
              style: const TextStyle(
                color: Colors.white54,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        const Text(
          'АКТИВНОЕ ВРЕМЯ',
          style: TextStyle(
            color: Colors.white54,
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 8),
        FittedBox(
          child: Text(
            formatDuration(workout.activeSeconds),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 62,
              fontWeight: FontWeight.w900,
              letterSpacing: -3,
            ),
          ),
        ),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Всего ${formatDuration(workout.totalSeconds)}',
                style: const TextStyle(color: Colors.white60),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Text('·', style: TextStyle(color: Colors.white38)),
              ),
              Icon(
                workout.hasStepSensor
                    ? Icons.directions_walk_rounded
                    : Icons.sensors_off_rounded,
                color: workout.hasStepSensor ? acid : orange,
                size: 17,
              ),
              const SizedBox(width: 5),
              Text(
                workout.hasStepSensor
                    ? '${workout.steps} шагов'
                    : 'только таймер',
                style: const TextStyle(color: Colors.white60),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white12,
                  foregroundColor: Colors.white,
                ),
                onPressed: controller.togglePause,
                icon: Icon(
                  workout.isPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                ),
                label: Text(workout.isPaused ? 'Продолжить' : 'Пауза'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: acid,
                  foregroundColor: ink,
                ),
                onPressed: () => _finish(context),
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Закончить'),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
