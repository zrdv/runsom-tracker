import 'dart:async';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../formatters.dart';
import '../models/activity_history.dart';
import '../theme.dart';

class ActivityDetailScreen extends StatefulWidget {
  const ActivityDetailScreen({
    required this.controller,
    required this.summary,
    super.key,
  });

  final AppController controller;
  final ActivityHistoryItem summary;

  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> {
  ActivityDetail? _detail;
  Timer? _pollTimer;
  bool _loading = false;
  String? _error;

  ActivityOutcome get _outcome => _detail?.outcome ?? widget.summary.outcome;

  @override
  void initState() {
    super.initState();
    _detail = widget.controller.cachedActivityDetail(widget.summary.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refresh());
    });
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_loading) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      _loading = true;
    }
    try {
      final detail = await widget.controller.refreshActivityDetail(
        widget.summary.id,
      );
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _error = null;
      });
      _configurePolling();
    } on HistoryRequestException catch (error) {
      if (!mounted) return;
      if (!silent || _detail == null) {
        setState(() => _error = error.message);
      }
      _configurePolling();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _configurePolling() {
    _pollTimer?.cancel();
    if (_outcome == ActivityOutcome.processing) {
      _pollTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(_refresh(silent: true)),
      );
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Активность'),
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: ink,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 42),
          children: [
            _StatusPanel(
              outcome: _outcome,
              simulated: detail?.simulated ?? widget.summary.simulated,
            ),
            if (_loading && detail != null) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(
                minHeight: 3,
                color: ink,
                backgroundColor: Color(0xFFE5E5DF),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 14),
              _DetailError(message: _error!, onRetry: _refresh),
            ],
            const SizedBox(height: 18),
            if (detail == null && _loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 70),
                child: Center(child: CircularProgressIndicator(color: ink)),
              )
            else ...[
              if (historyReasonText(_outcome, detail?.reasonCode)
                  case final reason?) ...[
                _ReasonCard(reason: reason),
                const SizedBox(height: 18),
              ],
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      icon: Icons.timer_outlined,
                      label: 'Полезное время',
                      value: formatDuration(
                        detail != null && detail.activeDurationSeconds > 0
                            ? detail.activeDurationSeconds
                            : widget.summary.activeDurationSeconds,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _MetricCard(
                      icon: Icons.directions_walk_rounded,
                      label: 'Шаги',
                      value: detail == null ? '—' : '${detail.steps}',
                    ),
                  ),
                ],
              ),
              if ((detail?.paidAmountKopecks ??
                      widget.summary.paidAmountKopecks)
                  case final amount?) ...[
                const SizedBox(height: 18),
                _PayoutCard(
                  amount: amount,
                  simulated: detail?.simulated ?? widget.summary.simulated,
                ),
              ],
              const SizedBox(height: 26),
              Text('ВРЕМЯ', style: _sectionLabelStyle),
              const SizedBox(height: 9),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(17),
                  child: Column(
                    children: [
                      _DateRow(
                        label: 'Начало',
                        value: detail?.startedAt == null
                            ? '—'
                            : formatDateTime(
                                detail!.startedAt!,
                                showDate: true,
                              ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 13),
                        child: Divider(height: 1),
                      ),
                      _DateRow(
                        label: 'Завершение',
                        value: formatDateTime(
                          detail?.finishedAt ?? widget.summary.finishedAt,
                          showDate: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text('ID АКТИВНОСТИ', style: _sectionLabelStyle),
              const SizedBox(height: 7),
              SelectionArea(
                child: Text(
                  widget.summary.id,
                  style: const TextStyle(
                    color: Color(0xFF68747C),
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _sectionLabelStyle = TextStyle(
  fontSize: 10,
  fontWeight: FontWeight.w900,
  letterSpacing: 1.2,
  color: Color(0xFF68747C),
);

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({required this.outcome, required this.simulated});

  final ActivityOutcome outcome;
  final bool simulated;

  @override
  Widget build(BuildContext context) {
    final color = historyOutcomeColor(outcome);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: historyOutcomeSurface(outcome),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                switch (outcome) {
                  ActivityOutcome.processing => Icons.hourglass_top_rounded,
                  ActivityOutcome.paid => Icons.check_circle_outline_rounded,
                  ActivityOutcome.notPaid => Icons.money_off_csred_outlined,
                  ActivityOutcome.rejected => Icons.block_rounded,
                },
                color: color,
                size: 28,
              ),
              const Spacer(),
              if (simulated)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .65),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.science_outlined, size: 16),
                      SizedBox(width: 6),
                      Text(
                        'СИМУЛЯЦИЯ',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .8,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            historyOutcomeTitle(outcome),
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(color: color),
          ),
          const SizedBox(height: 6),
          Text(
            historyOutcomeMessage(outcome),
            style: const TextStyle(color: Color(0xFF526068)),
          ),
        ],
      ),
    );
  }
}

class _ReasonCard extends StatelessWidget {
  const _ReasonCard({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFF0F0EC),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline_rounded, size: 21),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ПРИЧИНА', style: _sectionLabelStyle),
              const SizedBox(height: 5),
              Text(reason, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: const Color(0xFF68747C)),
          const SizedBox(height: 16),
          Text(label.toUpperCase(), style: _sectionLabelStyle),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              letterSpacing: -.3,
            ),
          ),
        ],
      ),
    ),
  );
}

class _PayoutCard extends StatelessWidget {
  const _PayoutCard({required this.amount, required this.simulated});

  final int amount;
  final bool simulated;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: acid,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: ink, width: 1.5),
    ),
    child: Row(
      children: [
        const Icon(Icons.account_balance_wallet_outlined, size: 28),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                simulated ? 'СИМУЛЯЦИЯ ВЫПЛАТЫ' : 'ВЫПЛАЧЕНО',
                style: _sectionLabelStyle.copyWith(color: ink),
              ),
              Text(
                formatPayout(amount),
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _DateRow extends StatelessWidget {
  const _DateRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(label, style: const TextStyle(color: Color(0xFF68747C))),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
    ],
  );
}

class _DetailError extends StatelessWidget {
  const _DetailError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function({bool silent}) onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
    decoration: BoxDecoration(
      color: const Color(0xFFE9EAE6),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        const Icon(Icons.cloud_off_outlined, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '$message${_detailHint(message)}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          tooltip: 'Повторить',
          onPressed: () => onRetry(),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
  );

  String _detailHint(String value) => value.contains('сохранённые данные')
      ? ''
      : ' Сохранённые данные не изменены.';
}
