import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../stats.dart';
import '../time_text.dart';
import 'common.dart';

const _axisInk = Color(0x99FFFFFF);
const _grid = Color(0x1FFFFFFF);

/// Stacked bars over time. Tap or drag across to read a bar; its values show above the chart.
class BarChart extends StatefulWidget {
  const BarChart(this.buckets, this.series, {this.height = 170, super.key});
  final List<Bucket> buckets;

  /// Hobby id, name and colour, from the bottom of the stack up.
  final List<(int, String, Color)> series;
  final double height;

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> with SingleTickerProviderStateMixin {
  int? _selected;
  late final _grow = AnimationController(vsync: this);
  late final _height = CurvedAnimation(parent: _grow, curve: Curves.easeOutCubic);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _grow.duration = motion(context, 500);
    if (!_grow.isCompleted) _grow.forward();
  }

  @override
  void dispose() {
    _height.dispose();
    _grow.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(BarChart old) {
    super.didUpdateWidget(old);
    if (old.buckets.length != widget.buckets.length || old.buckets.first.start != widget.buckets.first.start) {
      _selected = null;
      _grow.forward(from: 0);
    }
  }

  void _select(double x, double width, {bool toggle = false}) {
    final plot = width - _BarPainter.axisWidth;
    final i = (x / plot * widget.buckets.length).floor().clamp(0, widget.buckets.length - 1);
    if (i == _selected && !toggle) return;
    HapticFeedback.selectionClick();
    setState(() => _selected = i == _selected ? null : i);
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected == null ? null : widget.buckets[_selected!];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Fixed height, so the chart does not jump when a bar is selected.
        SizedBox(
          height: 44,
          width: double.infinity,
          child: selected == null
              ? const Text('Tap a bar for details', style: TextStyle(color: Colors.white38))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${selected.title} · ${selected.total == Duration.zero ? 'nothing' : short(selected.total)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (widget.series.length > 1)
                      Expanded(
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final (id, name, color) in widget.series)
                              if (selected.byHobby[id] case final d?)
                                Padding(
                                  padding: const EdgeInsets.only(right: 14),
                                  child: Row(
                                    children: [
                                      Dot(color),
                                      const SizedBox(width: 6),
                                      Text('$name ${short(d)}', style: const TextStyle(color: Colors.white70)),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) => Semantics(
            label: [
              for (final b in widget.buckets)
                if (b.total > Duration.zero) '${b.title}: ${short(b.total)}',
            ].join(', '),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _select(d.localPosition.dx, box.maxWidth, toggle: true),
              onHorizontalDragUpdate: (d) => _select(d.localPosition.dx, box.maxWidth),
              child: CustomPaint(
                size: Size(box.maxWidth, widget.height),
                painter: _BarPainter(
                  widget.buckets,
                  widget.series,
                  _selected,
                  DefaultTextStyle.of(context).style,
                  _height,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// A round step that gives at most four gridlines, in minutes.
int axisStep(Duration max) {
  const steps = [5, 10, 15, 30, 60, 120, 300, 600, 1200, 3000, 6000, 12000, 30000, 60000];
  return steps.firstWhere((s) => s * 4 >= max.inSeconds / 60, orElse: () => (max.inMinutes / 4).ceil());
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.buckets, this.series, this.selected, this.font, this.grown) : super(repaint: grown);

  /// From 0 to 1 while the bars rise.
  final Animation<double> grown;
  final List<Bucket> buckets;
  final List<(int, String, Color)> series;
  final int? selected;
  final TextStyle font;

  static const axisWidth = 40.0;
  static const _labels = 22.0;

  void _text(Canvas canvas, String text, Offset at, {double? centre, Color color = _axisInk}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: font.copyWith(fontSize: 11, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, centre == null ? at : Offset(centre - painter.width / 2, at.dy));
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Size(size.width - axisWidth, size.height - _labels);
    final longest = buckets.map((b) => b.total).reduce((a, b) => a > b ? a : b);
    final step = axisStep(longest);
    final top = step * max(1, (longest.inSeconds / 60 / step).ceil());
    double y(double minutes) => plot.height - minutes / top * (plot.height - 8);

    final line = Paint()
      ..color = _grid
      ..strokeWidth = 1;
    for (var m = 0; m <= top; m += step) {
      canvas.drawLine(Offset(0, y(m.toDouble())), Offset(plot.width, y(m.toDouble())), line);
      if (m > 0) {
        final label = m < 60 ? '${m}m' : (m % 60 == 0 ? '${m ~/ 60}h' : '${m ~/ 60}h ${m % 60}m');
        _text(canvas, label, Offset(plot.width + 8, y(m.toDouble()) - 7));
      }
    }

    final highlight = selected != null && buckets[selected!].total > Duration.zero;
    final band = plot.width / buckets.length;
    final width = min(24.0, max(2.0, band * 0.68));
    for (final (i, bucket) in buckets.indexed) {
      final centre = band * (i + 0.5);
      if (bucket.label.isNotEmpty) {
        _text(
          canvas,
          bucket.label,
          Offset(0, plot.height + 6),
          centre: centre,
          color: i == selected ? Colors.white : _axisInk,
        );
      }
      final parts = [
        for (final (id, _, color) in series)
          if (bucket.byHobby[id] case final d?) (d.inSeconds / 60 * grown.value, color),
      ];
      var below = 0.0;
      for (final (n, (minutes, color)) in parts.indexed) {
        final last = n == parts.length - 1;
        final bottom = y(below);
        below += minutes;
        // A 2 px gap between neighbours, unless the part is too thin to spare it.
        var ceiling = y(below);
        if (!last && bottom - ceiling > 4) ceiling += 2;
        final rect = Rect.fromLTRB(centre - width / 2, min(ceiling, bottom - 1), centre + width / 2, bottom);
        final round = last ? Radius.circular(min(4, min(width / 2, rect.height))) : Radius.zero;
        canvas.drawRRect(
          RRect.fromRectAndCorners(rect, topLeft: round, topRight: round),
          Paint()..color = !highlight || selected == i ? color : color.withValues(alpha: 0.35),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => true;
}

/// One square per day for the last year; the most recent week is on the right.
class YearHeatmap extends StatefulWidget {
  const YearHeatmap(this.days, this.now, this.color, {super.key});
  final Map<DateTime, Duration> days;
  final DateTime now;
  final Color color;

  @override
  State<YearHeatmap> createState() => _YearHeatmapState();
}

class _YearHeatmapState extends State<YearHeatmap> {
  static const _cell = 16.0;
  static const _months = 18.0;
  static const _weeks = 53;
  DateTime? _selected;

  static const _limits = [Duration.zero, Duration(minutes: 30), Duration(hours: 1), Duration(hours: 2)];
  static const _strengths = [0.3, 0.5, 0.75, 1.0];

  static Color shade(Duration d, Color color) {
    if (d <= Duration.zero) return const Color(0x12FFFFFF);
    return Color.alphaBlend(
      color.withValues(alpha: _strengths[_limits.lastIndexWhere((l) => d > l || l == Duration.zero)]),
      cardColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = addDays(weekOf(widget.now), -7 * (_weeks - 1));
    final active = widget.days.entries.where((e) => !e.key.isBefore(first)).length;
    final selected = _selected;
    final done = selected == null ? null : widget.days[selected];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          selected == null
              ? '$active active ${active == 1 ? 'day' : 'days'}'
              : '${dateText(selected)} · ${done == null ? 'nothing' : short(done)}',
          style: const TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Semantics(
            label: '$active active days in the last year',
            child: GestureDetector(
              onTapUp: (d) {
                final day = addDays(first, (d.localPosition.dx ~/ _cell) * 7 + (d.localPosition.dy - _months) ~/ _cell);
                if (d.localPosition.dy < _months || day.isAfter(widget.now)) return;
                HapticFeedback.selectionClick();
                setState(() => _selected = day == _selected ? null : day);
              },
              child: CustomPaint(
                size: const Size(_weeks * _cell, _months + 7 * _cell),
                painter: _HeatPainter(widget, first, _selected, DefaultTextStyle.of(context).style),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            for (final (label, d) in const [
              ('None', Duration.zero),
              ('Up to 30m', Duration(minutes: 1)),
              ('30m–1h', Duration(minutes: 31)),
              ('1–2h', Duration(minutes: 61)),
              ('Over 2h', Duration(minutes: 121)),
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(color: shade(d, widget.color), borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 5),
                  Text(label, style: const TextStyle(fontSize: 11, color: _axisInk)),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _HeatPainter extends CustomPainter {
  _HeatPainter(this.map, this.first, this.selected, this.font);
  final YearHeatmap map;
  final DateTime first;
  final DateTime? selected;
  final TextStyle font;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = _YearHeatmapState._cell;
    for (var week = 0; week < _YearHeatmapState._weeks; week++) {
      final monday = addDays(first, week * 7);
      // Name a month above the week that holds its first day.
      final sunday = addDays(monday, 6);
      if (sunday.day <= 7 && week < _YearHeatmapState._weeks - 1) {
        final text = TextPainter(
          text: TextSpan(
            text: monthNames[sunday.month - 1],
            style: font.copyWith(fontSize: 11, color: _axisInk),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas, Offset(week * cell, 0));
        text.dispose();
      }
      for (var i = 0; i < 7; i++) {
        final day = addDays(monday, i);
        if (day.isAfter(map.now)) break;
        final box = RRect.fromRectAndRadius(
          Rect.fromLTWH(week * cell, _YearHeatmapState._months + i * cell, cell - 2, cell - 2),
          const Radius.circular(4),
        );
        canvas.drawRRect(box, Paint()..color = _YearHeatmapState.shade(map.days[day] ?? Duration.zero, map.color));
        if (day == selected) {
          canvas.drawRRect(
            box.deflate(0.75),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = Colors.white,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_HeatPainter old) => true;
}
