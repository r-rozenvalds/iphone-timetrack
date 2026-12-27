import 'package:material_ui/material_ui.dart';

import '../stats.dart';
import '../store.dart';
import '../time_text.dart';
import '../tracker.dart';
import 'charts.dart';
import 'common.dart';
import 'history_screen.dart';

/// "▲ 1h 20m more than by this point last week"
class ChangeText extends StatelessWidget {
  const ChangeText(this.change, this.period, {this.current = true, super.key});
  final Duration? change;
  final Period period;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final d = change;
    if (d == null) return const SizedBox.shrink();
    final than = current ? 'by this point last ${period.name}' : 'the ${period.name} before';
    final (icon, text) = switch (d.inMinutes) {
      0 => (Icons.drag_handle_rounded, 'Same as $than'),
      > 0 => (Icons.arrow_upward_rounded, '${short(d)} more than $than'),
      _ => (Icons.arrow_downward_rounded, '${short(-d)} less than $than'),
    };
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.white70),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text, style: const TextStyle(color: Colors.white70)),
        ),
      ],
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({this.title, required this.child, super.key});
  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(24)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Text(title!, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
        ],
        child,
      ],
    ),
  );
}

class OverviewScreen extends StatefulWidget {
  const OverviewScreen(this.tracker, {super.key});
  final Tracker tracker;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  Period _period = Period.week;
  int _offset = 0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.tracker,
    builder: (context, _) {
      final store = widget.tracker.store;
      final now = widget.tracker.now();
      final work = store.work(now);
      final span = Span.of(_period, now, offset: _offset, first: work.firstOrNull?.start);
      final buckets = span.buckets();
      fill(buckets, work);

      // Fixed order by id, so a hobby keeps its place in every stack.
      final hobbies = [...store.hobbies(), ...store.archivedHobbies()]..sort((a, b) => a.id.compareTo(b.id));
      final totals = <int, Duration>{};
      for (final bucket in buckets) {
        bucket.byHobby.forEach((id, d) => totals.update(id, (x) => x + d, ifAbsent: () => d));
      }
      final shown = hobbies.where((h) => totals.containsKey(h.id)).toList();
      final total = totals.values.fold(Duration.zero, (a, b) => a + b);
      final hasEarlier = work.isNotEmpty && work.first.start.isBefore(span.start);

      return Scaffold(
        appBar: AppBar(title: const Text('Overview')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
            children: [
              SegmentedButton<Period>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: Period.week, label: Text('Week')),
                  ButtonSegment(value: Period.month, label: Text('Month')),
                  ButtonSegment(value: Period.year, label: Text('Year')),
                  ButtonSegment(value: Period.all, label: Text('All')),
                ],
                selected: {_period},
                onSelectionChanged: (value) => setState(() {
                  _period = value.single;
                  _offset = 0;
                }),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(span.title, style: const TextStyle(fontSize: 18, color: Colors.white70)),
                  ),
                  if (_period != Period.all) ...[
                    IconButton(
                      tooltip: 'Earlier',
                      onPressed: hasEarlier ? () => setState(() => _offset--) : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    IconButton(
                      tooltip: 'Later',
                      onPressed: _offset < 0 ? () => setState(() => _offset++) : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ],
              ),
              Text(short(total), style: const TextStyle(fontSize: 60, height: 1.1, fontWeight: FontWeight.w800)),
              if (_period == Period.all && total.inHours >= 24)
                Text(
                  'That is ${(total.inMinutes / 1440).toStringAsFixed(1)} full days, day and night',
                  style: const TextStyle(color: Colors.white70),
                ),
              ChangeText(change(work, _period, now, _offset), _period, current: _offset == 0),
              if (total > Duration.zero) ...[
                Panel(child: BarChart(buckets, [for (final h in shown) (h.id, h.name, tintOf(h))])),
                Panel(
                  title: 'By hobby',
                  child: _Split(
                    shown..sort((a, b) => totals[b.id]!.compareTo(totals[a.id]!)),
                    totals,
                    total,
                    onTap: (hobby) => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => HistoryScreen(widget.tracker, hobbyId: hobby.id)),
                    ),
                  ),
                ),
              ] else
                const Panel(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text('Nothing tracked here', style: TextStyle(color: Colors.white54)),
                    ),
                  ),
                ),
              Panel(
                title: 'Last 12 months, all hobbies',
                child: YearHeatmap(byDay(work), now, const Color(0xFF36D6E7)),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The share of each hobby: the legend, the ranking and the exact values in one.
class _Split extends StatelessWidget {
  const _Split(this.hobbies, this.totals, this.total, {required this.onTap});
  final List<Hobby> hobbies;
  final Map<int, Duration> totals;
  final Duration total;
  final void Function(Hobby) onTap;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final hobby in hobbies)
        InkWell(
          onTap: () => onTap(hobby),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Dot(tintOf(hobby)),
                    const SizedBox(width: 8),
                    Expanded(child: Text('${hobby.emoji} ${hobby.name}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Text(short(totals[hobby.id]!), style: const TextStyle(fontWeight: FontWeight.w700)),
                    SizedBox(
                      width: 48,
                      child: Text(
                        '${(totals[hobby.id]!.inSeconds * 100 / total.inSeconds.clamp(1, 1 << 53)).round()}%',
                        textAlign: TextAlign.end,
                        style: const TextStyle(color: Colors.white54),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: totals[hobby.id]!.inSeconds / total.inSeconds.clamp(1, 1 << 53),
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                  color: tintOf(hobby),
                  backgroundColor: tintOf(hobby).withValues(alpha: 0.15),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

/// The way into the overview from the home screen: this week at a glance.
class WeekCard extends StatelessWidget {
  const WeekCard(this.tracker, {required this.onOpen, super.key});
  final Tracker tracker;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final now = tracker.now();
    final span = Span.of(Period.week, now);
    final work = tracker.store.work(now, from: addDays(span.start, -7));
    final buckets = span.buckets();
    fill(buckets, work);
    final longest = buckets.map((b) => b.total.inSeconds).reduce((a, b) => a > b ? a : b);
    return Card(
      margin: const EdgeInsets.only(top: 14),
      elevation: 0,
      color: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('This week', style: TextStyle(color: Colors.white70)),
                        Text(
                          short(totalBetween(work, span.start, span.end)),
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  for (final bucket in buckets)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Column(
                        children: [
                          Container(
                            width: 10,
                            height: longest == 0 ? 3 : 3 + 37 * bucket.total.inSeconds / longest,
                            decoration: BoxDecoration(
                              color: bucket.total > Duration.zero ? Colors.white : Colors.white24,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            bucket.label[0],
                            style: TextStyle(
                              fontSize: 10,
                              color: bucket.start == dayOf(now) ? Colors.white : Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                ],
              ),
              ChangeText(change(work, Period.week, now, 0), Period.week),
            ],
          ),
        ),
      ),
    );
  }
}

/// The top of a hobby's page.
class HobbyStats extends StatelessWidget {
  const HobbyStats(this.tracker, this.hobby, {super.key});
  final Tracker tracker;
  final Hobby hobby;

  @override
  Widget build(BuildContext context) {
    final now = tracker.now();
    final work = tracker.store.work(now, hobbyId: hobby.id);
    final days = byDay(work);
    final streak = streaks(days, now);
    final sessions = tracker.store.sessions(hobbyId: hobby.id);
    final longest = sessions.fold(Duration.zero, (d, s) => s.worked(now) > d ? s.worked(now) : d);
    final average = weeklyAverage(work, now);
    String dayCount(int n) => n == 1 ? '1 day' : '$n days';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Lifetime(tracker.total(hobby), tintOf(hobby)),
        if (comparison(tracker.total(hobby), hobby.name) case final text?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(text, style: const TextStyle(color: Colors.white70)),
          ),
        GoalLine(hobby, tracker.weekTotals()[hobby.id] ?? Duration.zero),
        const SizedBox(height: 14),
        for (final pair in [
          [('Current streak', dayCount(streak.current)), ('Best streak', dayCount(streak.best))],
          [('Longest session', short(longest)), ('Average week', average == null ? '–' : short(average))],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                for (final (i, (label, value)) in pair.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(20)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: const TextStyle(color: Colors.white70)),
                          const SizedBox(height: 2),
                          Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        Panel(
          title: 'Last 12 weeks',
          child: BarChart(weeks(work, now, 12), [(hobby.id, hobby.name, tintOf(hobby))], height: 140),
        ),
        Panel(title: 'Last 12 months', child: YearHeatmap(days, now, tintOf(hobby))),
      ],
    );
  }
}
