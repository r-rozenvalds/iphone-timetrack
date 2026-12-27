import 'package:flutter_test/flutter_test.dart';
import 'package:timetrack/stats.dart';
import 'package:timetrack/store.dart';
import 'package:timetrack/ui/charts.dart';

void main() {
  // A Wednesday.
  final now = DateTime(2026, 12, 30, 12);
  Work work(int hobby, DateTime start, int minutes) => Work(hobby, start, start.add(Duration(minutes: minutes)));

  test('work leaves out pauses and includes the running session', () {
    final store = Store.inMemory();
    final start = DateTime(2026, 12, 30, 9);
    DateTime at(int m) => start.add(Duration(minutes: m));
    store.start(1, start);
    store.pause(at(10));
    store.resume(at(20));
    store.start(2, at(30));
    store.pause(at(45));
    expect(store.work(now).map((w) => (w.hobbyId, w.start, w.end)), [
      (1, start, at(10)),
      (1, at(20), at(30)),
      (2, at(30), at(45)),
    ]);
    store.resume(at(60));
    expect(store.work(at(70), hobbyId: 2).last.end, at(70));
    expect(store.work(now, from: DateTime(2026, 12, 31)).map((w) => w.hobbyId), [2, 2]);
    store.close();
  });

  test('a session across midnight counts for both days', () {
    final late = [work(1, DateTime(2026, 12, 28, 23, 30), 90)];
    expect(byDay(late), {
      DateTime(2026, 12, 28): const Duration(minutes: 30),
      DateTime(2026, 12, 29): const Duration(hours: 1),
    });
    final buckets = Span.of(Period.week, now).buckets();
    fill(buckets, late);
    expect(buckets.map((b) => b.total.inMinutes), [30, 60, 0, 0, 0, 0, 0]);
  });

  test('periods', () {
    final week = Span.of(Period.week, now);
    expect((week.start, week.end), (DateTime(2026, 12, 28), DateTime(2027, 1, 4)));
    expect(Span.of(Period.month, now, offset: -10).title, 'Feb 2026');
    expect(Span.of(Period.month, now, offset: -10).buckets(), hasLength(28));
    expect(Span.of(Period.year, now).buckets(), hasLength(12));
    expect(Span.of(Period.all, now, first: DateTime(2026, 11, 5)).buckets(), hasLength(2));
    expect(Span.of(Period.all, now, first: DateTime(2023, 11, 5)).buckets().map((b) => b.label), [
      '2023',
      '2024',
      '2025',
      '2026',
    ]);
  });

  test('the current week is compared with the same point of last week', () {
    final sessions = [
      work(1, DateTime(2026, 12, 22, 10), 60),
      work(1, DateTime(2026, 12, 23, 11, 30), 60), // half before noon on Wednesday
      work(1, DateTime(2026, 12, 26, 10), 300), // later in the week: not compared yet
      work(1, DateTime(2026, 12, 29, 10), 120),
    ];
    expect(change(sessions, Period.week, now, 0), const Duration(minutes: 30));
    expect(change(sessions, Period.week, now, -1), isNull);
    expect(change(sessions, Period.all, now, 0), isNull);
  });

  test('days stay whole when the clocks change', () {
    // Everything from one day in every month: no day is lost or doubled, whatever the time zone.
    for (var month = 1; month <= 12; month++) {
      final days = Span.of(Period.month, DateTime(2026, month, 15)).buckets();
      expect(days.map((b) => b.start.day), [for (var i = 1; i <= days.length; i++) i]);
      expect(days.every((b) => b.start.hour == 0), isTrue);
    }
  });

  test('streaks', () {
    Map<DateTime, Duration> days(List<int> december) => {
      for (final d in december) DateTime(2026, 12, d): const Duration(minutes: 20),
    };
    expect(streaks({}, now), (current: 0, best: 0));
    expect(streaks(days([10, 11, 12, 13, 28, 29]), now), (current: 2, best: 4));
    expect(streaks(days([28, 29, 30]), now), (current: 3, best: 3));
    expect(streaks(days([27, 28]), now), (current: 0, best: 2));
    expect(streaks({DateTime(2026, 12, 30): const Duration(seconds: 20)}, now), (current: 0, best: 0));
  });

  test('weekly average uses finished weeks only', () {
    expect(weeklyAverage([work(1, DateTime(2026, 12, 29), 60)], now), isNull);
    final sessions = [
      work(1, DateTime(2026, 12, 9), 60),
      work(1, DateTime(2026, 12, 22), 120),
      work(1, DateTime(2026, 12, 29), 600),
    ];
    expect(weeklyAverage(sessions, now), const Duration(hours: 1));
  });

  test('axis steps are round and give at most four lines', () {
    expect(axisStep(const Duration(minutes: 3)), 5);
    expect(axisStep(const Duration(minutes: 50)), 15);
    expect(axisStep(const Duration(hours: 4)), 60);
    expect(axisStep(const Duration(hours: 4, seconds: 30)), 120);
  });
}
