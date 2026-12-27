import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'live_activity.dart';
import 'store.dart';
import 'time_text.dart';
import 'tracker.dart';
import 'ui/common.dart';
import 'ui/history_screen.dart';
import 'ui/hobby_editor.dart';
import 'ui/overview_screen.dart';
import 'ui/session_editor.dart';
import 'ui/settings_screen.dart';
import 'ui/summary_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Store('${await LiveActivity.dataDirectory()}/timetrack.db');
  runApp(TimetrackApp(Tracker(store, LiveActivity())));
}

class TimetrackApp extends StatelessWidget {
  const TimetrackApp(this.tracker, {super.key});
  final Tracker tracker;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Timetrack',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(brightness: Brightness.dark, scaffoldBackgroundColor: const Color(0xFF0B0B12)),
    home: HomeScreen(tracker),
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen(this.tracker, {super.key});
  final Tracker tracker;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final AppLifecycleListener _lifecycle;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: widget.tracker.sync);
    widget.tracker.addListener(_onChange);
    unawaited(widget.tracker.sync());
  }

  void _onChange() {
    _scheduleTick();
    final result = widget.tracker.takeResult();
    if (result == null) return;
    Navigator.push(context, MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => SummaryScreen(result)));
  }

  /// Redraws the clock exactly when its next second begins, so it matches the lock screen. The time itself comes
  /// from the stored start.
  void _scheduleTick() {
    _tick?.cancel();
    final session = widget.tracker.running;
    if (session == null || session.pausedAt != null) return;
    final intoSecond = widget.tracker.elapsed(session).inMilliseconds % 1000;
    _tick = Timer(Duration(milliseconds: 1000 - intoSecond), () {
      setState(() {});
      _scheduleTick();
    });
  }

  void _open(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

  bool get _backupDue {
    final store = widget.tracker.store;
    final last = store.lastBackup;
    final old = last == null || widget.tracker.now().difference(last) > const Duration(days: 30);
    return old && store.sessions().length >= 10;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _tick?.cancel();
    widget.tracker.removeListener(_onChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.tracker,
    builder: (context, _) {
      final tracker = widget.tracker;
      final session = tracker.running;
      final hobbies = tracker.store.hobbies();
      final week = tracker.weekTotals();
      return Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'History',
                    onPressed: () => _open(HistoryScreen(tracker)),
                    icon: const Icon(Icons.history_rounded),
                  ),
                  IconButton(
                    tooltip: 'Settings',
                    onPressed: () => _open(SettingsScreen(tracker)),
                    icon: const Icon(Icons.settings_rounded),
                  ),
                ],
              ),
              AnimatedSize(
                duration: motion(context, 350),
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topCenter,
                clipBehavior: Clip.none,
                child: AnimatedSwitcher(
                  duration: motion(context, 350),
                  // The old one is gone before the new one appears, once there is room for it.
                  switchInCurve: const Interval(0.5, 1),
                  switchOutCurve: const Interval(0.5, 1),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topLeft,
                    clipBehavior: Clip.none,
                    children: [
                      // The outgoing one fades without holding its old height.
                      for (final child in previous) Positioned(top: 0, left: 0, right: 0, child: child),
                      ?current,
                    ],
                  ),
                  child: session != null
                      ? _RunningCard(
                          tracker,
                          tracker.store.hobby(session.hobbyId),
                          session,
                          week[session.hobbyId] ?? Duration.zero,
                          key: ValueKey(session.id),
                          onForgotten: () => _open(SessionEditor(tracker, session: tracker.running)),
                        )
                      : const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'What are you\npractising?',
                            style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
                          ),
                        ),
                ),
              ),
              WeekCard(tracker, onOpen: () => _open(OverviewScreen(tracker))),
              for (final hobby in hobbies)
                if (hobby.id != session?.hobbyId)
                  _HobbyCard(
                    tracker,
                    hobby,
                    week[hobby.id] ?? Duration.zero,
                    onOpen: () => _open(HistoryScreen(tracker, hobbyId: hobby.id)),
                  ),
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: () => _open(HobbyEditor(tracker)),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add hobby'),
              ),
              if (_backupDue)
                ListTile(
                  leading: const Icon(Icons.save_alt_rounded),
                  title: const Text('Time for a backup'),
                  subtitle: const Text('Your history is only on this phone'),
                  onTap: () => _open(SettingsScreen(tracker)),
                ),
              if (tracker.status.isNotEmpty)
                Text(tracker.status, style: const TextStyle(fontSize: 12, color: Colors.orangeAccent)),
            ],
          ),
        ),
      );
    },
  );
}

class _RunningCard extends StatelessWidget {
  const _RunningCard(this.tracker, this.hobby, this.session, this.week, {required this.onForgotten, super.key});
  final Duration week;
  final VoidCallback onForgotten;
  final Tracker tracker;
  final Hobby hobby;
  final Session session;

  @override
  Widget build(BuildContext context) {
    final tint = tintOf(hobby);
    final paused = session.pausedAt != null;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint.withValues(alpha: 0.45), tint.withValues(alpha: 0.12)],
        ),
        boxShadow: [if (!paused) BoxShadow(color: tint.withValues(alpha: 0.35), blurRadius: 48, spreadRadius: -8)],
      ),
      child: Column(
        children: [
          Text(
            '${hobby.emoji}  ${hobby.name}${paused ? ' · Paused' : ''}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          FittedBox(
            child: Text(
              clock(tracker.elapsed(session)),
              style: TextStyle(
                fontSize: 76,
                fontWeight: FontWeight.w800,
                color: paused ? Colors.white54 : Colors.white,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Lifetime(tracker.total(hobby), tint),
          GoalLine(hobby, week),
          if (tracker.elapsed(session) >= const Duration(hours: 4)) ...[
            const SizedBox(height: 16),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.white, backgroundColor: Colors.black26),
              onPressed: onForgotten,
              icon: const Icon(Icons.help_outline_rounded),
              label: const Text('Over 4 hours. Forgot to stop?'),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _BigButton(
                  label: paused ? 'Continue' : 'Pause',
                  icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  background: tint,
                  foreground: Colors.black,
                  onPressed: paused ? tracker.resume : tracker.pause,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _BigButton(
                  label: 'Stop',
                  icon: Icons.stop_rounded,
                  background: Colors.white,
                  foreground: Colors.black,
                  onPressed: tracker.stop,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 60,
    child: FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      onPressed: onPressed,
      icon: Icon(icon),
      label: FittedBox(
        child: Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ),
    ),
  );
}

class _HobbyCard extends StatelessWidget {
  const _HobbyCard(this.tracker, this.hobby, this.week, {required this.onOpen});
  final Duration week;
  final VoidCallback onOpen;
  final Tracker tracker;
  final Hobby hobby;

  @override
  Widget build(BuildContext context) {
    final tint = tintOf(hobby);
    return Card(
      margin: const EdgeInsets.only(top: 14),
      elevation: 0,
      color: tint.withValues(alpha: 0.14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${hobby.emoji}  ${hobby.name}',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Lifetime(tracker.total(hobby), tint),
                    GoalLine(hobby, week),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              IconButton.filled(
                tooltip: 'Start ${hobby.name}',
                style: IconButton.styleFrom(backgroundColor: tint, foregroundColor: Colors.black),
                iconSize: 36,
                onPressed: () => tracker.start(hobby),
                icon: const Icon(Icons.play_arrow_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
