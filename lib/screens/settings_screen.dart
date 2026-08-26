import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../theme.dart';
import '../widgets/runsom_widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({required this.controller, super.key});
  final AppController controller;

  Future<void> _disconnect(BuildContext context) async {
    if (controller.activeWorkout != null) return;
    final discarded = controller.discardedOnDisconnectCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.link_off_rounded),
        title: const Text('Отключиться от Runsom?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'API-токен будет удалён с устройства. Адрес сервера останется на экране следующего подключения.',
            ),
            if (discarded > 0) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFE6D5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Будет безвозвратно удалено незавершённых записей: $discarded.',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF8D461B),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Кеш серверной истории и баланса будет удалён. После нового подключения данные загрузятся заново.',
              style: TextStyle(color: Color(0xFF69747A)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Отключиться'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final disconnected = await controller.disconnectConnection();
    if (!disconnected && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала завершите активную тренировку.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final workoutActive = controller.activeWorkout != null;
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 100),
        children: [
          const RunsomHeader(eyebrow: 'Пульт управления', title: 'Настройки'),
          const SizedBox(height: 22),
          _Section(
            title: 'Подключение',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.verified_rounded, color: Color(0xFF328A37)),
                    SizedBox(width: 10),
                    Text(
                      'Подключено',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF328A37),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text(
                  'АДРЕС СЕРВЕРА',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                    color: Color(0xFF7A848A),
                  ),
                ),
                const SizedBox(height: 5),
                SelectionArea(
                  child: Text(
                    controller.data.settings.serverUrl,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.key_rounded, size: 18, color: Color(0xFF6D787E)),
                    SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'API-токен сохранён в защищённом хранилище и не отображается.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: Color(0xFF6D787E),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Divider(),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: workoutActive
                        ? null
                        : () => _disconnect(context),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Отключиться от Runsom'),
                  ),
                ),
                if (workoutActive) ...[
                  const SizedBox(height: 9),
                  const Text(
                    'Отключение недоступно, пока идёт тренировка.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF9A5B2C)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          _Section(
            title: 'Поведение',
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: controller.data.settings.vibrationEnabled,
              activeThumbColor: ink,
              activeTrackColor: acid,
              title: const Text(
                'Вибрация',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text('Старт, пауза, продолжение и финиш'),
              onChanged: controller.updateVibration,
            ),
          ),
          const SizedBox(height: 18),
          _Section(
            title: 'Надёжность',
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, color: ink),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Таймер и шагомер работают в Android foreground service. '
                    'Не ограничивайте Runsom в настройках батареи Redmi.',
                    style: TextStyle(color: Color(0xFF657078)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
          const Center(
            child: Text(
              'RUNSOM TRACKER · API V1',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
                color: Color(0xFF758087),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 9),
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
            color: Color(0xFF68747B),
          ),
        ),
      ),
      Card(
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ],
  );
}
