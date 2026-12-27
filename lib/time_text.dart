const milestoneHours = [10, 25, 50, 100, 250, 500, 1000];

/// The milestones below and above [total], in hours. After the last one they continue every 1000 h.
(int, int) milestonesAround(Duration total) {
  var from = 0;
  for (final hours in milestoneHours) {
    if (total < Duration(hours: hours)) return (from, hours);
    from = hours;
  }
  from = total.inHours ~/ 1000 * 1000;
  return (from, from + 1000);
}

/// 0:07:32
String clock(Duration d) {
  if (d.isNegative) d = Duration.zero;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

/// 1h 5m, or 2h, or 45m, or 20s
String short(Duration d) {
  if (d.inMinutes == 0) return '${d.inSeconds}s';
  final minutes = d.inMinutes % 60;
  if (d.inHours == 0) return '${minutes}m';
  return minutes == 0 ? '${d.inHours}h' : '${d.inHours}h ${minutes}m';
}

/// Time between [start] and [end] without the parts covered by [pauses].
Duration workedBetween(DateTime start, DateTime end, List<(DateTime, DateTime)> pauses) {
  var worked = end.difference(start);
  for (final (from, to) in pauses) {
    final a = from.isBefore(start) ? start : from;
    final b = to.isAfter(end) ? end : to;
    if (b.isAfter(a)) worked -= b.difference(a);
  }
  return worked;
}

/// When a session has to end to hold [worked] time, given its [pauses] in order.
DateTime endAfter(DateTime start, Duration worked, List<(DateTime, DateTime)> pauses) {
  var end = start.add(worked);
  for (final (from, to) in pauses) {
    final a = from.isBefore(start) ? start : from;
    if (a.isBefore(end) && to.isAfter(a)) end = end.add(to.difference(a));
  }
  return end;
}

/// The highest milestone passed on the way from [before] to [after], in hours; null if none was.
int? milestonePassed(Duration before, Duration after) {
  final reached = milestonesAround(after).$1;
  return reached > milestonesAround(before).$1 ? reached : null;
}

/// Puts a lifetime total into perspective. Null while it is still short.
String? comparison(Duration total, String hobby) {
  if (total.inHours >= 24) {
    final days = total.inHours ~/ 24;
    final exact = total == Duration(days: days);
    return "That's ${exact ? '' : 'over '}$days full ${days == 1 ? 'day' : 'days'} of $hobby";
  }
  // A film is about two hours.
  final films = total.inHours ~/ 2;
  return films == 0 ? null : "That's as long as ${films == 1 ? 'a film' : '$films films'}";
}
