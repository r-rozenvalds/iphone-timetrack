import 'package:flutter/services.dart';

/// The Swift side is ios/Runner/BackupPlugin.swift.
class BackupFiles {
  static const _channel = MethodChannel('timetrack/backup');

  /// Opens the share sheet. True once the file was saved or sent.
  static Future<bool> share(String name, String text) async =>
      await _channel.invokeMethod<bool>('share', {'name': name, 'text': text}) ?? false;

  /// The text of the file the user picked, or null.
  static Future<String?> pick() => _channel.invokeMethod<String>('pick');
}
