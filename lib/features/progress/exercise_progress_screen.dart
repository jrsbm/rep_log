import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/exercise_types.dart';
import '../../data/providers.dart';
import '../../data/repositories/workout_repository.dart';
import '../common/format.dart';
import '../workout/workout_screen.dart';
import 'progress_metrics.dart';

class ExerciseProgressScreen extends ConsumerStatefulWidget {
  const ExerciseProgressScreen({super.key, required this.exercise});
  final Exercise exercise;

  @override
  ConsumerState<ExerciseProgressScreen> createState() =>
      _ExerciseProgressScreenState();
}

class _ExerciseProgressScreenState
    extends ConsumerState<ExerciseProgressScreen> {
  ProgressMetric? _selected;

  @override
  Widget build(BuildContext context) {
    final exercise = widget.exercise;
    final type = exercise.type;
    final metrics = ProgressMetric.forType(type);
    final metric = _selected ?? (metrics.isEmpty ? null : metrics.first);
    final sessions = ref.watch(exerciseSessionsProvider(exercise.id));
    final theme = Theme.of(context);
    final series = progressSeries(sided: exercise.isUnilateral);

    return Scaffold(
      appBar: AppBar(title: Text(exercise.name)),
      body: sessions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Something went wrong: $e')),
        data: (list) {
          if (list.isEmpty || metric == null) {
            return const Center(
              child: Text('No sets logged for this exercise yet.',
                  textAlign: TextAlign.center),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final m in metrics)
                    ChoiceChip(
                      label: Text(m.label),
                      selected: m == metric,
                      onSelected: (_) => setState(() => _selected = m),
                    ),
                ],
              ),
              if (metric.lowerIsBetter)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Lower is better',
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                ),
              const SizedBox(height: 16),
              _ProgressChart(metric: metric, sessions: list, series: series),
              const SizedBox(height: 24),
              Text('Personal bests', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final s in series)
                _PersonalBests(
                  type: type,
                  metrics: metrics,
                  sessions: list,
                  series: s,
                ),
              const SizedBox(height: 16),
              Text('History', style: theme.textTheme.titleMedium),
              for (final session in list.reversed)
                ListTile(
                  key: ValueKey(session.workoutId),
                  contentPadding: EdgeInsets.zero,
                  title:
                      Text(DateFormat('EEE d MMM yyyy').format(session.date)),
                  subtitle: Text(session.sets
                      .map((s) => formatSetWithSide(s, type))
                      .join(', ')),
                  onTap: () => openWorkout(context, ref, session.workoutId),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ProgressChart extends StatelessWidget {
  const _ProgressChart({
    required this.metric,
    required this.sessions,
    required this.series,
  });

  final ProgressMetric metric;
  final List<ExerciseSession> sessions;
  final List<ProgressSeries> series;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final colors = [theme.colorScheme.primary, theme.colorScheme.tertiary];

    final bars = <LineChartBarData>[];
    final legend = <(String, Color)>[];
    double? lo;
    double? hi;

    for (var i = 0; i < series.length; i++) {
      final points = sessionPoints(metric, sessions, series[i].include);
      if (points.isEmpty) continue;
      final color = colors[i % colors.length];
      for (final p in points) {
        lo = lo == null ? p.$2 : min(lo, p.$2);
        hi = hi == null ? p.$2 : max(hi, p.$2);
      }
      bars.add(LineChartBarData(
        spots: [for (final p in points) FlSpot(p.$1.toDouble(), p.$2)],
        isCurved: false,
        color: color,
        barWidth: 3,
        dotData: const FlDotData(show: true),
      ));
      final label = series[i].label;
      if (label != null) legend.add((label, color));
    }

    if (bars.isEmpty || lo == null || hi == null) {
      return SizedBox(
        height: 120,
        child: Center(child: Text('Nothing to chart for "${metric.label}" yet.')),
      );
    }

    final n = sessions.length;
    final range = hi - lo;
    final pad = range < 1e-9 ? max(1.0, hi.abs() * 0.1) : range * 0.15;
    final interval = max(1, (n / 4).ceil()).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (legend.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (final (label, color) in legend) ...[
                  Icon(Icons.circle, size: 12, color: color),
                  const SizedBox(width: 4),
                  Text(label, style: small),
                  const SizedBox(width: 16),
                ],
              ],
            ),
          ),
        SizedBox(
          height: 240,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 16, 0),
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: max(1, n - 1).toDouble(),
                minY: max(0.0, lo - pad),
                maxY: hi + pad,
                lineBarsData: bars,
                gridData: const FlGridData(show: true, drawVerticalLine: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 48,
                      getTitlesWidget: (v, meta) =>
                          Text(metric.axisLabel(v), style: small),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: interval,
                      getTitlesWidget: (v, meta) {
                        final i = v.round();
                        if (i < 0 || i >= n || (v - i).abs() > 0.01) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                              DateFormat('d MMM').format(sessions[i].date),
                              style: small),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipItems: (spots) => [
                      for (final s in spots)
                        LineTooltipItem(
                          '${DateFormat('d MMM').format(sessions[s.x.round().clamp(0, n - 1).toInt()].date)}\n'
                          '${metric.format(s.y)}',
                          const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PersonalBests extends StatelessWidget {
  const _PersonalBests({
    required this.type,
    required this.metrics,
    required this.sessions,
    required this.series,
  });

  final TrackingType type;
  final List<ProgressMetric> metrics;
  final List<ExerciseSession> sessions;
  final ProgressSeries series;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = DateFormat('d MMM yyyy');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (series.label != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(series.label!, style: theme.textTheme.titleSmall),
              ),
            for (final m in metrics)
              Builder(builder: (_) {
                final best = personalBest(m, sessions, include: series.include);
                final detail = best == null
                    ? null
                    : [
                        if (best.set != null) formatSet(best.set!, type),
                        date.format(best.date),
                      ].join(' · ');
                return ListTile(
                  dense: true,
                  title: Text(m.label),
                  subtitle: detail == null ? null : Text(detail),
                  trailing: Text(
                    best == null ? '—' : m.format(best.value),
                    style: theme.textTheme.titleSmall,
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}