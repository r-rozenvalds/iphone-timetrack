import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backup.dart';
import '../store.dart';
import '../tracker.dart';
import 'common.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen(this.tracker, {super.key});
  final Tracker tracker;

  Store get _store => tracker.store;

  Future<void> _export(BuildContext context) async {
    if (!Platform.isIOS) return showMessage(context, 'Only on iPhone');
    final now = tracker.now();
    final day = now.toIso8601String().substring(0, 10);
    try {
      if (!await BackupFiles.share('timetrack-$day.json', _store.exportJson(now))) return;
      await tracker.edit((store) => store.lastBackup = now);
      if (context.mounted) showMessage(context, 'Backup saved');
    } on PlatformException catch (e) {
      if (context.mounted) showMessage(context, 'Backup failed: ${e.message}');
    }
  }

  Future<void> _import(BuildContext context) async {
    if (!Platform.isIOS) return showMessage(context, 'Only on iPhone');
    if (tracker.running != null) return showMessage(context, 'Stop the timer first');
    try {
      final text = await BackupFiles.pick();
      if (text == null) return;
      final count = Store.sessionsInBackup(text);
      if (!context.mounted) return;
      final sure = await confirm(
        context,
        'Restore this backup?',
        'It has $count sessions and replaces the ${_store.sessions().length} sessions on this phone.',
        'Replace',
      );
      if (!sure) return;
      await tracker.edit((store) => store.importJson(text));
      if (context.mounted) showMessage(context, 'Restored $count sessions');
    } on FormatException catch (e) {
      if (context.mounted) showMessage(context, e.message);
    } on Object catch (e) {
      // The import is all or nothing, so the old data is still there.
      if (context.mounted) showMessage(context, 'Nothing was changed: $e');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tracker,
    builder: (context, _) {
      final archived = _store.archivedHobbies();
      final last = _store.lastBackup;
      return Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('Save a backup'),
              subtitle: Text('Last backup: ${last == null ? 'never' : dayText(context, last, tracker.now())}'),
              onTap: () => _export(context),
            ),
            ListTile(
              leading: const Icon(Icons.settings_backup_restore_rounded),
              title: const Text('Restore a backup'),
              subtitle: const Text('Replaces everything in the app'),
              onTap: () => _import(context),
            ),
            if (archived.isNotEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 24, 16, 8),
                child: Text('Archived hobbies', style: TextStyle(color: Colors.white54)),
              ),
            for (final hobby in archived)
              ListTile(
                leading: Text(hobby.emoji, style: const TextStyle(fontSize: 26)),
                title: Text(hobby.name),
                trailing: TextButton(
                  onPressed: () => tracker.edit((store) => store.setArchived(hobby.id, false)),
                  child: const Text('Bring back'),
                ),
              ),
          ],
        ),
      );
    },
  );
}
