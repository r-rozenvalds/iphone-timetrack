import 'dart:io';

import 'package:flutter/services.dart';

import 'store.dart';
import 'time_text.dart';

/// The Swift side is ios/Runner/LiveActivityPlugin.swift. On other platforms every call does nothing.
class LiveActivity {
  LiveActivity({bool? supported}) : supported = supported ?? Platform.isIOS;

  static const _channel = MethodChannel('timetrack/activity');
  final bool supported;

  /// Called after a button on the lock screen or in the Dynamic Island was used while the app is alive.
  void onChanged(Future<void> Function() callback) {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') await callback();
    });
  }

  /// Returns what happened, for the status line.
  Future<String> show(Hobby hobby, Session session, Duration previous) async {
    if (!supported) return 'only on iPhone';
    final (from, to) = milestonesAround(previous);
    try {
      return await _channel.invokeMethod<String>('show', {
            'sessionId': session.id,
            'name': hobby.name,
            'emoji': hobby.emoji,
            'color': hobby.color,
            'startMs': session.start.millisecondsSinceEpoch,
            'pausedAtMs': session.pausedAt?.millisecondsSinceEpoch,
            'pausedMs': session.paused.inMilliseconds,
            'previousSeconds': previous.inSeconds,
            'milestoneFrom': from * 3600,
            'milestoneTo': to * 3600,
          }) ??
          'no answer';
    } on PlatformException catch (e) {
      return 'failed (${e.code}): ${e.message}';
    }
  }

  Future<void> hide() async {
    if (supported) await _channel.invokeMethod<void>('hide');
  }

  /// Taps made outside the app that are not in the database yet, oldest first, with the ids to clear them by.
  Future<(List<TimerAction>, List<String>)> pendingActions() async {
    if (!supported) return (const <TimerAction>[], const <String>[]);
    final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('pendingActions') ?? const [];
    return (
      [
        for (final a in raw)
          TimerAction(
            ActionKind.values.byName(a['kind']! as String),
            a['sessionId']! as int,
            DateTime.fromMillisecondsSinceEpoch(a['atMs']! as int),
          ),
      ],
      [for (final a in raw) a['id']! as String],
    );
  }

  Future<void> clearActions(List<String> ids) async {
    if (supported) await _channel.invokeMethod<void>('clearActions', ids);
  }

  static Future<String> dataDirectory() async {
    if (Platform.isIOS) return (await _channel.invokeMethod<String>('dataDirectory'))!;
    final dir = Directory('${Platform.environment['APPDATA'] ?? Directory.systemTemp.path}/Timetrack');
    await dir.create(recursive: true);
    return dir.path;
  }
}
