import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'scan_page.dart';
import 'widgets.dart';

class StudentsPage extends StatefulWidget {
  final Course? course;
  const StudentsPage({super.key, this.course});

  @override
  State<StudentsPage> createState() => _StudentsPageState();
}

class _StudentsPageState extends State<StudentsPage> {
  List<Student> _students = const [];
  List<TblSession> _sessions = const [];
  TblSession? _session;
  Set<int> _attended = {};
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final c = widget.course;
      if (c == null) {
        setState(() => _loading = false);
        return;
      }
      final students = await Db.courseStudents(c.id);
      final sessions = await Db.sessions(courseId: c.id);
      final session = _session ?? (sessions.isEmpty ? null : sessions.first);
      final attended = session == null ? <int>{} : await Db.attendees(session.id);
      if (!mounted) return;
      setState(() {
        _students = students;
        _sessions = sessions;
        _session = session;
        _attended = attended;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  /// Reads a student's QR and checks them in. The code carries the attendance
  /// code and the student number, so a stale code from another session is
  /// refused rather than checking in the wrong person.
  Future<void> _scanStudent() async {
    final session = _session;
    if (session == null) return;
    final raw = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanCheckInPage()));
    if (raw == null || !mounted) return;
    final parts = raw.split(':');
    if (parts.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That code is not a TBL student code.')));
      return;
    }
    final code = parts[1].trim().toUpperCase();
    final number = parts.sublist(2).join(':').trim();
    if (code != session.code.toUpperCase()) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('That code belongs to session $code, not ${session.code}.')));
      return;
    }
    final student = await Db.studentByNumber(number);
    if (student == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No student with the number $number.')));
      return;
    }
    await Db.checkIn(session.id, student.id, method: 'qr');
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${student.name} checked in')));
  }

  /// Delete a student, saying first what goes with them. Answers, check-ins,
  /// team membership and peer ratings are deleted with the student; the course
  /// and the teams stay.
  Future<void> _deleteStudent(Student s) async {
    final rows = await Db.q(
      'SELECT (SELECT COUNT(*) FROM enrollments WHERE student_id = ?) AS courses, '
      '(SELECT COUNT(*) FROM team_members WHERE student_id = ?) AS teams, '
      '(SELECT COUNT(*) FROM responses WHERE student_id = ?) AS answers, '
      '(SELECT COUNT(*) FROM attendance WHERE student_id = ?) AS checkins, '
      '(SELECT COUNT(*) FROM peer_ratings WHERE rater_id = ? OR ratee_id = ?) AS peers',
      [s.id, s.id, s.id, s.id, s.id, s.id],
    );
    final r = rows.isEmpty ? const <String, Object?>{} : rows.first;
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Delete ${s.name}?'),
        content: DialogBody(
          maxWidth: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('This deletes the student and their record, and it cannot be undone:', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
              const SizedBox(height: 8),
              _countRow('Courses they are on', '${n('courses')}'),
              _countRow('Teams they are in', '${n('teams')}'),
              _countRow('Answers given', '${n('answers')}'),
              _countRow('Check-ins', '${n('checkins')}'),
              _countRow('Peer ratings given or received', '${n('peers')}'),
              const SizedBox(height: 8),
              const Text('The course, the teams and the session stay; the teams just lose this member.', style: TextStyle(fontSize: 11.5, color: T.muted)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4232B)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete student'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await Db.delete('students', where: 'id = ?', whereArgs: [s.id]);
    await _load();
  }

  Widget _countRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: T.muted))),
            Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T.ink)),
          ],
        ),
      );

  Future<void> _editStudent([Student? s]) async {
    final name = TextEditingController(text: s?.name ?? '');
    final number = TextEditingController(text: s?.number ?? '');
    final email = TextEditingController(text: s?.email ?? '');
    var gender = s?.gender ?? 'M';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(s == null ? 'Add student' : 'Edit student'),
          content: DialogBody(
            maxWidth: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: field('Full name')),
                const SizedBox(height: 12),
                TextField(controller: number, decoration: field('Student number')),
                const SizedBox(height: 12),
                TextField(controller: email, decoration: field('Email (optional)')),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Text('Gender', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
                    const SizedBox(width: 14),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'M', label: Text('Male')),
                        ButtonSegment(value: 'F', label: Text('Female')),
                      ],
                      selected: {gender},
                      onSelectionChanged: (v) => setLocal(() => gender = v.first),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    if (s == null) {
      final id = await Db.insert('students', {
        'name': name.text.trim(),
        'student_no': number.text.trim(),
        'gender': gender,
        'email': email.text.trim(),
        'active': 1,
        'created_at': DateTime.now().toIso8601String(),
      });
      if (widget.course != null) {
        await Db.insert('enrollments', {'course_id': widget.course!.id, 'student_id': id});
      }
    } else {
      await Db.update('students', {
        'name': name.text.trim(),
        'student_no': number.text.trim(),
        'gender': gender,
        'email': email.text.trim(),
      }, where: 'id = ?', whereArgs: [s.id]);
    }
    await _load();
  }

  Future<void> _importList() async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste the class list'),
        content: DialogBody(
          maxWidth: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('One student per line: Name, number, M or F', style: TextStyle(fontSize: 12, color: T.muted)),
              const SizedBox(height: 10),
              TextField(controller: text, maxLines: 10, decoration: field('Name, CMS241-01, M')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
        ],
      ),
    );
    if (ok != true || widget.course == null) return;
    for (final line in text.text.split('\n')) {
      final parts = line.split(',').map((e) => e.trim()).toList();
      if (parts.isEmpty || parts.first.isEmpty) continue;
      final id = await Db.insert('students', {
        'name': parts[0],
        'student_no': parts.length > 1 ? parts[1] : '',
        'gender': parts.length > 2 && parts[2].toUpperCase().startsWith('F') ? 'F' : 'M',
        'email': '',
        'active': 1,
        'created_at': DateTime.now().toIso8601String(),
      });
      await Db.insert('enrollments', {'course_id': widget.course!.id, 'student_id': id});
    }
    await _load();
  }

  Future<void> _toggle(int studentId, bool present) async {
    final s = _session;
    if (s == null) return;
    if (present) {
      await Db.checkOut(s.id, studentId);
    } else {
      await Db.checkIn(s.id, studentId);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    final c = widget.course;
    if (c == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PageHeader(title: 'Students & attendance'),
        AppCard(child: EmptyState(icon: Icons.groups_2_outlined, title: 'No course selected', text: 'Create a course first.')),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Students & attendance',
          subtitle: '${_students.length} students · ${_attended.length} checked in',
          actions: [
            OutlinedButton.icon(onPressed: _importList, icon: const Icon(Icons.upload_file_outlined, size: 17), label: const Text('Import list')),
            const SizedBox(width: 10),
            FilledButton.icon(onPressed: () => _editStudent(), icon: const Icon(Icons.person_add_alt_1_outlined, size: 17), label: const Text('Add student')),
          ],
        ),
        LayoutBuilder(builder: (context, cons) {
          final wide = cons.maxWidth > 900;
          final list = AppCard(
            title: 'Class list',
            subtitle: 'Tick a student to check them in',
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
            child: Column(
              children: [
                if (_students.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE9EAF1)))),
                    child: Row(
                      children: const [
                        SizedBox(width: 44),
                        Expanded(flex: 4, child: Text('STUDENT', style: TextStyle(fontSize: 10.5, letterSpacing: .6, fontWeight: FontWeight.w700, color: T.faint))),
                        Expanded(flex: 2, child: Text('NUMBER', style: TextStyle(fontSize: 10.5, letterSpacing: .6, fontWeight: FontWeight.w700, color: T.faint))),
                        SizedBox(width: 64, child: Text('SEX', style: TextStyle(fontSize: 10.5, letterSpacing: .6, fontWeight: FontWeight.w700, color: T.faint))),
                        SizedBox(width: 40),
                      ],
                    ),
                  ),
                for (var i = 0; i < _students.length; i++)
                  Builder(builder: (context) {
                    final s = _students[i];
                    final inTeam = _attended.contains(s.id);
                    return Container(
                      decoration: BoxDecoration(
                        color: i.isOdd ? const Color(0xFFFAFBFD) : Colors.white,
                        border: const Border(bottom: BorderSide(color: Color(0xFFF1F2F7))),
                      ),
                      padding: const EdgeInsets.fromLTRB(6, 7, 6, 7),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: Checkbox(
                              value: inTeam,
                              onChanged: _session == null ? null : (v) => _toggle(s.id, v ?? false),
                              activeColor: T.indigo,
                            ),
                          ),
                          Expanded(
                            flex: 4,
                            child: Row(
                              children: [
                                Avatar(s.initials, color: s.gender == 'F' ? const Color(0xFFDB2777) : T.indigo, size: 28),
                                const SizedBox(width: 10),
                                Expanded(child: Text(s.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.ink), overflow: TextOverflow.ellipsis)),
                              ],
                            ),
                          ),
                          Expanded(flex: 2, child: Text(s.number, style: const TextStyle(fontSize: 12, color: T.muted))),
                          SizedBox(width: 64, child: Text(s.gender == 'F' ? 'Female' : 'Male', style: const TextStyle(fontSize: 12, color: T.muted))),
                          SizedBox(
                            width: 40,
                            child: IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(), tooltip: 'Edit student', onPressed: () => _editStudent(s), icon: const Icon(Icons.edit_outlined, size: 16, color: T.faint)),
                          ),
                          SizedBox(
                            width: 40,
                            child: IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(), tooltip: 'Delete student', onPressed: () => _deleteStudent(s), icon: const Icon(Icons.delete_outline, size: 16, color: T.faint)),
                          ),
                        ],
                      ),
                    );
                  }),
                if (_students.isEmpty) const EmptyState(icon: Icons.groups_2_outlined, title: 'No students', text: 'Add them one by one or paste the class list.'),
              ],
            ),
          );
          final attendance = AppCard(
            title: 'Check-in',
            subtitle: _session == null ? 'No session yet' : _session!.title,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_sessions.isNotEmpty)
                  DropdownButtonFormField<int>(
                    initialValue: _session?.id,
                    decoration: field('Session'),
                    items: [for (final s in _sessions) DropdownMenuItem(value: s.id, child: Text(s.title, overflow: TextOverflow.ellipsis))],
                    onChanged: (v) async {
                      final s = _sessions.firstWhere((e) => e.id == v);
                      final attended = await Db.attendees(s.id);
                      if (!mounted) return;
                      setState(() {
                        _session = s;
                        _attended = attended;
                      });
                    },
                  ),
                if (_session != null) ...[
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: T.border)),
                        child: QrView(data: 'TBL:${_session!.code}:${_session!.id}', size: 118),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('SESSION CODE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: T.faint, letterSpacing: 0.6)),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(_session!.code, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: T.ink, letterSpacing: 2)),
                                IconButton(
                                  tooltip: 'Copy',
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: _session!.code));
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Code copied')));
                                  },
                                  icon: const Icon(Icons.copy_outlined, size: 16, color: T.faint),
                                ),
                              ],
                            ),
                            const Text('Students type this code on the join screen, or you scan their own code.', style: TextStyle(fontSize: 11.5, color: T.muted)),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _scanStudent,
                              icon: const Icon(Icons.qr_code_scanner, size: 17),
                              label: const Text('Scan a student code'),
                            ),
                            const SizedBox(height: 10),
                            Pill('${_attended.length} of ${_students.length} checked in', color: T.green, bg: T.greenSoft, icon: Icons.how_to_reg_outlined),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
          return wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 3, child: list),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: attendance),
                ])
              : Column(children: [attendance, const SizedBox(height: 16), list]);
        }),
      ],
    );
  }
}

class QrView extends StatelessWidget {
  final String data;
  final double size;
  const QrView({super.key, required this.data, this.size = 120});

  @override
  Widget build(BuildContext context) {
    final qr = QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M);
    final image = QrImage(qr);
    return SizedBox(width: size, height: size, child: CustomPaint(painter: _QrPainter(image)));
  }
}

class _QrPainter extends CustomPainter {
  final QrImage image;
  _QrPainter(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    final n = image.moduleCount;
    final cell = size.width / (n + 8);
    final paint = Paint()..color = const Color(0xFF111827);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), Paint()..color = Colors.white);
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (image.isDark(r, c)) {
          canvas.drawRect(Rect.fromLTWH((c + 4) * cell, (r + 4) * cell, cell + 0.2, cell + 0.2), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter old) => old.image != image;
}
