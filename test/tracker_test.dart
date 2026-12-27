import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timetrack/live_activity.dart';
import 'package:timetrack/main.dart';
import 'package:timetrack/store.dart';
import 'package:timetrack/time_text.dart';
import 'package:timetrack/tracker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('timetrack/activity');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final t0 = DateTime(2026, 12, 27, 23, 30);

  late Store store;
  late DateTime now;
  late List<String> calls;
  late Map<String, Object?>? pending;

  setUp(() {
    store = Store.inMemory();
    now = t0;
    calls = [];
    pending = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'pendingStop') return pending;
      if (call.method == 'clearStop') pending = null;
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
    pending = {'sessionId': t.running!.id, 'endMs': tapped.millisecondsSinceEpoch, 'source': 'app'};
    now = t0.add(const Duration(hours: 9));
    await t.sync();
    expect(t.running, isNull);
    expect(store.finished(japanese.id), const Duration(minutes: 45));
    expect(pending, isNull);
  });

  test('a late lock-screen stop does not touch a newer session or an ended one', () async {
    final japanese = store.hobbies().first;
    final t = tracker();
    await t.start(japanese);
    final first = t.running!.id;
    now = t0.add(const Duration(minutes: 10));
    await t.stop();
    await t.start(japanese);
    pending = {'sessionId': first, 'endMs': now.millisecondsSinceEpoch + 60000, 'source': 'activity'};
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
    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Stop'), findsNothing);
    expect(store.finished(store.hobbies().last.id), const Duration(minutes: 1, seconds: 5));
  });
}
