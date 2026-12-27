import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../time_text.dart';
import '../tracker.dart';
import 'common.dart';

/// Shown when a session ends: what it added, and a celebration if it passed a milestone.
class SummaryScreen extends StatefulWidget {
  const SummaryScreen(this.result, {super.key});
  final SessionResult result;

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> with TickerProviderStateMixin {
  late final _count = AnimationController(vsync: this);
  late final _confetti = AnimationController(vsync: this, duration: const Duration(milliseconds: 3500));

  @override
  void initState() {
    super.initState();
    _count.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      if (widget.result.milestone == null) {
        HapticFeedback.lightImpact();
      } else {
        HapticFeedback.heavyImpact();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_count.isAnimating || _count.isCompleted) return;
    _count.duration = motion(context, 1600);
    _count.forward();
    if (widget.result.milestone != null && !MediaQuery.disableAnimationsOf(context)) _confetti.forward();
  }

  @override
  void dispose() {
    _count.dispose();
    _confetti.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final hobby = result.hobby;
    final tint = tintOf(hobby);
    final milestone = result.milestone;
    final text = comparison(result.total, hobby.name);
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.35),
                radius: 1.1,
                colors: [
                  tint.withValues(alpha: milestone == null ? 0.28 : 0.5),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            Text(hobby.emoji, style: const TextStyle(fontSize: 64)),
                            const SizedBox(height: 8),
                            if (milestone != null) ...[
                              FittedBox(
                                child: Text(
                                  '$milestone',
                                  style: const TextStyle(fontSize: 140, height: 1.05, fontWeight: FontWeight.w900),
                                ),
                              ),
                              Text(
                                'hours of ${hobby.name}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '+${short(result.worked)} this session',
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ] else ...[
                              Text(hobby.name, style: const TextStyle(fontSize: 20, color: Colors.white70)),
                              FittedBox(
                                child: Text(
                                  '+${short(result.worked)}',
                                  style: const TextStyle(fontSize: 84, fontWeight: FontWeight.w900),
                                ),
                              ),
                            ],
                            const SizedBox(height: 28),
                            // The total climbs from where it was to where it is now.
                            AnimatedBuilder(
                              animation: _count,
                              builder: (context, _) {
                                final part = Curves.easeOutCubic.transform(_count.value);
                                final shown = result.total - result.worked * (1 - part);
                                final (from, to) = milestonesAround(shown);
                                return Column(
                                  children: [
                                    Text(
                                      '${shown.inHours}h ${shown.inMinutes % 60}m',
                                      style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: tint),
                                    ),
                                    const SizedBox(height: 10),
                                    LinearProgressIndicator(
                                      value: (shown.inSeconds / 3600 - from) / (to - from),
                                      minHeight: 10,
                                      borderRadius: BorderRadius.circular(5),
                                      color: tint,
                                      backgroundColor: Colors.white12,
                                    ),
                                    const SizedBox(height: 6),
                                    Text('in total · next: ${to}h', style: const TextStyle(color: Colors.white54)),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 28),
                            if (text != null) _Line(Icons.auto_awesome_rounded, text),
                            if (result.goalReached) const _Line(Icons.flag_rounded, 'Weekly goal reached'),
                            if (result.streak >= 2)
                              _Line(Icons.local_fire_department_rounded, '${result.streak} days in a row'),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (milestone != null) IgnorePointer(child: CustomPaint(painter: _Confetti(_confetti, tint))),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 20, color: Colors.white70),
        const SizedBox(width: 8),
        Flexible(child: Text(text, style: const TextStyle(fontSize: 16))),
      ],
    ),
  );
}

/// Pieces shoot up from the bottom corners, then fall and fade.
class _Confetti extends CustomPainter {
  _Confetti(this.time, Color tint)
    : _colors = [tint, Colors.white, const Color(0xFFFFC247), const Color(0xFF36D6E7)],
      super(repaint: time);
  final Animation<double> time;
  final List<Color> _colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (time.value == 0 || time.value == 1) return;
    final t = time.value * 3.5;
    final random = Random(7);
    for (var i = 0; i < 140; i++) {
      final left = i.isEven;
      final speedX = (0.1 + random.nextDouble() * 0.6) * size.width * (left ? 1 : -1);
      final speedY = (0.7 + random.nextDouble() * 0.75) * size.height;
      final spin = random.nextDouble() * 10 - 5;
      final long = 6 + random.nextDouble() * 8;
      // Air slows the sideways flight; gravity pulls it down.
      final x = (left ? 0 : size.width) + speedX * (1 - exp(-1.6 * t));
      final y = size.height - speedY * t + 0.38 * size.height * t * t;
      final fade = ((1 - time.value) * 3).clamp(0.0, 1.0);
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(spin * t)
        ..scale(1, cos(spin * t * 1.7).abs().clamp(0.2, 1))
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: long, height: long * 0.6),
            const Radius.circular(1.5),
          ),
          Paint()..color = _colors[i % 4].withValues(alpha: fade),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti old) => false;
}
