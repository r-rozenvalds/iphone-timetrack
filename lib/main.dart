import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'live_activity.dart';
import 'store.dart';
import 'time_text.dart';
import 'tracker.dart';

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
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: widget.tracker.sync);
    // Only redraws the clock; the time itself comes from the stored start.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final session = widget.tracker.running;
      if (session != null && session.pausedAt == null) setState(() {});
    });
    unawaited(widget.tracker.sync());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.tracker,
    builder: (context, _) {
      final tracker = widget.tracker;
      final session = tracker.running;
      final hobbies = tracker.store.hobbies();
      return Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (session != null)
                _RunningCard(tracker, hobbies.firstWhere((h) => h.id == session.hobbyId), session)
              else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('What are you\npractising?', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
                ),
              const SizedBox(height: 12),
              for (final hobby in hobbies)
                if (hobby.id != session?.hobbyId) _HobbyCard(tracker, hobby),
              const SizedBox(height: 12),
              Text(tracker.status, style: const TextStyle(fontSize: 12, color: Colors.white38)),
            ],
          ),
        ),
      );
    },
  );
}

Color _tint(Hobby hobby) => Color(0xFF000000 | hobby.color);

class _RunningCard extends StatelessWidget {
  const _RunningCard(this.tracker, this.hobby, this.session);
  final Tracker tracker;
  final Hobby hobby;
  final Session session;

  @override
  Widget build(BuildContext context) {
    final tint = _tint(hobby);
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
          _Lifetime(tracker.total(hobby), tint),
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
  const _HobbyCard(this.tracker, this.hobby);
  final Tracker tracker;
  final Hobby hobby;

  @override
  Widget build(BuildContext context) {
    final tint = _tint(hobby);
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), color: tint.withValues(alpha: 0.14)),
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
                _Lifetime(tracker.total(hobby), tint),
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
    );
  }
}

/// The lifetime total and the bar towards the next milestone.
class _Lifetime extends StatelessWidget {
  const _Lifetime(this.total, this.tint);
  final Duration total;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final (from, to) = milestonesAround(total);
    final progress = (total.inSeconds / 3600 - from) / (to - from);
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
        LinearProgressIndicator(
          value: progress,
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
          color: tint,
          backgroundColor: Colors.white12,
        ),
      ],
    );
  }
}
