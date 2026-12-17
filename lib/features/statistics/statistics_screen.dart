import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/repositories/workout_repository.dart';
import '../../data/exercise_types.dart';
import '../common/format.dart';
import '../progress/exercise_progress_screen.dart';
import '../progress/progress_metrics.dart';
import 'statistics_calculator.dart';

enum _StatMetric {
  workouts('Workouts', 'Workouts'),
  volume('Volume', 'Volume'),
  sets('Sets', 'Total sets'),
  reps('Reps', 'Total reps');

  const _StatMetric(this.label, this.title);

  /// Text on the button, and the title above the chart.
  final String label;
  final String title;

  double valueOf(StatsBucket b) => switch (this) {
        _StatMetric.workouts => b.workouts.toDouble(),
        _StatMetric.volume => b.volume,
        _StatMetric.sets => b.sets.toDouble(),
        _StatMetric.reps => b.reps.toDouble(),
      };

  String format(double v, NumberFormat compact) => switch (this) {
        _StatMetric.volume => '${compact.format(v.round())} kg',
        _StatMetric.reps => compact.format(v.round()),
        _ => '${v.round()}',
      };

  Color color(ColorScheme scheme) => switch (this) {
        _StatMetric.workouts => scheme.primary,
        _StatMetric.volume => scheme.secondary,
        _StatMetric.sets => scheme.tertiary,
        _StatMetric.reps => scheme.primary,
      };
}

class StatisticsScreen extends ConsumerStatefulWidget {
  const StatisticsScreen({super.key});

  @override
  ConsumerState<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends ConsumerState<StatisticsScreen> {
  StatsPeriod _period = StatsPeriod.week;
  _StatMetric _metric = _StatMetric.workouts;

  @override
  Widget build(BuildContext context) {
    final summaries = ref.watch(workoutSummariesProvider);
    final histories = ref.watch(exerciseHistoriesProvider);
    final theme = Theme.of(context);

    final error = summaries.error ?? histories.error;
    final summaryList = summaries.value;
    final historyList = histories.value;

    Widget body;
    if (error != null) {
      body = Center(child: Text('Something went wrong: $error'));
    } else if (summaryList == null || historyList == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (summaryList.every((s) => s.exerciseNames.isEmpty)) {
      body = const Center(
        child: Text('Log a few workouts to see your statistics here.',
            textAlign: TextAlign.center),
      );
    } else {
      final buckets = buildBuckets(summaryList, _period);
      final events = findPrEvents(historyList);
      final compact = NumberFormat.compact();
      final colors = theme.colorScheme;

      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Records', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _RecentPrCard(event: events.isEmpty ? null : events.last),
          const SizedBox(height: 12),
          _BigThreeCard(histories: historyList),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                  child: Text('Over time', style: theme.textTheme.titleMedium)),
              SegmentedButton<StatsPeriod>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: StatsPeriod.week, label: Text('Weeks')),
                  ButtonSegment(value: StatsPeriod.month, label: Text('Months')),
                ],
                selected: {_period},
                onSelectionChanged: (s) => setState(() => _period = s.first),
              ),
            ],
          ),
          const SizedBox(height: 8),
                    _StatChart(
            title: _metric.title,
            period: _period,
            buckets: buckets,
            value: _metric.valueOf,
            format: (v) => _metric.format(v, compact),
            color: _metric.color(colors),
            footer: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_StatMetric>(
                showSelectedIcon: false,
                segments: [
                  for (final m in _StatMetric.values)
                    ButtonSegment(value: m, label: Text(m.label)),
                ],
                selected: {_metric},
                onSelectionChanged: (s) => setState(() => _metric = s.first),
              ),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Statistics')),
      body: body,
    );
  }
}

void _openProgress(BuildContext context, ExerciseHistory history) {
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ExerciseProgressScreen(exercise: history.exercise)));
}

class _RecentPrCard extends StatelessWidget {
  const _RecentPrCard({required this.event});
  final PrEvent? event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = event;
    if (e == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
              'No PRs yet. Beat your previous best on any exercise and it will show up here.'),
        ),
      );
    }

    final side = e.side;
    final name = side == null
        ? e.exercise.name
        : '${e.exercise.name} (${side.label.toLowerCase()})';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ExerciseProgressScreen(exercise: e.exercise))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Most recent PR',
                  style: theme.textTheme.labelLarge
                      ?.copyWith(color: theme.colorScheme.primary)),
              const SizedBox(height: 8),
              Text(name, style: theme.textTheme.titleMedium),
              Text('${e.metric.label}: ${e.metric.format(e.value)}',
                  style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                [
                  formatSet(e.set, e.exercise.type),
                  DateFormat('d MMM yyyy').format(e.date),
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              Text('Previous best: ${e.metric.format(e.previous)}',
                  style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _BigThreeCard extends StatelessWidget {
  const _BigThreeCard({required this.histories});
  final List<ExerciseHistory> histories;

  static const _names = ['Squat', 'Bench Press', 'Deadlift'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = DateFormat('d MMM yyyy');

    return Card(
      child: Column(
        children: [
          for (final name in _names)
            Builder(builder: (context) {
              final history = histories
                  .where((h) => h.exercise.name.toLowerCase() == name.toLowerCase())
                  .firstOrNull;
              ProgressMetric? metric;
              PersonalBest? best;
              if (history != null) {
                metric = primaryMetric(history.exercise.type);
                if (metric != null) {
                  best = personalBest(metric, history.sessions);
                }
              }

              return ListTile(
                title: Text(name),
                subtitle: best == null || metric == null
                    ? const Text('Not logged yet')
                    : Text([
                        metric.label,
                        if (best.set != null)
                          formatSet(best.set!, history!.exercise.type),
                        date.format(best.date),
                      ].join(' · ')),
                trailing: Text(
                  best == null || metric == null ? '—' : metric.format(best.value),
                  style: theme.textTheme.titleSmall,
                ),
                onTap: history == null ? null : () => _openProgress(context, history),
              );
            }),
        ],
      ),
    );
  }
}

class _StatChart extends StatelessWidget {
  const _StatChart({
    required this.title,
    required this.period,
    required this.buckets,
    required this.value,
    required this.format,
    required this.color,
    this.footer,
  });

  final String title;
  final StatsPeriod period;
  final List<StatsBucket> buckets;
  final double Function(StatsBucket) value;
  final String Function(double) format;
  final Color color;

  /// Shown below the chart, e.g. the buttons that switch the measure.
  final Widget? footer;

  String _label(int i) => period == StatsPeriod.week
      ? DateFormat('d MMM').format(buckets[i].start)
      : DateFormat('MMM').format(buckets[i].start);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final compact = NumberFormat.compact();
    final values = [for (final b in buckets) value(b)];
    final total = values.fold<double>(0, (a, b) => a + b);
    final maxValue = values.fold<double>(0, max);
    final n = values.length;

    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
                Text('${format(total)} in total', style: small),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 200,
              child: BarChart(
                BarChartData(
                  maxY: maxValue == 0 ? 1 : maxValue * 1.2,
                  alignment: BarChartAlignment.spaceAround,
                  gridData:
                      const FlGridData(show: true, drawVerticalLine: false),
                  borderData: FlBorderData(show: false),
                  barGroups: [
                    for (var i = 0; i < n; i++)
                      BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: values[i],
                            width: 12,
                            color: color,
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3)),
                          ),
                        ],
                      ),
                  ],
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 40,
                        getTitlesWidget: (v, meta) {
                          if (v != v.roundToDouble()) {
                            return const SizedBox.shrink();
                          }
                          return Text(compact.format(v), style: small);
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        interval: 1,
                        getTitlesWidget: (v, meta) {
                          final i = v.toInt();
                          // Every second label, ending with the current period.
                          if (i < 0 || i >= n || (n - 1 - i) % 2 != 0) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(_label(i), style: small),
                          );
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                          BarTooltipItem(
                        '${_label(group.x)}\n${format(rod.toY)}',
                        const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (footer != null) ...[
              const SizedBox(height: 16),
              footer!,
            ],
          ],
        ),
      ),
    );
  }
}