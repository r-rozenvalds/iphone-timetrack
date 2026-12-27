import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timetrack/live_activity.dart';
import 'package:timetrack/main.dart';
import 'package:timetrack/store.dart';
import 'package:timetrack/time_text.dart';
import 'package:timetrack/tracker.dart';
import 'package:timetrack/ui/charts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('timetrack/activity');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final t0 = DateTime(2026, 12, 27, 23, 30);

  late Store store;
  late DateTime now;
  late List<String> calls;
  late List<Map<String, Object?>> pending;
  late Map<Object?, Object?> shown;

  void tap(String kind, int sessionId, DateTime at) => pending.add({
    'id': '${pending.length}-$kind',
    'kind': kind,
    'sessionId': sessionId,
    'atMs': at.millisecondsSinceEpoch,
    'source': 'app',
  });

  setUp(() {
    store = Store.inMemory();
    now = t0;
    calls = [];
    pending = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'pendingActions') return pending.toList();
      if (call.method == 'clearActions') {
        final ids = call.arguments as List;
        pending.removeWhere((a) => ids.contains(a['id']));
      }
      if (call.method == 'show') shown = call.arguments as Map;
      return call.method == 'show' ? 'showing' : null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    store.close();
  });

  Tracker tracker() => Tracker(store, LiveActivity(supported: true), now: () => now);

  test('a session keeps counting while the app is closed, across midnight', () async {
    final japanese = store.hobbies().first;
    await tracker().start(japanese);
    now = t0.add(const Duration(hours: 2));
    final reopened = tracker();
    await reopened.sync();
    expect(reopened.elapsed(reopened.running!), const Duration(hours: 2));
    expect(calls.last, 'show');
    await reopened.stop();
    expect(reopened.running, isNull);
    expect(calls.last, 'hide');
    expect(store.finished(japanese.id), const Duration(hours: 2));
  });

  test('starting another hobby stops the first', () async {
    final [japanese, bass] = store.hobbies();
    final t = tracker();
    await t.start(japanese);
    now = t0.add(const Duration(minutes: 20));
    await t.start(bass);
    expect(t.running!.hobbyId, bass.id);
    expect(store.finished(japanese.id), const Duration(minutes: 20));
  });

  test('a lock-screen stop uses the time of the tap, not of opening the app', () async {
    final japanese = store.hobbies().first;
    final t = tracker();
    await t.start(japanese);
    final tapped = t0.add(const Duration(minutes: 45));
    tap('stop', t.running!.id, tapped);
    now = t0.add(const Duration(hours: 9));
    await t.sync();
    expect(t.running, isNull);
    expect(store.finished(japanese.id), const Duration(minutes: 45));
    expect(pending, isEmpty);
  });

  test('a late lock-screen stop does not touch a newer session or an ended one', () async {
    final japanese = store.hobbies().first;
    final t = tracker();
    await t.start(japanese);
    final first = t.running!.id;
    now = t0.add(const Duration(minutes: 10));
    await t.stop();
    await t.start(japanese);
    tap('stop', first, now.add(const Duration(minutes: 1)));
    await t.sync();
    expect(t.running, isNotNull);
    expect(store.finished(japanese.id), const Duration(minutes: 10));
  });

  test('a clock set back never gives a negative session', () async {
    final japanese = store.hobbies().first;
    final t = tracker();
    await t.start(japanese);
    now = t0.subtract(const Duration(hours: 1));
    expect(t.elapsed(t.running!), Duration.zero);
    await t.stop();
    expect(store.finished(japanese.id), Duration.zero);
  });

  test('paused time does not count, in the app or in the total', () async {
    final japanese = store.hobbies().first;
    final t = tracker();
    await t.start(japanese);
    now = t0.add(const Duration(minutes: 10));
    await t.pause();
    now = t0.add(const Duration(minutes: 40));
    expect(t.elapsed(t.running!), const Duration(minutes: 10));
    expect(shown['pausedAtMs'], t0.add(const Duration(minutes: 10)).millisecondsSinceEpoch);
    await t.resume();
    expect(shown['pausedAtMs'], isNull);
    expect(shown['pausedMs'], const Duration(minutes: 30).inMilliseconds);
    now = t0.add(const Duration(minutes: 45));
    expect(t.total(japanese), const Duration(minutes: 15));
    await t.stop();
    expect(store.finished(japanese.id), const Duration(minutes: 15));
  });

  test('stopping or switching while paused ends the session at the pause', () async {
    final [japanese, bass] = store.hobbies();
    final t = tracker();
    await t.start(japanese);
    now = t0.add(const Duration(minutes: 10));
    await t.pause();
    now = t0.add(const Duration(hours: 5));
    await t.start(bass);
    expect(store.finished(japanese.id), const Duration(minutes: 10));
    expect(t.running!.pausedAt, isNull);
  });

  test('lock-screen pause, continue and stop are replayed in order, and only once', () async {
    final japanese = store.hobbies().first;
    final t = tracker();
    await t.start(japanese);
    final id = t.running!.id;
    DateTime at(int minutes) => t0.add(Duration(minutes: minutes));
    final actions = [
      TimerAction(ActionKind.pause, id, at(10)),
      TimerAction(ActionKind.resume, id, at(30)),
      TimerAction(ActionKind.pause, id, at(35)),
    ];
    expect(store.apply(actions.take(2).toList()), isTrue);
    expect(store.apply(actions.take(2).toList()), isFalse);
    store.apply(actions.sublist(2));
    now = at(50);
    expect(t.elapsed(t.running!), const Duration(minutes: 15));
    tap('resume', id, at(60));
    tap('stop', id, at(65));
    now = at(300);
    await t.sync();
    expect(t.running, isNull);
    expect(store.finished(japanese.id), const Duration(minutes: 20));
    expect(pending, isEmpty);
  });

  test('a database from build 1 keeps its sessions and gains pauses', () {
    final db = sqlite3.openInMemory();
    Store.on(db);
    db.execute('DROP TABLE pauses; DROP TABLE settings;');
    db.userVersion = 1;
    db.execute('INSERT INTO sessions (hobby_id, start_ms, end_ms) VALUES (1, 0, 60000), (1, 100000, NULL)');
    final upgraded = Store.on(db);
    expect(upgraded.finished(1), const Duration(minutes: 1));
    upgraded.pause(DateTime.fromMillisecondsSinceEpoch(160000));
    expect(upgraded.running()!.worked(DateTime.now()), const Duration(minutes: 1));
    upgraded.close();
  });

  test('correcting a session cuts its pauses to fit', () {
    DateTime at(int minutes) => t0.add(Duration(minutes: minutes));
    store.start(1, t0);
    store.pause(at(10));
    store.resume(at(20));
    store.pause(at(50));
    final id = store.running()!.id;
    final pauses = store.pauses(id, at(600));
    expect(endAfter(t0, const Duration(minutes: 30), pauses), at(40));
    expect(workedBetween(t0, at(40), pauses), const Duration(minutes: 30));
    // A forgotten timer: the open pause after the real end goes away.
    store.updateSession(id, 1, t0, at(40));
    expect(store.running(), isNull);
    expect(store.finished(1), const Duration(minutes: 30));
    store.updateSession(id, 2, at(15), at(40));
    expect(store.finished(1), Duration.zero);
    expect(store.finished(2), const Duration(minutes: 20));
    expect(store.sessions().single.paused, const Duration(minutes: 5));
    store.deleteSession(id);
    expect(store.sessions(), isEmpty);
    expect(store.pauses(id, at(600)), isEmpty);
  });

  test('a backup restores everything, and a broken one changes nothing', () {
    store.addHobby('Drawing', '🎨', 0x36D6E7);
    store.setArchived(2, true);
    store.start(3, t0);
    store.pause(t0.add(const Duration(minutes: 10)));
    store.resume(t0.add(const Duration(minutes: 15)));
    store.stop(t0.add(const Duration(minutes: 30)));
    final backup = store.exportJson(t0);
    expect(Store.sessionsInBackup(backup), 1);

    final other = Store.inMemory()..addSession(1, t0, t0.add(const Duration(hours: 1)));
    expect(() => other.importJson('{"hello": 1}'), throwsFormatException);
    expect(() => other.importJson(backup.replaceFirst('"hobbyId": 3', '"hobbyId": 99')), throwsA(anything));
    expect(
      () => other.importJson(backup.replaceFirst(RegExp('"endMs": [0-9]+'), '"endMs": null')),
      throwsFormatException,
    );
    expect(other.finished(1), const Duration(hours: 1));

    other.importJson(backup);
    expect(other.exportJson(t0), backup);
    expect(other.finished(3), const Duration(minutes: 25));
    expect(other.archivedHobbies().single.name, 'Bass');
    other.start(1, t0);
    expect(() => other.importJson(backup), throwsStateError);
    other.close();
  });

  test('the result of a session: milestone, goal and streak', () async {
    store.updateHobby(1, 'Japanese', '🇯🇵', 0, goal: const Duration(hours: 2));
    // t0 is a Sunday; 9 h 30 m before this week, 1 h 30 m yesterday.
    store.addSession(1, DateTime(2026, 12, 10, 8), DateTime(2026, 12, 10, 16));
    store.addSession(1, DateTime(2026, 12, 26, 10), DateTime(2026, 12, 26, 11, 30));
    final t = tracker();
    await t.start(store.hobby(1));
    now = t0.add(const Duration(minutes: 20));
    await t.stop();
    final first = t.takeResult()!;
    expect((first.worked.inMinutes, first.total.inMinutes), (20, 590));
    expect((first.milestone, first.goalReached, first.streak), (null, false, 2));
    expect(t.takeResult(), isNull);

    await t.start(store.hobby(1));
    // Stopped on the lock screen, seen when the app opens the next day.
    tap('stop', t.running!.id, now.add(const Duration(minutes: 9)));
    now = now.add(const Duration(minutes: 9));
    await t.sync();
    final second = t.takeResult()!;
    expect((second.milestone, second.goalReached), (null, false));
    await t.start(store.hobby(1));
    now = now.add(const Duration(seconds: 65));
    await t.stop();
    final third = t.takeResult()!;
    expect((third.milestone, third.goalReached), (10, true));
  });

  test('switching hobbies or a few seconds do not interrupt, a milestone does', () async {
    final [japanese, bass] = store.hobbies();
    final t = tracker();
    await t.start(japanese);
    now = t0.add(const Duration(seconds: 30));
    await t.stop();
    expect(t.takeResult(), isNull);
    await t.start(japanese);
    now = t0.add(const Duration(hours: 1));
    await t.start(bass);
    expect(t.takeResult(), isNull);
    now = t0.add(const Duration(hours: 12));
    await t.start(japanese);
    expect(t.takeResult()!.milestone, 10);
  });

  test('goals survive a backup', () {
    store.updateHobby(2, 'Bass', '🎸', 1, goal: const Duration(hours: 5));
    store.importJson(store.exportJson(t0));
    expect(store.hobby(2).weeklyGoal, const Duration(hours: 5));
    expect(store.hobby(1).weeklyGoal, isNull);
  });

  test('comparisons', () {
    expect(comparison(const Duration(minutes: 90), 'Bass'), isNull);
    expect(comparison(const Duration(hours: 5), 'Bass'), "That's as long as 2 films");
    expect(comparison(const Duration(hours: 24), 'Bass'), "That's 1 full day of Bass");
    expect(comparison(const Duration(hours: 127), 'Bass'), "That's over 5 full days of Bass");
    expect(milestonePassed(const Duration(hours: 999), const Duration(hours: 1001)), 1000);
    expect(milestonePassed(const Duration(hours: 1999), const Duration(hours: 2001)), 2000);
  });

  test('milestones and clock', () {
    expect(milestonesAround(Duration.zero), (0, 10));
    expect(milestonesAround(const Duration(hours: 10)), (10, 25));
    expect(milestonesAround(const Duration(hours: 1000)), (1000, 2000));
    expect(milestonesAround(const Duration(hours: 2500)), (2000, 3000));
    expect(clock(const Duration(hours: 12, minutes: 3, seconds: 9)), '12:03:09');
  });

  testWidgets('start and stop from the home screen on a phone-sized display', (tester) async {
    tester.view.physicalSize = const Size(402 * 3, 874 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TimetrackApp(tracker()));
    await tester.pump();
    await tester.tap(find.byTooltip('Start Bass'));
    await tester.pump();
    await tester.pump();
    now = t0.add(const Duration(minutes: 1, seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:01:05'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    await tester.pump();
    now = t0.add(const Duration(minutes: 9));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:01:05'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Pause'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('+1m'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Stop'), findsNothing);
    expect(find.byTooltip('Start Bass'), findsOneWidget);
    expect(store.finished(store.hobbies().last.id), const Duration(minutes: 1, seconds: 5));
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(WidgetTester tester, Tracker t) async {
    tester.view.physicalSize = const Size(402 * 3, 874 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TimetrackApp(t));
    await settle(tester);
  }

  testWidgets('the clock turns over at the session\'s own second', (tester) async {
    store.start(1, t0);
    now = t0.add(const Duration(milliseconds: 10700));
    await open(tester, tracker());
    expect(find.text('0:00:10'), findsOneWidget);
    // Re-align: the next tick is due 300 ms after this rebuild.
    now = t0.add(const Duration(milliseconds: 10700));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(TimetrackApp(tracker()));
    await tester.pump();
    now = t0.add(const Duration(seconds: 11));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('0:00:11'), findsOneWidget);
  });

  testWidgets('add a hobby, then a session for it, then archive it', (tester) async {
    await open(tester, tracker());
    await tester.tap(find.text('Add hobby'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Drawing');
    await settle(tester);
    await tester.tap(find.text('🎨'));
    await tester.tap(find.byTooltip('Raise goal'));
    await tester.tap(find.byTooltip('Raise goal'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    await tester.tap(find.textContaining('Drawing'));
    await settle(tester);
    await tester.tap(find.text('Add session'));
    await settle(tester);
    await tester.tap(find.text('45m'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(store.finished(3), const Duration(minutes: 45));
    expect(store.hobby(3).weeklyGoal, const Duration(hours: 1));
    expect(find.text('45m of 1h this week'), findsOneWidget);
    expect(find.text('Current streak'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Today'), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byTooltip('Edit hobby'));
    await settle(tester);
    await tester.tap(find.text('Archive'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Archive'));
    await settle(tester);
    expect(find.textContaining('Drawing'), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    await tester.tap(find.text('Bring back'));
    await settle(tester);
    expect(store.hobbies().last.name, 'Drawing');
  });

  testWidgets('a forgotten timer gets its real end', (tester) async {
    store.start(1, t0);
    now = t0.add(const Duration(hours: 11));
    await open(tester, tracker());
    await tester.tap(find.textContaining('Forgot to stop?'));
    await settle(tester);
    expect(find.text('When did you stop?'), findsOneWidget);
    await tester.tap(find.text('1h 30m'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(store.running(), isNull);
    expect(store.finished(1), const Duration(minutes: 90));
    expect(calls.last, 'hide');
  });

  testWidgets('the overview shows the week, and a tapped bar its hobbies', (tester) async {
    // t0 is a Sunday evening.
    store.addSession(1, t0.subtract(const Duration(hours: 3)), t0.subtract(const Duration(hours: 2)));
    store.addSession(2, t0.subtract(const Duration(hours: 2)), t0.subtract(const Duration(minutes: 90)));
    store.addSession(1, t0.subtract(const Duration(days: 7, hours: 5)), t0.subtract(const Duration(days: 7, hours: 4)));
    await open(tester, tracker());
    await tester.tap(find.text('This week'));
    await settle(tester);
    expect(find.text('1h 30m'), findsOneWidget);
    expect(find.text('30m more than by this point last week'), findsOneWidget);
    final chart = tester.getRect(find.byType(BarChart));
    await tester.tapAt(Offset(chart.right - 60, chart.bottom - 60));
    await settle(tester);
    expect(find.text('Sun, Dec 27 · 1h 30m'), findsOneWidget);
    expect(find.text('Bass 30m'), findsOneWidget);
    await tester.tap(find.byTooltip('Earlier'));
    await settle(tester);
    expect(find.text('Last week'), findsOneWidget);
    expect(find.text('Tap a bar for details'), findsOneWidget);
    await tester.tap(find.text('All'));
    await settle(tester);
    expect(find.text('2h 30m'), findsOneWidget);
  });
}
