import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../formatters.dart';
import '../models/workout.dart';

class RunsomHeader extends StatelessWidget {
  const RunsomHeader({required this.eyebrow, required this.title, super.key});

  final String eyebrow;
  final String title;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        eyebrow.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.8,
          color: Color(0xFF667179),
        ),
      ),
      const SizedBox(height: 4),
      Text(title, style: Theme.of(context).textTheme.headlineLarge),
    ],
  );
}

class LatestActivityCard extends StatelessWidget {
  const LatestActivityCard({
    required this.activity,
    required this.onRetry,
    super.key,
  });

  final Workout activity;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final color = activityStatusColor(activity);
    final retryable = activity.deliveryStatus != DeliveryStatus.complete;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0x14000000)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  activityStatusTitle(activity),
                  style: TextStyle(fontWeight: FontWeight.w900, color: color),
                ),
              ),
              Text(
                formatDate(activity.startedAt),
                style: const TextStyle(fontSize: 12, color: Color(0xFF758087)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _Value(
                  label: 'Активность',
                  value: formatDuration(activity.activeDurationSeconds),
                ),
              ),
              Expanded(
                child: _Value(label: 'Шаги', value: '${activity.steps}'),
              ),
              if (activity.payoutAmountKopecks != null)
                Expanded(
                  child: _Value(
                    label: 'Награда',
                    value: formatMoney(activity.payoutAmountKopecks!),
                  ),
                ),
            ],
          ),
          if (activityStatusMessage(activity) case final message?) ...[
            const SizedBox(height: 14),
            Text(
              message,
              style: const TextStyle(color: Color(0xFF667179), height: 1.35),
            ),
          ],
          if (activity.lastDeliveryError != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F2EF),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ДИАГНОСТИКА ОТПРАВКИ',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                      color: Color(0xFF68747C),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SelectionArea(
                    child: Text(
                      activityDiagnosticText(activity),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        height: 1.45,
                        color: Color(0xFF465158),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: activityDiagnosticText(activity)),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Диагностика скопирована без токена'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Скопировать'),
                  ),
                ],
              ),
            ),
          ],
          if (retryable && activity.lastDeliveryError != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Повторить сейчас'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label.toUpperCase(),
        style: const TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w900,
          letterSpacing: 1,
          color: Color(0xFF8B9499),
        ),
      ),
      const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
    ],
  );
}
