import 'dart:async';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../formatters.dart';
import '../models/activity_history.dart';
import '../theme.dart';
import '../widgets/runsom_widgets.dart';
import 'activity_detail_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({required this.controller, super.key});

  final AppController controller;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_loadMoreIfNeeded);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.controller.refreshHistory());
    });
  }

  void _loadMoreIfNeeded() {
    if (_scrollController.position.extentAfter < 500) {
      unawaited(widget.controller.loadMoreHistory());
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_loadMoreIfNeeded)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final activities = widget.controller.historyActivities;
      return RefreshIndicator(
        onRefresh: widget.controller.refreshHistory,
        color: ink,
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 24, 20, 0),
              sliver: SliverToBoxAdapter(
                child: RunsomHeader(
                  eyebrow: 'Протокол исполнен',
                  title: 'История',
                ),
              ),
            ),
            if (widget.controller.historyLoading && activities.isNotEmpty)
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(20, 18, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    color: ink,
                    backgroundColor: Color(0xFFE5E5DF),
                  ),
                ),
              ),
            if (widget.controller.historyError != null && activities.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: _CachedDataNotice(
                    message: widget.controller.historyError!,
                    onRetry: widget.controller.refreshHistory,
                  ),
                ),
              ),
            if (activities.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyHistory(
                  loading: widget.controller.historyLoading,
                  error: widget.controller.historyError,
                  onRetry: widget.controller.refreshHistory,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
                sliver: SliverList.list(
                  children: _buildGroupedActivities(context, activities),
                ),
              ),
            if (activities.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 110),
                  child: _HistoryFooter(
                    loading: widget.controller.historyLoadingMore,
                    hasNext: widget.controller.historyHasNext,
                    updatedAt: widget.controller.historyUpdatedAt,
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  List<Widget> _buildGroupedActivities(
    BuildContext context,
    List<ActivityHistoryItem> activities,
  ) {
    final widgets = <Widget>[];
    int? currentYear;
    int? currentMonth;
    for (final activity in activities) {
      final local = activity.finishedAt.toLocal();
      if (local.year != currentYear) {
        if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 28));
        currentYear = local.year;
        currentMonth = null;
        widgets.add(_YearHeader(year: local.year));
      }
      if (local.month != currentMonth) {
        currentMonth = local.month;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 10),
            child: Text(
              formatMonthName(local),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        );
      }
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _ActivityHistoryCard(
            activity: activity,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => ActivityDetailScreen(
                  controller: widget.controller,
                  summary: activity,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }
}

class _YearHeader extends StatelessWidget {
  const _YearHeader({required this.year});

  final int year;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        '$year',
        style: Theme.of(
          context,
        ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900),
      ),
      const SizedBox(width: 14),
      const Expanded(child: Divider(height: 2, thickness: 2)),
    ],
  );
}

class _ActivityHistoryCard extends StatelessWidget {
  const _ActivityHistoryCard({required this.activity, required this.onTap});

  final ActivityHistoryItem activity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final statusColor = historyOutcomeColor(activity.outcome);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: historyOutcomeSurface(activity.outcome),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      historyOutcomeTitle(activity.outcome).toUpperCase(),
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .7,
                      ),
                    ),
                  ),
                  if (activity.simulated) ...[
                    const SizedBox(width: 7),
                    const Tooltip(
                      message: 'Симулированная выплата',
                      child: Icon(
                        Icons.science_outlined,
                        size: 20,
                        color: Color(0xFF68747C),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (activity.paidAmountKopecks case final amount?)
                    Text(
                      formatPayout(amount),
                      style: const TextStyle(
                        color: Color(0xFF328A37),
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -.4,
                      ),
                    ),
                  const SizedBox(width: 3),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 22,
                    color: Color(0xFF90989C),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              Text(
                formatHistoryDateTime(activity.finishedAt),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  const Icon(
                    Icons.timer_outlined,
                    size: 17,
                    color: Color(0xFF68747C),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    'Полезное время · ${formatDuration(activity.activeDurationSeconds)}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF68747C),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CachedDataNotice extends StatelessWidget {
  const _CachedDataNotice({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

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
            message,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          tooltip: 'Повторить',
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
  );
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({
    required this.loading,
    required this.error,
    required this.onRetry,
  });

  final bool loading;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 30, 32, 110),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          const CircularProgressIndicator(color: ink)
        else
          Icon(
            error == null ? Icons.route_outlined : Icons.cloud_off_outlined,
            size: 54,
            color: const Color(0xFF899297),
          ),
        const SizedBox(height: 20),
        Text(
          loading
              ? 'Поднимаем архив…'
              : error == null
              ? 'Здесь пока пусто'
              : 'История пока недоступна',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          loading
              ? 'Runsom запрашивает активности у сервера.'
              : error ?? 'Завершённые активности появятся после отправки.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF68747C)),
        ),
        if (!loading && error != null) ...[
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Повторить'),
          ),
        ],
      ],
    ),
  );
}

class _HistoryFooter extends StatelessWidget {
  const _HistoryFooter({
    required this.loading,
    required this.hasNext,
    required this.updatedAt,
  });

  final bool loading;
  final bool hasNext;
  final DateTime? updatedAt;

  @override
  Widget build(BuildContext context) => Center(
    child: loading
        ? const Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(strokeWidth: 2, color: ink),
          )
        : Text(
            hasNext
                ? 'Прокрутите ниже, чтобы загрузить ещё'
                : updatedAt == null
                ? 'Весь архив загружен'
                : 'Весь архив загружен · ${formatTime(updatedAt!)}',
            style: const TextStyle(
              color: Color(0xFF899297),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
  );
}
