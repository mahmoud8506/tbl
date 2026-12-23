import 'package:flutter/material.dart';

import '../db.dart';
import '../save_file.dart';
import '../theme.dart';
import '../xlsx.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _where = '';
  Map<String, int> _counts = {};
  List<Map<String, Object?>> _log = const [];
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      String where;
      try {
        where = await Db.describe();
      } catch (e) {
        where = 'unknown';
      }
      final counts = <String, int>{
        'Courses': await Db.count('SELECT COUNT(*) FROM courses'),
        'Modules': await Db.count('SELECT COUNT(*) FROM modules'),
        'Materials': await Db.count('SELECT COUNT(*) FROM materials'),
        'Students': await Db.count('SELECT COUNT(*) FROM students'),
        'Sessions': await Db.count('SELECT COUNT(*) FROM sessions'),
        'Questions': await Db.count('SELECT COUNT(*) FROM questions'),
        'Answers': await Db.count('SELECT COUNT(*) FROM responses'),
      };
      List<Map<String, Object?>> log;
      try {
        log = await Db.auditLog(limit: 60);
      } catch (_) {
        log = const [];
      }
      if (!mounted) return;
      setState(() {
        _where = where;
        _counts = counts;
        _log = log;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  Future<void> _exportEverything() async {
    final courses = await Db.courses();
    final students = await Db.students();
    final questions = await Db.questions();
    final sessions = await Db.sessions();
    final bytes = buildXlsx([
      XlsxSheet('Courses', [
        ['Code', 'Name', 'Term'],
        for (final c in courses) [c.code, c.name, c.term],
      ]),
      XlsxSheet('Students', [
        ['Name', 'Number', 'Gender'],
        for (final s in students) [s.name, s.number, s.gender],
      ]),
      XlsxSheet('Questions', [
        ['Type', 'Question', 'Answer'],
        for (final q in questions) [q.type, q.stem, q.answer],
      ]),
      XlsxSheet('Sessions', [
        ['Title', 'Date', 'Status', 'Code'],
        for (final s in sessions) [s.title, s.date, s.status, s.code],
      ]),
    ]);
    final where = await saveBytes('TBL-backup.xlsx', bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Backup saved to $where')));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(title: 'Settings', subtitle: 'Where your data lives and how to take a copy'),
        AppCard(
          title: 'Database',
          subtitle: 'One local SQLite file holds everything',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('LOCATION', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: T.faint, letterSpacing: 0.6)),
              const SizedBox(height: 4),
              SelectableText(_where, style: const TextStyle(fontSize: 12.5, color: T.inkSoft)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final e in _counts.entries) Pill('${e.value} ${e.key}', color: T.indigo, bg: T.indigoSoft)],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  FilledButton.icon(onPressed: _exportEverything, icon: const Icon(Icons.download_outlined, size: 17), label: const Text('Export a copy (Excel)')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          title: 'Activity log',
          subtitle: 'The last ${_log.length} changes, newest first',
          trailing: TextButton(
            onPressed: _log.isEmpty
                ? null
                : () async {
                    final sure = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Clear the activity log?'),
                        content: const Text('The log records who changed what and when. Clearing it removes the record only; no course, session or mark is touched.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear log')),
                        ],
                      ),
                    );
                    if (sure != true) return;
                    await Db.exec('DELETE FROM audit_log');
                    await _load();
                  },
            child: const Text('Clear'),
          ),
          child: _log.isEmpty
              ? const EmptyState(icon: Icons.history, title: 'Nothing logged yet', text: 'Every create, edit and delete from now on is written here.')
              : Column(
                  children: [
                    for (final row in _log)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 92,
                              child: Text(
                                '${row['at']}'.length >= 16 ? '${row['at']}'.substring(5, 16).replaceAll('T', ' ') : '${row['at']}',
                                style: const TextStyle(fontSize: 11, color: T.faint),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Pill('${row['action']}', color: T.indigo, bg: T.indigoSoft, small: true),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${row['entity']}${(row['entity_id'] ?? '') == '' ? '' : ' #${row['entity_id']}'}',
                                      style: const TextStyle(fontSize: 12.3, fontWeight: FontWeight.w600, color: T.inkSoft)),
                                  if (('${row['detail'] ?? ''}').isNotEmpty)
                                    Text('${row['detail']}', style: const TextStyle(fontSize: 11, color: T.muted), maxLines: 2, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        AppCard(
          title: 'About',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('TBL — team-based learning', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: T.ink)),
              const SizedBox(height: 4),
              const Text(
                'Run readiness tests (iRAT then tRAT), form teams, answer application questions and keep the marks. '
                'The same app runs as an APK on the phone and as a window on the computer, and the database never leaves your device.',
                style: TextStyle(fontSize: 12.5, color: T.muted, height: 1.5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
