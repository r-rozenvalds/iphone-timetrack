/// The numbers behind the overview. Pure Dart: no database, no widgets.
library;

/// A stretch of real work: no pauses inside.
class Work {
  const Work(this.hobbyId, this.start, this.end);
  final int hobbyId;
  final DateTime start;
  final DateTime end;
}

const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// Calendar days, so it stays right when the clocks change.
DateTime addDays(DateTime day, int days) => DateTime(day.year, day.month, day.day + days);

/// The Monday of the week.
DateTime weekOf(DateTime t) => addDays(dayOf(t), 1 - t.weekday);

String dateText(DateTime d) => '${dayNames[d.weekday - 1]}, ${monthNames[d.month - 1]} ${d.day}';

enum Period { week, month, year, all }

/// One bar of the chart.
class Bucket {
  Bucket(this.start, this.end, this.label, this.title);
  final DateTime start;
  final DateTime end;

  /// Under the bar; empty where there is no room for one.
  final String label;

  /// In full, for the selected bar.
  final String title;
  final Map<int, Duration> byHobby = {};

  Duration get total => byHobby.values.fold(Duration.zero, (a, b) => a + b);
}

/// A calendar period, [offset] periods away from the current one (0 is now, -1 the one before).
class Span {
  const Span(this.period, this.start, this.end, this.title);

  factory Span.of(Period period, DateTime now, {int offset = 0, DateTime? first}) {
    switch (period) {
      case Period.week:
        final start = addDays(weekOf(now), 7 * offset);
        final last = addDays(start, 6);
        final title = switch (offset) {
          0 => 'This week',
          -1 => 'Last week',
          _ => '${monthNames[start.month - 1]} ${start.day} – ${monthNames[last.month - 1]} ${last.day}',
        };
        return Span(period, start, addDays(start, 7), title);
      case Period.month:
        final start = DateTime(now.year, now.month + offset);
        return Span(
          period,
          start,
          DateTime(start.year, start.month + 1),
          offset == 0 ? 'This month' : '${monthNames[start.month - 1]} ${start.year}',
        );
      case Period.year:
        final start = DateTime(now.year + offset);
        return Span(period, start, DateTime(start.year + 1), '${start.year}');
      case Period.all:
        final from = first ?? now;
        return Span(period, DateTime(from.year, from.month), DateTime(now.year, now.month + 1), 'All time');
    }
  }

  final Period period;
  final DateTime start;
  final DateTime end;
  final String title;

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  List<Bucket> buckets() {
    final result = <Bucket>[];
    if (period == Period.week || period == Period.month) {
      for (var day = start; day.isBefore(end); day = addDays(day, 1)) {
        final label = period == Period.week ? dayNames[day.weekday - 1] : (day.day % 7 == 1 ? '${day.day}' : '');
        result.add(Bucket(day, addDays(day, 1), label, dateText(day)));
      }
      return result;
    }
    final months = (end.year - start.year) * 12 + end.month - start.month;
    if (months > 24) {
      for (var year = start.year; DateTime(year).isBefore(end); year++) {
        result.add(Bucket(DateTime(year), DateTime(year + 1), '$year', '$year'));
      }
      return result;
    }
    for (var i = 0; i < months; i++) {
      final month = DateTime(start.year, start.month + i);
      final name = monthNames[month.month - 1];
      // One letter fits under every bar of a year; longer spans only name each third month.
      final label = months <= 6 ? name : (months <= 12 ? name[0] : (i % 3 == 0 ? name : ''));
      result.add(Bucket(month, DateTime(month.year, month.month + 1), label, '$name ${month.year}'));
    }
    return result;
  }
}

Duration _overlap(Work w, DateTime from, DateTime to) {
  final a = w.start.isAfter(from) ? w.start : from;
  final b = w.end.isBefore(to) ? w.end : to;
  return b.isAfter(a) ? b.difference(a) : Duration.zero;
}

Duration totalBetween(List<Work> work, DateTime from, DateTime to) =>
    work.fold(Duration.zero, (sum, w) => sum + _overlap(w, from, to));

/// Splits the work over [buckets], which must be in order. A session across midnight counts for both days.
void fill(List<Bucket> buckets, List<Work> work) {
  for (final w in work) {
    for (final bucket in buckets) {
      if (!bucket.start.isBefore(w.end)) break;
      final d = _overlap(w, bucket.start, bucket.end);
      if (d > Duration.zero) bucket.byHobby.update(w.hobbyId, (x) => x + d, ifAbsent: () => d);
    }
  }
}

Map<DateTime, Duration> byDay(List<Work> work) {
  final days = <DateTime, Duration>{};
  for (final w in work) {
    for (var day = dayOf(w.start); day.isBefore(w.end); day = addDays(day, 1)) {
      final d = _overlap(w, day, addDays(day, 1));
      if (d > Duration.zero) days.update(day, (x) => x + d, ifAbsent: () => d);
    }
  }
  return days;
}

/// The change from the period before. The current period is compared up to the same moment of the previous one,
/// so a week that has just begun does not look like a loss. Null when there is nothing to compare with.
Duration? change(List<Work> work, Period period, DateTime now, int offset) {
  if (period == Period.all) return null;
  final span = Span.of(period, now, offset: offset);
  final before = Span.of(period, now, offset: offset - 1);
  if (!work.any((w) => w.start.isBefore(span.start))) return null;
  var to = before.end;
  if (offset == 0) {
    // Rounded, because a day with a clock change is an hour shorter or longer.
    final days = (dayOf(now).difference(span.start).inHours / 24).round();
    final same = addDays(before.start, days);
    final moment = DateTime(same.year, same.month, same.day, now.hour, now.minute, now.second);
    if (moment.isBefore(to)) to = moment;
  }
  return totalBetween(work, span.start, span.end) - totalBetween(work, before.start, to);
}

const _countsAsDay = Duration(minutes: 1);

/// Days in a row, now and at best. Today only counts once something was done, but does not break the streak before.
({int current, int best}) streaks(Map<DateTime, Duration> days, DateTime now) {
  final active = [
    for (final e in days.entries)
      if (e.value >= _countsAsDay) e.key,
  ]..sort();
  var best = 0;
  var run = 0;
  DateTime? last;
  for (final day in active) {
    run = last != null && addDays(last, 1) == day ? run + 1 : 1;
    if (run > best) best = run;
    last = day;
  }
  final today = dayOf(now);
  final alive = last != null && !last.isBefore(addDays(today, -1));
  return (current: alive ? run : 0, best: best);
}

/// Totals of the last [count] weeks, oldest first; the last one is the current week.
List<Bucket> weeks(List<Work> work, DateTime now, int count) {
  final current = weekOf(now);
  final result = [
    for (var i = count - 1; i >= 0; i--)
      () {
        final start = addDays(current, -7 * i);
        final label = i % 4 == 3 || i == 0 ? (i == 0 ? 'Now' : '${monthNames[start.month - 1]} ${start.day}') : '';
        return Bucket(
          start,
          addDays(start, 7),
          label,
          i == 0 ? 'This week' : 'Week of ${monthNames[start.month - 1]} ${start.day}',
        );
      }(),
  ];
  fill(result, work);
  return result;
}

/// Average of the finished weeks since the first session, at most the last 8. Null before one week is over.
Duration? weeklyAverage(List<Work> work, DateTime now) {
  if (work.isEmpty) return null;
  final first = work.map((w) => w.start).reduce((a, b) => a.isBefore(b) ? a : b);
  final finished = weeks(work, now, 9)..removeLast();
  finished.removeWhere((b) => b.start.isBefore(weekOf(first)));
  if (finished.isEmpty) return null;
  return finished.fold(Duration.zero, (sum, b) => sum + b.total) ~/ finished.length;
}
