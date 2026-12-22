import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// A small price chart: green when the period ended higher, red when lower.
/// [line] draws a dashed horizontal level (e.g. a buy price), kept in view.
class Sparkline extends StatelessWidget {
  const Sparkline(this.values, {super.key, this.line});
  final List<double> values;
  final double? line;

  @override
  Widget build(BuildContext context) {
    final up = values.last >= values.first;
    final color = up ? gainColor : lossColor;
    double? minY, maxY;
    if (line != null) {
      final all = [...values, line!];
      final lo = all.reduce((a, b) => a < b ? a : b), hi = all.reduce((a, b) => a > b ? a : b);
      final pad = (hi - lo) * 0.06;
      minY = lo - pad;
      maxY = hi + pad;
    }
    return LineChart(
      LineChartData(
        minY: minY,
        maxY: maxY,
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        extraLinesData: line == null
            ? null
            : ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(
                    y: line!,
                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
                    strokeWidth: 1.2,
                    dashArray: [4, 3],
                  ),
                ],
              ),
        lineBarsData: [
          LineChartBarData(
            spots: [for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i])],
            isCurved: true,
            barWidth: 1.8,
            color: color,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [color.withValues(alpha: 0.25), color.withValues(alpha: 0)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
