import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../time_text.dart';

Color tintOf(Hobby hobby) => Color(0xFF000000 | hobby.color);

const cardColor = Color(0xFF17171F);

void showMessage(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

Future<bool> confirm(BuildContext context, String title, String text, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Today, Yesterday, or the date.
String dayText(BuildContext context, DateTime day, DateTime now) {
  final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  final text = MaterialLocalizations.of(context);
  return day.year == now.year ? text.formatMediumDate(day) : text.formatShortDate(day);
}

String timeText(BuildContext context, DateTime time) => MaterialLocalizations.of(context)
    .formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));

/// The lifetime total and the bar towards the next milestone.
class Lifetime extends StatelessWidget {
  const Lifetime(this.total, this.tint, {super.key});
  final Duration total;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final (from, to) = milestonesAround(total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${total.inHours}h ${total.inMinutes % 60}m',
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: tint),
              ),
              TextSpan(
                text: '  next: ${to}h',
                style: const TextStyle(color: Colors.white54),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SmoothBar((total.inSeconds / 3600 - from) / (to - from), tint),
      ],
    );
  }
}

/// How long an animation takes; nothing when the phone is set to reduce motion.
Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: milliseconds);

/// A progress bar that fills up, and glides when its value changes.
class SmoothBar extends StatelessWidget {
  const SmoothBar(this.value, this.color, {super.key});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
    duration: motion(context, 700),
    curve: Curves.easeOutCubic,
    builder: (context, value, _) => LinearProgressIndicator(
      value: value,
      minHeight: 8,
      borderRadius: BorderRadius.circular(4),
      color: color,
      backgroundColor: Colors.white12,
    ),
  );
}

/// This week against the weekly goal; nothing without a goal.
class GoalLine extends StatelessWidget {
  const GoalLine(this.hobby, this.week, {super.key});
  final Hobby hobby;
  final Duration week;

  @override
  Widget build(BuildContext context) {
    final goal = hobby.weeklyGoal;
    if (goal == null) return const SizedBox.shrink();
    final done = week >= goal;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: done
                ? Icon(Icons.check_circle_rounded, size: 20, color: tintOf(hobby))
                : Padding(
                    padding: const EdgeInsets.all(2),
                    child: CircularProgressIndicator(
                      value: week.inSeconds / goal.inSeconds,
                      strokeWidth: 4,
                      color: tintOf(hobby),
                      backgroundColor: Colors.white12,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              done ? 'Weekly goal reached: ${short(week)}' : '${short(week)} of ${short(goal)} this week',
              style: const TextStyle(color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}
