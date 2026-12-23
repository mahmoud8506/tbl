import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../answer_sheet.dart';
import '../pptx.dart';
import '../db.dart';
import '../models.dart';
import '../save_file.dart';
import '../theme.dart';
import '../xlsx.dart';
import 'session_page.dart';
import 'widgets.dart';

/// The screen a session opens on: what the session is and the steps in order
/// with their times, before anything starts.
class SessionStartPage extends StatefulWidget {
  final int sessionId;
  const SessionStartPage({super.key, required this.sessionId});

  @override
  State<SessionStartPage> createState() => _SessionStartPageState();
}

class _SessionStartPageState extends State<SessionStartPage> {
  TblSession? _session;
  List<SessionStep> _steps = const [];
  int _students = 0;
  int _teams = 0;
  int _questions = 0;
  List<TblMaterial> _materials = const [];
  List<Question> _questionsForSheet = const [];
  Set<int> _prepared = {};
  List<Student> _attendees = const [];
  List<Student> _courseStudents = const [];
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final session = await Db.session(widget.sessionId);
      if (session == null) {
        if (mounted) setState(() { _err = 'Session ${widget.sessionId} is not in the database.'; _loading = false; });
        return;
      }
      final steps = await Db.steps(widget.sessionId);
      final students = await Db.count('SELECT COUNT(*) FROM attendance WHERE session_id = ?', [widget.sessionId]);
      final teams = await Db.count('SELECT COUNT(*) FROM teams WHERE session_id = ?', [widget.sessionId]);
      final questions = await Db.count('SELECT COUNT(*) FROM session_questions WHERE session_id = ?', [widget.sessionId]);
      final materials = await Db.sessionMaterials(widget.sessionId);
      final attendees = await Db.attendeeStudents(widget.sessionId);
      final prepared = await Db.prepared(widget.sessionId);
      final sheetQuestions = await Db.sessionQuestions(widget.sessionId);
      final roster = await Db.courseStudents(session.courseId);
      if (!mounted) return;
      setState(() {
        _session = session;
        _steps = steps;
        _students = students;
        _teams = teams;
        _questions = questions;
        _materials = materials;
        _attendees = attendees;
        _prepared = prepared;
        _questionsForSheet = sheetQuestions;
        _courseStudents = roster;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  Future<void> _addMaterial() => _materialForm();

  Future<void> _editMaterial(TblMaterial mat) => _materialForm(existing: mat);

  Future<void> _materialForm({TblMaterial? existing}) async {
    final title = TextEditingController(text: existing?.title ?? '');
    final body = TextEditingController(text: existing?.body ?? '');
    final link = TextEditingController(text: existing?.link ?? '');
    var kind = existing?.kind ?? 'note';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          scrollable: true,
          title: Text(existing == null ? 'Material for this session' : 'Edit material'),
          content: DialogBody(
            maxWidth: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: title, autofocus: true, decoration: field('Title')),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'note', label: Text('Note'), icon: Icon(Icons.notes, size: 16)),
                    ButtonSegment(value: 'link', label: Text('Link'), icon: Icon(Icons.link, size: 16)),
                  ],
                  selected: {kind},
                  onSelectionChanged: (v) => setLocal(() => kind = v.first),
                ),
                const SizedBox(height: 12),
                if (kind == 'note')
                  TextField(controller: body, maxLines: 6, decoration: field('Text the students read'))
                else
                  TextField(controller: link, decoration: field('Link', hint: 'https://…')),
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
    if (ok != true || title.text.trim().isEmpty) return;
    if (existing == null) {
      await Db.insert('session_materials', {
        'session_id': widget.sessionId,
        'title': title.text.trim(),
        'kind': kind,
        'body': body.text.trim(),
        'link': link.text.trim(),
        'created_at': DateTime.now().toIso8601String(),
      });
    } else {
      await Db.update('session_materials', {
        'title': title.text.trim(),
        'kind': kind,
        'body': body.text.trim(),
        'link': link.text.trim(),
      }, where: 'id = ?', whereArgs: [existing.id]);
    }
    await _load();
  }

  /// A bubble sheet for every student in this session: six to an A4 page, each
  /// with the student's name, number and team, their own answer row and the
  /// team's answer row.
  Future<void> _exportSheets() async {
    final s = _session;
    if (s == null) return;
    final people = _attendees.isNotEmpty ? _attendees : _courseStudents;
    if (people.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No students in this session yet.')));
      return;
    }
    final course = await Db.course(s.courseId);
    final teams = await Db.teams(s.id);
    final teamOf = await Db.teamOfStudent(s.id);
    final teamName = {for (final t in teams) t.id: t.name};
    final teamMembers = await Db.teamMembersFor(teams.map((t) => t.id));
    final questions = <SheetQuestion>[];
    for (final q in _questionsForSheet) {
      if (q.type == 'tf') {
        questions.add(const SheetQuestion(options: 2, label: 'TF'));
      } else if (q.type == 'mcq' || q.type == 'multi') {
        var options = (await Db.options(q.id)).length;
        if (options == 0) options = 4;
        questions.add(SheetQuestion(options: options));
      } else {
        // Essay, short answer, ordering, matching, fill in: a line to write on.
        questions.add(const SheetQuestion(options: 0));
      }
    }
    final bytes = buildAnswerSheets(
      courseCode: (course?.code?.isNotEmpty ?? false) ? course!.code! : (course?.name ?? 'TBL'),
      sessionTitle: s.title,
      date: s.date,
      students: [
        for (final st in people)
          SheetStudent(
            name: st.name,
            number: st.number,
            team: teamName[teamOf[st.id]] ?? '',
            teammates: [
              for (final mate in (teamMembers[teamOf[st.id]] ?? const <Student>[]))
                if (mate.id != st.id) mate.name,
            ],
          ),
      ],
      questions: questions,
    );
    final where = await saveBytes('TBL-answer-sheets-${s.date}.pdf', bytes, mime: 'application/pdf');
    await Db.exec('INSERT INTO session_reports(session_id, kind, name, created_at) VALUES(?,?,?,?)',
        [s.id, 'sheets', 'TBL-answer-sheets-${s.date}.pdf', DateTime.now().toIso8601String()]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${people.length} answer sheets saved to $where')),
    );
  }

  /// The session's questions as a slide deck: one question per slide with the
  /// options as lettered rows, and the answer key on the last slide.
  Future<void> _exportDeck() async {
    final s = _session;
    if (s == null) return;
    if (_questionsForSheet.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This session has no questions yet.')));
      return;
    }
    final course = await Db.course(s.courseId);
    final modules = await Db.modules(s.courseId);
    final moduleTitle = modules.where((m) => m.id == s.moduleId).map((m) => m.title).firstOrNull ?? '';
    final header = [course?.code ?? '', moduleTitle, s.title].where((e) => e.trim().isNotEmpty).join(' · ');
    final deck = <DeckQuestion>[];
    for (final q in _questionsForSheet) {
      final options = await Db.options(q.id);
      if (q.type == 'tf') {
        deck.add(DeckQuestion(stem: q.stem, options: const ['True', 'False'], correct: q.answer, kind: 'tf'));
      } else if (q.type == 'mcq' || q.type == 'multi') {
        final labels = options.where((o) => o.correct).map((o) => o.label).join(', ');
        deck.add(DeckQuestion(
          stem: q.stem,
          options: [for (final o in options) o.text],
          correct: labels.isEmpty ? q.answer : labels,
          kind: 'mcq',
        ));
      } else {
        deck.add(DeckQuestion(stem: q.stem, correct: q.answer, kind: 'essay'));
      }
    }
    // Cover, then who is in which team, then the questions, then the key.
    final teams = await Db.teams(s.id);
    final members = await Db.teamMembersFor(teams.map((t) => t.id));
    final deckTeams = [
      for (final t in teams)
        (
          name: '${t.name} · ${(members[t.id] ?? const <Student>[]).length}',
          members: [
            for (final st in (members[t.id] ?? const <Student>[]))
              '${st.name}${st.number.isEmpty ? '' : ' (${st.number})'}',
          ],
        ),
    ];
    final courseLine = [course?.code ?? '', moduleTitle].where((e) => e.trim().isNotEmpty).join(' · ');
    final bytes = buildQuestionDeck(
      header: header.isEmpty ? 'TBL' : header,
      questions: deck,
      coverTitle: s.title,
      coverSubtitle: courseLine,
      coverDate: s.date,
      teams: deckTeams,
    );
    final where = await saveBytes('TBL-questions-${s.date}.pptx', bytes, mime: 'application/vnd.openxmlformats-officedocument.presentationml.presentation');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${deck.length} slides plus the answer key saved to $where')),
    );
  }

  /// Picks from the course roster and checks the chosen students in.
  Future<void> _addStudents() async {
    final s = _session;
    if (s == null) return;
    final present = _attendees.map((e) => e.id).toSet();
    final picked = <int>{...present};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          scrollable: true,
          title: const Text('Students in this session'),
          content: DialogBody(
            maxWidth: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${_courseStudents.length} students on the course', style: const TextStyle(fontSize: 12, color: T.muted)),
                const SizedBox(height: 8),
                if (_courseStudents.isEmpty)
                  const EmptyState(icon: Icons.groups_2_outlined, title: 'No students on the course', text: 'Add them on Students & attendance first.')
                else
                  for (final st in _courseStudents)
                    CheckboxListTile(
                      dense: true,
                      value: picked.contains(st.id),
                      title: Text(st.name, style: const TextStyle(fontSize: 13)),
                      subtitle: Text('${st.number} · ${st.gender == 'F' ? 'Female' : 'Male'}', style: const TextStyle(fontSize: 11.5)),
                      onChanged: (v) => setSt(() => v == true ? picked.add(st.id) : picked.remove(st.id)),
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
    if (ok != true) return;
    for (final id in picked) {
      await Db.checkIn(s.id, id);
    }
    for (final st in _courseStudents) {
      if (present.contains(st.id) && !picked.contains(st.id)) await Db.checkOut(s.id, st.id);
    }
    await _load();
  }

  /// Reads an .xlsx list of students (name, number, M or F), creates anyone new
  /// on the course and checks them into this session.
  Future<void> _importStudents() async {
    final s = _session;
    if (s == null) return;
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx']);
    final file = picked.firstOrNull;
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final rows = readXlsx(bytes);
    var added = 0;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty || row[0].trim().isEmpty) continue;
      final first = row[0].trim();
      if (i == 0 && first.toLowerCase() == 'name') continue;
      final number = row.length > 1 ? row[1].trim() : '';
      final gender = row.length > 2 && row[2].trim().toUpperCase().startsWith('F') ? 'F' : 'M';
      var student = await Db.studentByNumber(number);
      if (student == null) {
        final id = await Db.insert('students', {
          'name': first,
          'student_no': number,
          'gender': gender,
          'email': '',
          'active': 1,
          'created_at': DateTime.now().toIso8601String(),
        });
        await Db.exec('INSERT OR IGNORE INTO enrollments(course_id, student_id) VALUES(?, ?)', [s.courseId, id]);
        student = await Db.studentByNumber(number);
        added++;
      }
      if (student != null) await Db.checkIn(s.id, student.id);
    }
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Checked in ${rows.where((r) => r.isNotEmpty && r[0].trim().isNotEmpty).length} rows · $added new students')),
    );
  }

  int get _totalMinutes => _steps.fold(0, (sum, s) => sum + s.durationMin);

  String _hint(String kind) => switch (kind) {
        'irat' => 'Each student answers on their own',
        'trat' => 'The team answers together',
        'clarify' => 'Discuss the answers that were missed',
        'application' => 'Apply the material to a case',
        'peer' => 'Rate how each teammate contributed',
        'wrap' => 'Summary and report',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(backgroundColor: T.canvas, body: LoadingPane());
    if (_err != null) {
      return Scaffold(
        backgroundColor: T.canvas,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AppCard(child: ErrorPane(_err!, onRetry: _load)),
          ),
        ),
      );
    }
    final s = _session;
    return Scaffold(
      backgroundColor: T.canvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: T.ink), onPressed: () => Navigator.pop(context)),
        title: const Text('Session overview', style: TextStyle(color: T.ink, fontSize: 15.5, fontWeight: FontWeight.w600)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  title: s?.title ?? 'Session',
                  subtitle: '${s?.date ?? ''} · code ${s?.code ?? ''}',
                  trailing: s == null ? null : Pill.status(s.status),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Pill('$_students checked in', color: T.green, bg: T.greenSoft, icon: Icons.how_to_reg_outlined),
                          Pill('$_teams teams', color: T.indigo, bg: T.indigoSoft, icon: Icons.diversity_3_outlined),
                          Pill('$_questions questions', color: T.teal, bg: T.tealSoft, icon: Icons.quiz_outlined),
                          Pill('${_prepared.length} prepared', color: T.indigo, bg: T.indigoSoft, icon: Icons.menu_book_outlined),
                          Pill('$_totalMinutes minutes', color: T.amber, bg: T.amberSoft, icon: Icons.timer_outlined),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            onPressed: s == null
                                ? null
                                : () async {
                                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionRunPage(sessionId: s.id)));
                                    await _load();
                                  },
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('Start the session'),
                          ),
                          OutlinedButton.icon(
                            onPressed: s == null ? null : _exportSheets,
                            icon: const Icon(Icons.grid_on_outlined, size: 17),
                            label: const Text('Answer sheets (PDF)'),
                          ),
                          OutlinedButton.icon(
                            onPressed: s == null ? null : _exportDeck,
                            icon: const Icon(Icons.slideshow_outlined, size: 17),
                            label: const Text('Questions (PPTX)'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AppCard(
                  title: 'Steps',
                  subtitle: 'In order, with the time for each one',
                  child: Column(
                    children: [
                      for (var i = 0; i < _steps.length; i++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9FAFD),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: T.borderSoft),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: T.indigoSoft, borderRadius: BorderRadius.circular(8)),
                                child: Text('${i + 1}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T.indigo)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_steps[i].title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.ink)),
                                    Text(_hint(_steps[i].kind), style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text('${_steps[i].durationMin} min', style: const TextStyle(fontSize: 11.5, color: T.muted)),
                            ],
                          ),
                        ),
                      if (_steps.isEmpty) const Text('This session has no steps yet.', style: TextStyle(fontSize: 12.5, color: T.muted)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AppCard(
                  title: 'Pre-class preparation',
                  subtitle: 'Who came ready. Tick as they arrive, or leave it for the iRAT to show.',
                  child: _courseStudents.isEmpty
                      ? const EmptyState(icon: Icons.menu_book_outlined, title: 'No students yet', text: 'Add students to the course first.')
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final st in _courseStudents)
                              InkWell(
                                onTap: () async {
                                  final on = !_prepared.contains(st.id);
                                  await Db.setPrepared(widget.sessionId, st.id, on);
                                  await _load();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    children: [
                                      Icon(
                                        _prepared.contains(st.id) ? Icons.check_circle : Icons.radio_button_unchecked,
                                        size: 18,
                                        color: _prepared.contains(st.id) ? T.green : T.faint,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(st.name, style: const TextStyle(fontSize: 12.8, color: T.inkSoft))),
                                      Text(st.number, style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 16),
                AppCard(
                  title: 'Material for this session',
                  subtitle: 'Belongs to this session only; module material stays on the module',
                  trailing: FilledButton.icon(
                    onPressed: _addMaterial,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add material'),
                  ),
                  child: _materials.isEmpty
                      ? const EmptyState(
                          icon: Icons.description_outlined,
                          title: 'No material yet',
                          text: 'Add the reading, the case or the link the students work from in this session.',
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final mat in _materials)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF9FAFD),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: T.borderSoft),
                                ),
                                child: Row(
                                  children: [
                                    Icon(mat.kind == 'link' ? Icons.link : Icons.description_outlined, size: 16, color: T.muted),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(mat.title, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w600, color: T.inkSoft)),
                                          Text(mat.kind == 'link' ? mat.link : mat.body,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Edit material',
                                      onPressed: () => _editMaterial(mat),
                                      icon: const Icon(Icons.edit_outlined, size: 17, color: T.faint),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete',
                                      onPressed: () async {
                                        await Db.delete('session_materials', where: 'id = ?', whereArgs: [mat.id]);
                                        await _load();
                                      },
                                      icon: const Icon(Icons.delete_outline, size: 17, color: T.faint),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 16),
                AppCard(
                  title: 'Students in this session',
                  subtitle: 'They join with the session code, or you add them here or from Excel',
                  trailing: Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(onPressed: _addStudents, icon: const Icon(Icons.person_add_alt, size: 16), label: const Text('Add students')),
                      FilledButton.icon(onPressed: _importStudents, icon: const Icon(Icons.upload_file_outlined, size: 16), label: const Text('Import Excel')),
                    ],
                  ),
                  child: _attendees.isEmpty
                      ? const EmptyState(
                          icon: Icons.groups_2_outlined,
                          title: 'Nobody checked in yet',
                          text: 'Share the session code, or import the class list from an Excel file (name, number, M or F).',
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final st in _attendees)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Avatar(st.name.isEmpty ? '?' : st.name.trim().split(' ').map((e) => e[0]).take(2).join(),
                                        color: st.gender == 'F' ? T.teal : T.indigo, size: 28),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text(st.name, style: const TextStyle(fontSize: 12.8, color: T.inkSoft))),
                                    Text(st.number, style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
