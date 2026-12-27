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
