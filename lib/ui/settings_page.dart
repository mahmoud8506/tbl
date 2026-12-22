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
      if (!mounted) return;
      setState(() {
        _where = where;
        _counts = counts;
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
