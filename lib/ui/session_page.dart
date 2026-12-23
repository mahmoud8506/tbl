import 'dart:async';

import 'package:flutter/material.dart';

import '../db.dart';
import '../save_file.dart';
import '../pdf.dart';
import '../models.dart';
import '../theme.dart';
import 'session_start.dart';
import 'student_portal.dart';
import 'monitor_page.dart';
import 'widgets.dart';

class SessionsPage extends StatefulWidget {
  final Course? course;
  const SessionsPage({super.key, this.course});

  @override
  State<SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends State<SessionsPage> {
  List<TblSession> _sessions = const [];
  List<Module> _modules = const [];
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
      final list = c == null ? <TblSession>[] : await Db.sessions(courseId: c.id);
      final modules = c == null ? <Module>[] : await Db.modules(c.id);
      if (!mounted) return;
      setState(() {
        _sessions = list;
        _modules = modules;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  Widget _summaryRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 130, child: Text(label, style: const TextStyle(fontSize: 12, color: T.muted))),
            Expanded(child: Text(value, style: const TextStyle(fontSize: 12.5, color: T.ink, fontWeight: FontWeight.w600))),
          ],
        ),
      );

  Future<void> _newSession([Module? preset]) async {
    final title = TextEditingController();
    final code = TextEditingController(text: (widget.course?.code ?? 'TBL').replaceAll(' ', '').toUpperCase());
    int? moduleId = preset?.id ?? (_modules.isEmpty ? null : _modules.first.id);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('New session'),
          content: DialogBody(
            maxWidth: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InputDecorator(
                  decoration: field('Module'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int?>(
                      value: moduleId,
                      isDense: true,
                      isExpanded: true,
                      items: [
                        for (final m in _modules)
                          DropdownMenuItem<int?>(value: m.id, child: Text(m.title, overflow: TextOverflow.ellipsis)),
                        const DropdownMenuItem<int?>(value: null, child: Text('No module')),
                      ],
                      onChanged: (v) => setSt(() => moduleId = v),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(controller: title, decoration: field('Session title', hint: 'Session 1 — readiness and application')),
                const SizedBox(height: 12),
                TextField(controller: code, decoration: field('Attendance code')),
                const SizedBox(height: 12),
                const Text('Steps: iRAT 10 min · tRAT 20 min · clarification 10 min · application 25 min · peer evaluation 5 min · wrap-up 5 min',
                    style: TextStyle(fontSize: 11.5, color: T.muted)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true || widget.course == null) return;
    final module = _modules.where((m) => m.id == moduleId).firstOrNull;
    final finalTitle = title.text.trim().isEmpty ? 'TBL session${module == null ? '' : ' — ${module.title}'}' : title.text.trim();
    final finalCode = code.text.trim().isEmpty ? 'TBL' : code.text.trim().toUpperCase();
    // A last look before anything is written, so a wrong module or code is
    // caught here rather than after the session exists.
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create this session?'),
        content: DialogBody(
          maxWidth: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _summaryRow('Course', widget.course!.code),
              _summaryRow('Module', module?.title ?? 'No module'),
              _summaryRow('Session', finalTitle),
              _summaryRow('Attendance code', finalCode),
              _summaryRow('Steps', '6 steps · 75 minutes'),
              const SizedBox(height: 10),
              const Text(
                'The session starts as planned. Teams, questions and material are added after it is created.',
                style: TextStyle(fontSize: 11.5, color: T.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create session')),
        ],
      ),
    );
    if (confirm != true) return;
    await Db.createSession(
      courseId: widget.course!.id,
      moduleId: moduleId,
      title: finalTitle,
      code: finalCode,
    );
    await _load();
  }

  /// Copy a session as a template for the next run.
  Future<void> _copySession(TblSession s) async {
    final title = TextEditingController(text: '${s.title} (copy)');
    final code = TextEditingController(text: s.code);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Copy this session as a template'),
        content: DialogBody(
          maxWidth: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'The new session starts as planned with the same steps and timings, the same gate passwords, the same questions in the same order, and the same session material. Teams, answers, check-ins and peer ratings are not copied.',
                style: TextStyle(fontSize: 12, color: T.muted),
              ),
              const SizedBox(height: 12),
              TextField(controller: title, decoration: field('New title')),
              const SizedBox(height: 12),
              TextField(controller: code, decoration: field('Attendance code')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Copy session')),
        ],
      ),
    );
    if (ok != true) return;
    await Db.copySession(s.id, title: title.text, code: code.text);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Session copied as a template')));
  }

  /// Edit what a session carries: its title, the module it belongs to, the
  /// attendance code and the date. Steps and answers are untouched.
  Future<void> _editSession(TblSession s) async {
    final title = TextEditingController(text: s.title);
    final code = TextEditingController(text: s.code);
    final date = TextEditingController(text: s.date);
    var moduleId = s.moduleId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          scrollable: true,
          title: const Text('Edit session'),
          content: DialogBody(
            maxWidth: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: title,
                  autofocus: true,
                  onChanged: (_) => setSt(() {}),
                  decoration: field('Session title'),
                ),
                const SizedBox(height: 12),
                InputDecorator(
                  decoration: field('Module'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int?>(
                      value: moduleId,
                      isDense: true,
                      isExpanded: true,
                      items: [
                        for (final m in _modules) DropdownMenuItem<int?>(value: m.id, child: Text(m.title, overflow: TextOverflow.ellipsis)),
                        const DropdownMenuItem<int?>(value: null, child: Text('No module')),
                      ],
                      onChanged: (v) => setSt(() => moduleId = v),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextField(controller: date, decoration: field('Date', hint: 'YYYY-MM-DD'))),
                  const SizedBox(width: 12),
                  Expanded(child: TextField(controller: code, decoration: field('Attendance code'))),
                ]),
                const SizedBox(height: 10),
                const Text(
                  'The steps, the answers already given and the check-ins stay as they are. Changing the code only affects students who have not joined yet.',
                  style: TextStyle(fontSize: 11.5, color: T.muted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: title.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await Db.update(
      'sessions',
      {
        'title': title.text.trim(),
        'module_id': moduleId,
        'session_date': date.text.trim().isEmpty ? s.date : date.text.trim(),
        'attendance_code': code.text.trim().isEmpty ? s.code : code.text.trim().toUpperCase(),
      },
      where: 'id = ?',
      whereArgs: [s.id],
    );
    await _load();
  }

  /// Delete a session and say exactly what goes with it first.
  Future<void> _deleteSession(TblSession s) async {
    final rows = await Db.q(
      'SELECT (SELECT COUNT(*) FROM responses WHERE session_id = ?) AS answers, '
      '(SELECT COUNT(*) FROM team_responses WHERE session_id = ?) AS team_answers, '
      '(SELECT COUNT(*) FROM attendance WHERE session_id = ?) AS checkins, '
      '(SELECT COUNT(*) FROM peer_ratings WHERE session_id = ?) AS peers, '
      '(SELECT COUNT(*) FROM session_steps WHERE session_id = ?) AS steps',
      [s.id, s.id, s.id, s.id, s.id],
    );
    final r = rows.isEmpty ? const <String, Object?>{}
        : rows.first;
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Delete "${s.title}"?'),
        content: DialogBody(
          maxWidth: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('This deletes the session and everything recorded in it, and it cannot be undone:', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
              const SizedBox(height: 8),
              _summaryRow('Steps', '${n('steps')}'),
              _summaryRow('Student answers', '${n('answers')}'),
              _summaryRow('Team answers', '${n('team_answers')}'),
              _summaryRow('Check-ins', '${n('checkins')}'),
              _summaryRow('Peer ratings', '${n('peers')}'),
              const SizedBox(height: 8),
              const Text(
                'The course, its modules, its students and the questions in the bank stay. Material attached to this session goes with it.',
                style: TextStyle(fontSize: 11.5, color: T.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4232B)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete session'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await Db.delete('sessions', where: 'id = ?', whereArgs: [s.id]);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Sessions',
          subtitle: widget.course == null ? '' : '${widget.course!.code} · ${_sessions.length} sessions',
          actions: [FilledButton.icon(onPressed: widget.course == null ? null : _newSession, icon: const Icon(Icons.add, size: 18), label: const Text('New session'))],
        ),
        AppCard(
          title: 'All sessions',
          child: Column(
            children: [
              for (final s in _sessions)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFFF9FAFD), borderRadius: BorderRadius.circular(12), border: Border.all(color: T.borderSoft)),
                  child: LayoutBuilder(builder: (context, cons) {
                    // Below ~520 px the state and the button go under the title,
                    // otherwise the title is squeezed to one letter per line.
                    final narrow = cons.maxWidth < 520;
                    final head = Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: T.indigoSoft, borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.play_circle_outline, color: T.indigo, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: T.ink)),
                              const SizedBox(height: 2),
                              Text(
                                '${_modules.where((m) => m.id == s.moduleId).map((m) => m.title).firstOrNull ?? 'No module'} · ${s.date} · code ${s.code}',
                                style: const TextStyle(fontSize: 11.5, color: T.muted),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                    final open = FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: T.indigoSoft, foregroundColor: T.indigo),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionStartPage(sessionId: s.id))).then((_) => _load()),
                      child: const Text('Open'),
                    );
                    final tools = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Copy as a template',
                          onPressed: () => _copySession(s),
                          icon: const Icon(Icons.copy_all_outlined, size: 17, color: T.faint),
                        ),
                        IconButton(
                          tooltip: 'Edit session',
                          onPressed: () => _editSession(s),
                          icon: const Icon(Icons.edit_outlined, size: 17, color: T.faint),
                        ),
                        IconButton(
                          tooltip: 'Delete session',
                          onPressed: () => _deleteSession(s),
                          icon: const Icon(Icons.delete_outline, size: 17, color: T.faint),
                        ),
                        const SizedBox(width: 4),
                        open,
                      ],
                    );
                    if (!narrow) {
                      return Row(
                        children: [head, Pill.sessionState(s.status), const SizedBox(width: 10), tools],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        head,
                        const SizedBox(height: 10),
                        Row(children: [Pill.sessionState(s.status), const Spacer(), tools]),
                      ],
                    );
                  }),
                ),
              if (_sessions.isEmpty) const EmptyState(icon: Icons.play_circle_outline, title: 'No sessions', text: 'Create a session to run the readiness tests.'),
            ],
          ),
        ),
      ],
    );
  }
}

class SessionRunPage extends StatefulWidget {
  final int sessionId;
  const SessionRunPage({super.key, required this.sessionId});

  @override
  State<SessionRunPage> createState() => _SessionRunPageState();
}

class _SessionRunPageState extends State<SessionRunPage> {
  String? _err;
  TblSession? _session;
  List<SessionStep> _steps = const [];
  List<Question> _questions = const [];
  int _answeredIrat = 0;
  int _answeredTrat = 0;
  int _students = 0;
  int _teams = 0;
  Timer? _ticker;
  /// Ticks once a second. Only the clock listens, so the rest of the screen is
  /// not rebuilt every second.
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  bool _running = false;
  /// Team name and members, and which teams have sent a tRAT answer.
  Map<int, String> _teamNames = {};
  Map<int, List<String>> _teamMembers = {};
  Set<int> _teamsSubmitted = {};
  /// student_id -> extra minutes granted on the step that is open.
  Map<int, int> _extra = {};
  List<Student> _roster = const [];
  DateTime? _startedAt;
  int _elapsedBefore = 0;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_running) return;
      _tick.value++;
      // The teacher's own time for the step is the one that counts: when it
      // reaches zero the step closes itself and the next one opens.
      if (!_closing && _current != null && _remainingSeconds <= 0) {
        _closing = true;
        _timeUp();
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _tick.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final session = await Db.session(widget.sessionId);
      if (session == null) {
        if (mounted) setState(() => _err = 'Session ${widget.sessionId} is not in the database.');
        return;
      }
      final steps = await Db.steps(widget.sessionId);
      final questions = await Db.sessionQuestions(widget.sessionId);
      final irat = await Db.count('SELECT COUNT(DISTINCT student_id) FROM responses WHERE session_id = ? AND phase = ?', [widget.sessionId, 'irat']);
      final trat = await Db.count('SELECT COUNT(*) FROM team_responses WHERE session_id = ? AND phase = ?', [widget.sessionId, 'trat']);
      final students = await Db.count('SELECT COUNT(*) FROM attendance WHERE session_id = ?', [widget.sessionId]);
      final teams = await Db.count('SELECT COUNT(*) FROM teams WHERE session_id = ?', [widget.sessionId]);
      final teamNames = <int, String>{};
      final teamMembers = <int, List<String>>{};
      for (final t in await Db.teams(widget.sessionId)) {
        teamNames[t.id] = t.name;
        teamMembers[t.id] = (await Db.teamMembers(t.id)).map((s) => s.name).toList();
      }
      final extra = <int, int>{};
      final currentStep = session.currentStep;
      if (steps.isNotEmpty) {
        final stepId = steps[currentStep.clamp(0, steps.length - 1)].id;
        for (final r in await Db.q('SELECT student_id, extra_min FROM step_extensions WHERE step_id = ?', [stepId])) {
          final v = (r['extra_min'] as int?) ?? 0;
          if (v != 0) extra[r['student_id'] as int] = v;
        }
      }
      final checkedIn = await Db.courseStudents(session.courseId);
      final submitted = <int>{
        for (final r in await Db.q('SELECT DISTINCT team_id FROM team_responses WHERE session_id = ? AND phase = ?', [widget.sessionId, 'trat']))
          r['team_id'] as int
      };
      if (!mounted) return;
      setState(() {
        _teamNames = teamNames;
        _teamMembers = teamMembers;
        _teamsSubmitted = submitted;
        _extra = extra;
        _roster = checkedIn;
        _session = session;
        _steps = steps;
        _questions = questions;
        _answeredIrat = irat;
        _answeredTrat = trat;
        _students = students;
        _teams = teams;
      });
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  SessionStep? get _current {
    if (_steps.isEmpty) return null;
    final i = (_session?.currentStep ?? 0).clamp(0, _steps.length - 1);
    return _steps[i];
  }

  int get _remainingSeconds {
    final step = _current;
    if (step == null) return 0;
    final total = step.durationMin * 60;
    final elapsed = _elapsedBefore + (_running && _startedAt != null ? DateTime.now().difference(_startedAt!).inSeconds : 0);
    return (total - elapsed).clamp(0, total);
  }

  Future<void> _start() async {
    final step = _current;
    if (step == null) return;
    if (step.kind == 'trat') await Db.ensureTeamsForSession(widget.sessionId);
    if (step.startedAt == null) {
      await Db.update('session_steps', {'started_at': DateTime.now().toIso8601String()}, where: 'id = ?', whereArgs: [step.id]);
    }
    await Db.update('sessions', {'status': 'live'}, where: 'id = ?', whereArgs: [widget.sessionId]);
    setState(() {
      _running = true;
      _startedAt = DateTime.now();
    });
  }

  /// Runs when a step's countdown reaches zero.
  Future<void> _timeUp() async {
    final step = _current;
    _pause();
    if (step != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Time is up for ${step.title}. The step is closed.')),
      );
    }
    await _next();
    _closing = false;
  }

  /// Opens the student screen for one step, exactly as a student sees it, so the
  /// teacher can check every step before (or while) it runs.
  Future<void> _previewStep(int stepIndex) async {
    final students = await Db.attendeeStudents(widget.sessionId);
    final roster = students.isNotEmpty ? students : await Db.courseStudents(_session?.courseId ?? 0);
    if (roster.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Add students to this session first.')));
      return;
    }
    if (!mounted) return;
    Student? picked = roster.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('Preview as student'),
          content: DialogBody(
            maxWidth: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('You will see the step exactly as this student does. Answers are not saved.',
                    style: TextStyle(fontSize: 12, color: T.muted)),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: picked?.id,
                  decoration: field('Student'),
                  items: [
                    for (final st in roster)
                      DropdownMenuItem(value: st.id, child: Text('${st.name}${st.number.isEmpty ? '' : ' · ${st.number}'}', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setSt(() => picked = roster.firstWhere((e) => e.id == v)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: picked == null ? null : () => Navigator.pop(ctx, true), child: const Text('Open preview')),
          ],
        ),
      ),
    );
    if (ok != true || picked == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => StudentHomePage(
        sessionId: widget.sessionId,
        student: picked!,
        preview: true,
        previewStep: stepIndex,
      ),
    ));
  }

  /// The teacher sets how long each step runs; his number wins over the default.
  /// Locks a step with a key the teacher gives out, or clears it.
  Future<void> _editGate(SessionStep step) async {
    final ctrl = TextEditingController(text: step.gatePassword ?? '');
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Key for “${step.title}”'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Students cannot enter this step until they type this key. Leave it empty to keep the step open.',
              style: TextStyle(fontSize: 12.5, color: T.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Key', hintText: 'for example: TEAM2'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (save != true) return;
    await Db.exec('UPDATE session_steps SET gate_password = ? WHERE id = ?',
        [ctrl.text.trim().isEmpty ? null : ctrl.text.trim(), step.id]);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ctrl.text.trim().isEmpty ? 'Step is open again' : 'Step locked with a key')));
  }

  Future<void> _editDuration(SessionStep step) async {
    final minutes = TextEditingController(text: '${step.durationMin}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Time for ${step.title}'),
        content: DialogBody(
          maxWidth: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: minutes,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: field('Minutes'),
                onSubmitted: (_) => Navigator.pop(ctx, true),
              ),
              const SizedBox(height: 8),
              const Text('The countdown uses this and closes the step when it reaches zero.',
                  style: TextStyle(fontSize: 11.5, color: T.muted)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final value = int.tryParse(minutes.text.trim());
    if (value == null || value <= 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a whole number of minutes.')));
      return;
    }
    await Db.update('session_steps', {'duration_min': value}, where: 'id = ?', whereArgs: [step.id]);
    _elapsedBefore = 0;
    _startedAt = _running ? DateTime.now() : null;
    await _load();
  }

  void _pause() {
    if (_running && _startedAt != null) {
      _elapsedBefore += DateTime.now().difference(_startedAt!).inSeconds;
    }
    setState(() {
      _running = false;
      _startedAt = null;
    });
  }

  Future<void> _next() async {
    final step = _current;
    if (step == null) return;
    if (step.kind == 'trat') await Db.ensureTeamsForSession(widget.sessionId);
    _pause();
    await Db.update('session_steps', {'ended_at': DateTime.now().toIso8601String()}, where: 'id = ?', whereArgs: [step.id]);
    final next = (_session?.currentStep ?? 0) + 1;
    if (next >= _steps.length) {
      await Db.update('sessions', {'status': 'done'}, where: 'id = ?', whereArgs: [widget.sessionId]);
    } else {
      await Db.update('sessions', {'current_step': next}, where: 'id = ?', whereArgs: [widget.sessionId]);
    }
    _elapsedBefore = 0;
    await _load();
  }

  /// One line that tells the teacher what to do on the step that is open.
  String get _nowLine {
    final step = _current;
    if (step == null) return 'This session has no steps yet.';
    switch (step.kind) {
      case 'irat':
        return 'Students answer on their own. Watch the iRAT count, then move to the team test when most have finished.';
      case 'trat':
        return 'Each team answers together and submits one answer per question. The roster below shows who has submitted.';
      case 'clarify':
        return 'Go through the questions the teams missed; the report lists them in order.';
      case 'application':
        return 'Teams work the problem together, then report their choice.';
      case 'peer':
        return 'Every student rates their teammates. The results show under Peer review in the monitor.';
      default:
        return 'Wrap up: export the session report, then close the session.';
    }
  }

  /// The whole session in one line, so the teacher can see where they are.
  Widget _strip() {
    final current = (_session?.currentStep ?? 0).clamp(0, _steps.isEmpty ? 0 : _steps.length - 1);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.arrow_forward, size: 15, color: T.indigo),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_nowLine,
                    style: const TextStyle(fontSize: 12.5, height: 1.35, color: T.ink, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < _steps.length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i == _steps.length - 1 ? 0 : 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          height: 5,
                          decoration: BoxDecoration(
                            color: i < current ? T.green : (i == current ? T.indigo : const Color(0xFFE9EAF1)),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _steps[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: i == current ? T.indigo : T.faint,
                            fontWeight: i == current ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// The run sheet: what the teacher holds during the session. Every step with
  /// its timing, its gate password, and how many questions it carries.
  Future<void> _exportRunSheet() async {
    final session = _session;
    if (session == null) return;
    final doc = PdfDoc(title: 'TBL run sheet');
    doc.heading('Run sheet');
    doc.text('${session.title}');
    doc.muted('Session date ${session.date}   -   attendance code ${session.code}');
    doc.gap(6);
    doc.rule();

    var total = 0;
    for (final step in _steps) {
      total += step.durationMin;
    }
    doc.text('${_steps.length} steps, $total minutes in total');
    doc.gap(10);

    for (var i = 0; i < _steps.length; i++) {
      final step = _steps[i];
      doc.subheading('${i + 1}. ${step.title}   (${step.durationMin} min)');
      final gate = step.gatePassword ?? '';
      if (gate.isNotEmpty) {
        doc.text('Gate password: $gate');
      }
      final questions = step.kind == 'irat' || step.kind == 'trat'
          ? _questions
          : const <Question>[];
      if (questions.isNotEmpty) {
        doc.muted('${questions.length} question${questions.length == 1 ? '' : 's'} in this step');
      }
      if (step.startedAt != null && step.startedAt!.isNotEmpty) {
        doc.muted('Started ${step.startedAt}');
      }
      if (step.endedAt != null && step.endedAt!.isNotEmpty) {
        doc.muted('Ended ${step.endedAt}');
      }
      doc.gap(6);
    }

    doc.rule();
    doc.muted('What to say: teams stay in their seats, phones face down between steps, '
        'and the clarification step is for the questions the whole room missed.');

    final bytes = doc.build();
    final where = await saveBytes('TBL-run-sheet-${session.date}.pdf', bytes, mime: 'application/pdf');
    await Db.exec('INSERT INTO session_reports(session_id, kind, name, created_at) VALUES(?,?,?,?)',
        [session.id, 'runsheet', 'TBL-run-sheet-${session.date}.pdf', DateTime.now().toIso8601String()]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Run sheet saved to $where')));
  }

  /// Extra minutes granted to one student on the step that is open.
  Future<void> _addExtra(Student st, int minutes) async {
    final step = _current;
    if (step == null) return;
    final next = ((_extra[st.id] ?? 0) + minutes).clamp(0, 60);
    await Db.exec(
      'INSERT OR REPLACE INTO step_extensions(step_id, student_id, extra_min, created_at) VALUES(?,?,?,?)',
      [step.id, st.id, next, DateTime.now().toIso8601String()],
    );
    await _load();
  }

  Widget _extraCard() {
    final step = _current;
    if (step == null || _roster.isEmpty) return const SizedBox();
    return AppCard(
      title: 'Extra time',
      subtitle: 'Give one student more time on ${step.title} without moving the step for the class',
      child: Column(
        children: [
          for (final st in _roster)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(child: Text(st.name, style: const TextStyle(fontSize: 12.5, color: T.ink))),
                  Text((_extra[st.id] ?? 0) == 0 ? 'no extra' : '+${_extra[st.id]} min',
                      style: TextStyle(fontSize: 11.5, color: (_extra[st.id] ?? 0) == 0 ? T.muted : T.teal)),
                  IconButton(
                    tooltip: 'Five minutes less',
                    onPressed: () => _addExtra(st, -5),
                    icon: const Icon(Icons.remove_circle_outline, size: 16, color: T.faint),
                  ),
                  IconButton(
                    tooltip: 'Five more minutes',
                    onPressed: () => _addExtra(st, 5),
                    icon: const Icon(Icons.add_circle_outline, size: 16, color: T.teal),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Who has sent the team answer, by team and by student.
  Widget _tratRoster() {
    if (_teamNames.isEmpty) {
      return AppCard(
        title: 'tRAT roster',
        subtitle: 'Submitted or not, per student',
        child: const EmptyState(icon: Icons.groups_2_outlined, title: 'No teams yet', text: 'Form teams to see who has submitted.'),
      );
    }
    final done = _teamsSubmitted.length;
    return AppCard(
      title: 'tRAT roster',
      subtitle: '$done of ${_teamNames.length} teams submitted',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final id in _teamNames.keys)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_teamsSubmitted.contains(id) ? Icons.check_circle : Icons.radio_button_unchecked,
                      size: 16, color: _teamsSubmitted.contains(id) ? T.green : T.faint),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_teamNames[id] ?? 'Team $id',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.ink)),
                        Text((_teamMembers[id] ?? const []).join(', '),
                            style: const TextStyle(fontSize: 11.5, color: T.muted)),
                      ],
                    ),
                  ),
                  Pill(_teamsSubmitted.contains(id) ? 'submitted' : 'waiting',
                      color: _teamsSubmitted.contains(id) ? T.green : T.muted,
                      bg: _teamsSubmitted.contains(id) ? T.greenSoft : const Color(0xFFF1F2F6),
                      small: true),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _mmss(int seconds) => '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final step = _current;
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
    if (_session == null) {
      return const Scaffold(backgroundColor: T.canvas, body: LoadingPane(label: 'Loading session…'));
    }
    return Scaffold(
      backgroundColor: T.canvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: T.ink), onPressed: () => Navigator.pop(context)),
        title: Text(_session?.title ?? 'Session', style: const TextStyle(color: T.ink, fontSize: 15.5, fontWeight: FontWeight.w600)),
        actions: [
          if (_session != null)
            IconButton(
              tooltip: 'Run sheet (PDF)',
              onPressed: _exportRunSheet,
              icon: const Icon(Icons.print_outlined, size: 19, color: T.inkSoft),
            ),
          if (_session != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => MonitorPage(sessionId: widget.sessionId)))
                    .then((_) => _load()),
                icon: const Icon(Icons.insights_outlined, size: 17),
                label: const Text('Monitor'),
              ),
            ),
          if (_session != null) Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: Pill.status(_session!.status))),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _strip(),
                const SizedBox(height: 14),
                LayoutBuilder(builder: (context, cons) {
                  final wide = cons.maxWidth > 820;
                  final timer = AppCard(
                    title: step?.title ?? 'No steps',
                    subtitle: step == null
                        ? ''
                        : 'Step ${(_session?.currentStep ?? 0) + 1} of ${_steps.length} · ${step.durationMin} ${step.durationMin == 1 ? 'minute' : 'minutes'}',
                    child: Column(
                      children: [
                        ValueListenableBuilder<int>(
                          valueListenable: _tick,
                          builder: (context, _, __) => Text(_mmss(_remainingSeconds),
                              style: const TextStyle(fontSize: 54, fontWeight: FontWeight.w800, color: T.ink, letterSpacing: -1.5)),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: _running ? _pause : _start,
                              icon: Icon(_running ? Icons.pause : Icons.play_arrow_rounded, size: 18),
                              label: Text(_running ? 'Pause' : 'Start step'),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(onPressed: _next, icon: const Icon(Icons.skip_next, size: 18), label: const Text('Next step')),
                          ],
                        ),
                      ],
                    ),
                  );
                  final live = AppCard(
                    title: 'Live',
                    subtitle: 'Who has answered so far',
                    child: Column(
                      children: [
                        _LiveRow(label: 'Checked in', value: '$_students', icon: Icons.how_to_reg_outlined),
                        _LiveRow(label: 'Teams', value: '$_teams', icon: Icons.diversity_3_outlined),
                        _LiveRow(label: 'iRAT answers (students)', value: '$_answeredIrat', icon: Icons.person_outline),
                        _LiveRow(label: 'tRAT answers (teams)', value: '$_answeredTrat', icon: Icons.groups_2_outlined),
                        _LiveRow(label: 'Questions in this session', value: '${_questions.length}', icon: Icons.quiz_outlined),
                      ],
                    ),
                  );
                  return wide
                      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(flex: 3, child: timer),
                          const SizedBox(width: 16),
                          Expanded(flex: 2, child: live),
                        ])
                      : Column(children: [timer, const SizedBox(height: 16), live]);
                }),
                if (_current?.kind == 'trat') ...[
                  const SizedBox(height: 16),
                  _tratRoster(),
                ],
                const SizedBox(height: 16),
                _extraCard(),
                const SizedBox(height: 16),
                AppCard(
                  title: 'Steps',
                  subtitle: 'Tap a step to jump to it, or tap the minutes to change the time',
                  child: Column(
                    children: [
                      for (var i = 0; i < _steps.length; i++)
                        InkWell(
                          onTap: () async {
                            _pause();
                            _elapsedBefore = 0;
                            await Db.update('sessions', {'current_step': i}, where: 'id = ?', whereArgs: [widget.sessionId]);
                            await _load();
                          },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            decoration: BoxDecoration(
                              color: i == (_session?.currentStep ?? 0) ? T.indigoSoft : const Color(0xFFF9FAFD),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: i == (_session?.currentStep ?? 0) ? const Color(0xFFD6D9FA) : T.borderSoft),
                            ),
                            child: Row(
                              children: [
                                Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: T.faint)),
                                const SizedBox(width: 12),
                                Expanded(child: Text(_steps[i].title, style: const TextStyle(fontSize: 13, color: T.inkSoft, fontWeight: FontWeight.w500))),
                                InkWell(
                                  onTap: () => _editDuration(_steps[i]),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                    child: Row(
                                      children: [
                                        Text('${_steps[i].durationMin} min', style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                        const SizedBox(width: 4),
                                        const Icon(Icons.edit_outlined, size: 13, color: T.faint),
                                      ],
                                    ),
                                  ),
                                ),
                                if (_steps[i].endedAt != null) ...[
                                  const SizedBox(width: 8),
                                  const Icon(Icons.check_circle, size: 16, color: T.green),
                                ],
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: _steps[i].locked ? 'This step needs a key to enter' : 'Lock this step with a key',
                                  onPressed: () => _editGate(_steps[i]),
                                  icon: Icon(_steps[i].locked ? Icons.lock : Icons.lock_open_outlined,
                                      size: 16, color: _steps[i].locked ? T.amber : T.faint),
                                ),
                                const SizedBox(width: 2),
                                IconButton(
                                  tooltip: 'Preview this step as a student',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _previewStep(i),
                                  icon: const Icon(Icons.visibility_outlined, size: 17, color: T.indigo),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AppCard(
                  title: 'Session questions',
                  subtitle: '${_questions.length} questions in this session',
                  child: Column(
                    children: [
                      for (var i = 0; i < _questions.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${i + 1}.', style: const TextStyle(fontSize: 12, color: T.faint, fontWeight: FontWeight.w700)),
                              const SizedBox(width: 8),
                              Expanded(child: Text(_questions[i].stem, style: const TextStyle(fontSize: 12.8, color: T.inkSoft))),
                              const SizedBox(width: 8),
                              Pill.type(_questions[i].type),
                            ],
                          ),
                        ),
                      if (_questions.isEmpty) const Text('No questions attached to this session yet.', style: TextStyle(fontSize: 12.5, color: T.muted)),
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

class _LiveRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _LiveRow({required this.label, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 16, color: T.indigo),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, color: T.inkSoft))),
          Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T.ink)),
        ],
      ),
    );
  }
}
