import 'dart:io';

import 'package:flutter/services.dart';

import 'store.dart';
import 'time_text.dart';

/// A stop made with the button on the lock screen or in the Dynamic Island.
class PendingStop {
  const PendingStop(this.sessionId, this.at, this.source);
  final int sessionId;
  final DateTime at;

  /// Where it was recorded: `app` (expected) or `activity` (fallback).
  final String source;
}

/// The Swift side is ios/Runner/LiveActivityPlugin.swift. On other platforms every call does nothing.
class LiveActivity {
  LiveActivity({bool? supported}) : supported = supported ?? Platform.isIOS;

  static const _channel = MethodChannel('timetrack/activity');
  final bool supported;

  void onStopped(Future<void> Function() callback) {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopped') await callback();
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

  Future<PendingStop?> pendingStop() async {
    if (!supported) return null;
    final stop = await _channel.invokeMapMethod<String, Object?>('pendingStop');
    if (stop == null) return null;
    return PendingStop(
      stop['sessionId']! as int,
      DateTime.fromMillisecondsSinceEpoch(stop['endMs']! as int),
      stop['source']! as String,
    );
  }

  Future<void> clearStop(int sessionId) async {
    if (supported) await _channel.invokeMethod<void>('clearStop', sessionId);
  }

  static Future<String> dataDirectory() async {
    if (Platform.isIOS) return (await _channel.invokeMethod<String>('dataDirectory'))!;
    final dir = Directory('${Platform.environment['APPDATA'] ?? Directory.systemTemp.path}/Timetrack');
    await dir.create(recursive: true);
    return dir.path;
  }
}
