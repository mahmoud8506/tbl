import 'dart:convert';

import 'package:flutter/material.dart';

import '../db.dart';
import '../grading.dart';
import '../models.dart';
import '../theme.dart';
import 'students_page.dart';
import 'widgets.dart';

/// Student side: join with a session code, answer the readiness test, rate the
/// team, then see the score.
class StudentJoinPage extends StatefulWidget {
  /// A link can carry the code and the student number so the app opens on the
  /// right session, which the classroom shortcut uses.
  final String? autoCode;
  final String? autoNumber;
  const StudentJoinPage({super.key, this.autoCode, this.autoNumber});

  @override
  State<StudentJoinPage> createState() => _StudentJoinPageState();
}

class _StudentJoinPageState extends State<StudentJoinPage> {
  final _code = TextEditingController();
  TblSession? _session;
  List<Student> _students = const [];
  Student? _student;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final code = widget.autoCode;
    if (code != null && code.isNotEmpty) {
      _code.text = code;
      WidgetsBinding.instance.addPostFrameCallback((_) => _find());
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final code = _code.text.trim().toUpperCase();
    final rows = await Db.q('SELECT * FROM sessions WHERE UPPER(attendance_code) = ? ORDER BY id DESC LIMIT 1', [code]);
    if (rows.isEmpty) {
      setState(() {
        _busy = false;
        _error = 'No session with that code. Ask your teacher for the code on the board.';
      });
      return;
    }
    final session = TblSession.from(rows.first);
    final students = await Db.courseStudents(session.courseId);
    setState(() {
      _busy = false;
      _session = session;
      _students = students;
    });
    final number = widget.autoNumber;
    if (number != null && students.isNotEmpty) {
      final match = students.where((s) => s.number == number).firstOrNull;
      final picked = match ?? students.first;
      setState(() => _student = picked);
      await _join();
    }
  }

  Future<void> _join() async {
    final s = _session;
    final st = _student;
    if (s == null || st == null) return;
    await Db.checkIn(s.id, st.id, method: 'code');
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => StudentHomePage(sessionId: s.id, student: st)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.canvas,
      appBar: AppBar(backgroundColor: Colors.white, elevation: 0, title: const Text('Join a session', style: TextStyle(color: T.ink, fontSize: 16, fontWeight: FontWeight.w600))),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: T.border)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Session code', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.inkSoft)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(hintText: 'e.g. CMS241'),
                    onSubmitted: (_) => _find(),
                  ),
                  if (_session == null) ...[
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _busy ? null : _find, child: Text(_busy ? 'Looking…' : 'Find session')),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: const TextStyle(fontSize: 12.5, color: T.red)),
                    ],
                  ] else ...[
                    const SizedBox(height: 14),
                    Pill('${_session!.title} · ${_session!.date}', color: T.green, bg: T.greenSoft, icon: Icons.event_available),
                    const SizedBox(height: 16),
                    const Text('Your name', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.inkSoft)),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<int>(
                      initialValue: _student?.id,
                      decoration: const InputDecoration(hintText: 'Choose your name'),
                      items: [for (final s in _students) DropdownMenuItem(value: s.id, child: Text('${s.name} · ${s.number}'))],
                      onChanged: (v) => setState(() => _student = _students.firstWhere((e) => e.id == v)),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _student == null ? null : _join, child: const Text('Check in and continue')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StudentHomePage extends StatefulWidget {
  final int sessionId;
  final Student student;

  /// Opened from the teacher side: shows the same screens a student sees, for
  /// any step, and never writes an answer.
  final bool preview;
  final int? previewStep;
  const StudentHomePage({super.key, required this.sessionId, required this.student, this.preview = false, this.previewStep});

  @override
  State<StudentHomePage> createState() => _StudentHomePageState();
}

class _StudentHomePageState extends State<StudentHomePage> {
  TblSession? _session;
  List<SessionStep> _steps = const [];
  List<Question> _questions = const [];
  Map<int, String> _answers = {};
  Map<int, ({String answer, String by})> _teamAnswers = {};
  List<Student> _teammates = const [];
  bool _showIntro = false;
  Team? _team;
  bool _loading = true;
  String? _err;
  /// Steps this student has already unlocked with the teacher's key.
  Set<int> _openSteps = {};
  /// What this student has already given each teammate, criterion by criterion.
  final Map<int, Map<String, int>> _peerScores = {};
  /// step_id -> extra minutes this student was granted.
  Map<int, int> _extras = {};
  final _gateKey = TextEditingController();
  String? _gateError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _gateKey.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final session = await Db.session(widget.sessionId);
      if (session == null) {
        if (mounted) setState(() { _err = 'Session ${widget.sessionId} is not in the database.'; _loading = false; });
        return;
      }
      final steps = await Db.steps(widget.sessionId);
      final all = await Db.sessionQuestions(widget.sessionId);
      var teamOf = await Db.teamOfStudent(widget.sessionId);
      if (!teamOf.containsKey(widget.student.id)) {
        // A checked-in student must have a team before the team readiness test.
        await Db.ensureTeamsForSession(widget.sessionId);
        teamOf = await Db.teamOfStudent(widget.sessionId);
      }
      final teamId = teamOf[widget.student.id];
      Team? team;
      List<Student> teammates = const [];
      if (teamId != null) {
        final teams = await Db.teams(widget.sessionId);
        team = teams.where((t) => t.id == teamId).firstOrNull;
        teammates = (await Db.teamMembers(teamId)).where((s) => s.id != widget.student.id).toList();
      }
      final teamAnswers = <int, ({String answer, String by})>{};
      if (teamId != null) {
        final rows = await Db.q(
          'SELECT tr.question_id, tr.answer, s.name AS by_name FROM team_responses tr '
          'LEFT JOIN students s ON s.id = tr.submitted_by WHERE tr.session_id = ? AND tr.team_id = ?',
          [widget.sessionId, teamId],
        );
        for (final r in rows) {
          teamAnswers[r['question_id'] as int] = (
            answer: (r['answer'] ?? '') as String,
            by: (r['by_name'] ?? 'a teammate') as String,
          );
        }
      }
      final extras = <int, int>{};
      for (final r in await Db.q('SELECT step_id, extra_min FROM step_extensions WHERE student_id = ?', [widget.student.id])) {
        final v = (r['extra_min'] as int?) ?? 0;
        if (v > 0) extras[r['step_id'] as int] = v;
      }
      final peerScores = <int, Map<String, int>>{};
      for (final r in await Db.q('SELECT ratee_id, criteria FROM peer_ratings WHERE session_id = ? AND rater_id = ?',
          [widget.sessionId, widget.student.id])) {
        final raw = (r['criteria'] as String?) ?? '';
        final map = <String, int>{};
        for (final part in raw.split(',')) {
          final kv = part.split('=');
          if (kv.length == 2) {
            final v = int.tryParse(kv[1]);
            if (v != null) map[kv[0]] = v;
          }
        }
        if (map.isNotEmpty) peerScores[r['ratee_id'] as int] = map;
      }
      final openSteps = <int>{};
      for (final r in await Db.q("SELECT key FROM app_meta WHERE key LIKE ?", ['gate_ok_${widget.student.id}_%'])) {
        final k = (r['key'] as String?) ?? '';
        final id = int.tryParse(k.split('_').last);
        if (id != null) openSteps.add(id);
      }
      if (!mounted) return;
      setState(() {
        _openSteps = openSteps;
        _extras = extras;
        _peerScores
          ..clear()
          ..addAll(peerScores);
        _session = session;
        _steps = steps;
        _questions = all;
        _team = team;
        _teammates = teammates;
        _teamAnswers = teamAnswers;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  SessionStep? get _current {
    if (_steps.isEmpty) return null;
    final i = (widget.previewStep ?? _session?.currentStep ?? 0).clamp(0, _steps.length - 1);
    // A student who was given extra time keeps the step that just closed for
    // the class until their own deadline passes.
    if (widget.previewStep == null && i > 0) {
      final prev = _steps[i - 1];
      final extra = _extras[prev.id] ?? 0;
      if (extra > 0 && prev.startedAt != null) {
        final start = DateTime.tryParse(prev.startedAt!);
        final deadline = start?.add(Duration(minutes: prev.durationMin + extra));
        if (deadline != null && DateTime.now().isBefore(deadline)) return prev;
      }
    }
    return _steps[i];
  }

  /// The extra minutes this student has on the step in front of them.
  int get _extraOnCurrent {
    final step = _current;
    if (step == null) return 0;
    return _extras[step.id] ?? 0;
  }

  Future<void> _submit(Question q, String answer) async {
    if (widget.preview) return;
    final step = _current;
    if (step == null || answer.trim().isEmpty) return;
    final options = await Db.options(q.id);
    final result = gradeAnswer(q, options, answer);
    final phase = step.kind == 'trat' ? 'trat' : 'irat';
    if (phase == 'trat') {
      final teamId = _team?.id;
      if (teamId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You are not in a team yet. Ask your teacher to form teams.')));
        }
        return;
      }
      final existing = await Db.q('SELECT id FROM team_responses WHERE session_id = ? AND question_id = ? AND team_id = ? AND phase = ?', [widget.sessionId, q.id, teamId, 'trat']);
      if (existing.isEmpty) {
        await Db.insert('team_responses', {
          'session_id': widget.sessionId,
          'question_id': q.id,
          'team_id': teamId,
          'phase': 'trat',
          'answer': answer,
          'is_correct': result.correct ? 1 : 0,
          'score': result.score,
          'submitted_by': widget.student.id,
          'submitted_at': DateTime.now().toIso8601String(),
        });
        setState(() => _teamAnswers[q.id] = (answer: answer, by: widget.student.name));
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your team has already answered this one.')));
        }
        return;
      }
    } else {
      await Db.exec(
        'INSERT OR REPLACE INTO responses(session_id, question_id, student_id, team_id, phase, answer, is_correct, score, submitted_at) VALUES(?,?,?,?,?,?,?,?,?)',
        [widget.sessionId, q.id, widget.student.id, _team?.id, phase, answer, result.correct ? 1 : 0, result.score, DateTime.now().toIso8601String()],
      );
    }
    setState(() => _answers[q.id] = answer);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.correct ? 'Answer saved — correct' : 'Answer saved')));
  }

  /// Checks the key the student typed against the step's key.
  Future<void> _unlock(SessionStep step) async {
    final typed = _gateKey.text.trim();
    final expected = (step.gatePassword ?? '').trim();
    if (typed.isEmpty) {
      setState(() => _gateError = 'Type the key first');
      return;
    }
    if (typed.toLowerCase() != expected.toLowerCase()) {
      setState(() => _gateError = 'That key is not right');
      return;
    }
    await Db.exec('INSERT OR REPLACE INTO app_meta(key, value) VALUES(?, ?)',
        ['gate_ok_${widget.student.id}_${step.id}', DateTime.now().toIso8601String()]);
    if (!mounted) return;
    setState(() {
      _openSteps = {..._openSteps, step.id};
      _gateError = null;
      _gateKey.clear();
    });
  }

  /// One rating per criterion; the score the reports use is their average.
  Future<void> _rate(Student teammate, Map<String, int> scores) async {
    final values = scores.values.toList();
    final avg = values.isEmpty ? 0.0 : values.reduce((a, b) => a + b) / values.length;
    await Db.exec(
      'INSERT OR REPLACE INTO peer_ratings(session_id, rater_id, ratee_id, score, comment, criteria, created_at) VALUES(?,?,?,?,?,?,?)',
      [
        widget.sessionId,
        widget.student.id,
        teammate.id,
        double.parse(avg.toStringAsFixed(2)),
        '',
        scores.entries.map((e) => '${e.key}=${e.value}').join(','),
        DateTime.now().toIso8601String(),
      ],
    );
    if (!mounted) return;
    setState(() => _peerScores[teammate.id] = scores);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Rated ${teammate.name}')));
  }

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
    final step = _current;
    final quiz = step != null && step.isQuiz;
    if (step != null && step.locked && !_openSteps.contains(step.id) && !widget.preview) {
      return Scaffold(
        backgroundColor: T.canvas,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          title: Text('${widget.student.name} · ${_team?.name ?? 'team pending'}',
              style: const TextStyle(color: T.ink, fontSize: 14.5, fontWeight: FontWeight.w600)),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AppCard(
                title: 'Step locked',
                subtitle: step.title,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Your teacher will give you the key for this step. Type it to go on.',
                        style: TextStyle(fontSize: 12.5, color: T.muted)),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _gateKey,
                      autofocus: true,
                      decoration: InputDecoration(labelText: 'Key', errorText: _gateError),
                      onSubmitted: (_) => _unlock(step),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(onPressed: () => _unlock(step), child: const Text('Unlock')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: T.canvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          widget.preview
              ? 'Preview · ${widget.student.name} · ${_team?.name ?? 'no team'}'
              : '${widget.student.name} · ${_team?.name ?? 'team pending'}',
          style: const TextStyle(color: T.ink, fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: 'How this course works',
            onPressed: () => setState(() => _showIntro = true),
            icon: const Icon(Icons.info_outline, size: 19, color: T.muted),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(child: Pill(step?.title ?? 'Waiting', color: T.indigo, bg: T.indigoSoft)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.preview)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: T.amberSoft, borderRadius: BorderRadius.circular(10)),
                      child: Row(
                        children: [
                          const Icon(Icons.visibility_outlined, size: 18, color: T.amber),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Preview of ${step?.title ?? 'the session'} as ${widget.student.name} sees it. Answers are not saved.',
                              style: const TextStyle(fontSize: 12, color: T.inkSoft),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                // The student's own code: the teacher scans it to check them in.
                if (!widget.preview && _session != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: AppCard(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: T.border)),
                            child: QrView(data: 'TBL:${_session!.code}:${widget.student.number}', size: 96),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('YOUR CHECK-IN CODE',
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: T.faint, letterSpacing: .5)),
                                const SizedBox(height: 4),
                                Text(widget.student.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T.ink)),
                                Text('${widget.student.number} · session ${_session!.code}',
                                    style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                const SizedBox(height: 6),
                                const Text('Show this to your teacher if they scan instead of typing the code.',
                                    style: TextStyle(fontSize: 11, color: T.muted)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_showIntro)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: AppCard(
                      title: 'How this course works',
                      subtitle: 'Team-based learning, in four lines',
                      trailing: TextButton(
                        onPressed: () async {
                          await Db.setMeta('intro_seen_${widget.student.id}', DateTime.now().toIso8601String());
                          if (mounted) setState(() => _showIntro = false);
                        },
                        child: const Text('Got it'),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text('1. Read the material before the session. It is on the session page.', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
                          SizedBox(height: 6),
                          Text('2. iRAT: you answer the readiness questions on your own. It counts for your own mark.', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
                          SizedBox(height: 6),
                          Text('3. tRAT: the same questions, answered once per team. Everyone on the team sees the answer and who submitted it.', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
                          SizedBox(height: 6),
                          Text('4. Application: your team solves a problem and reports its choice. Then you rate how each teammate contributed.', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
                          SizedBox(height: 8),
                          Text('Your teacher sees the answers and the peer ratings; the ratings are there so free-riders do not go unnoticed.',
                              style: TextStyle(fontSize: 11.5, color: T.muted)),
                        ],
                      ),
                    ),
                  ),
                // Every student sees which team they are in, on every step.
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: AppCard(
                    title: _team == null ? 'Your team' : 'Your team · ${_team!.name}',
                    subtitle: _teammates.isEmpty
                        ? 'Your teacher has not put you in a team yet'
                        : '${_teammates.length + 1} members: you and ${_teammates.map((e) => e.name).join(', ')}',
                    child: _team == null
                        ? const EmptyState(
                            icon: Icons.groups_2_outlined,
                            title: 'No team yet',
                            text: 'Teams are drawn before the readiness test; ask your teacher if you are not in one.',
                          )
                        : Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Pill('You · ${widget.student.name}', color: T.indigo, bg: T.indigoSoft, icon: Icons.person_outline),
                              for (final mate in _teammates) Pill(mate.name, color: T.inkSoft, bg: const Color(0xFFF1F2F6)),
                            ],
                          ),
                  ),
                ),
                if (step == null)
                  const AppCard(child: EmptyState(icon: Icons.hourglass_empty, title: 'The session has not started', text: 'Your teacher will open the first step.')),
                if (step != null && !quiz && step.kind != 'peer')
                  AppCard(
                    title: step.title,
                    child: const EmptyState(icon: Icons.groups_2_outlined, title: 'Follow your teacher', text: 'This step is run in class. The readiness questions open in the iRAT and tRAT steps.'),
                  ),
                if (step != null && step.kind == 'peer')
                  AppCard(
                    title: 'Rate your team',
                    subtitle: 'One to five on each point. Your teacher sees the average, not who wrote what.',
                    child: Column(
                      children: [
                        for (final mate in _teammates)
                          Builder(builder: (context) {
                            final given = _peerScores[mate.id] ?? const <String, int>{};
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                                decoration: BoxDecoration(color: const Color(0xFFF9FAFD), borderRadius: BorderRadius.circular(10), border: Border.all(color: T.borderSoft)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Avatar(mate.initials, size: 28),
                                        const SizedBox(width: 10),
                                        Expanded(child: Text(mate.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.ink))),
                                        if (given.length == peerCriteria.length)
                                          const Pill('rated', color: T.green, bg: T.greenSoft, small: true),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    for (final c in peerCriteria)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Row(
                                          children: [
                                            SizedBox(width: 104, child: Text(c, style: const TextStyle(fontSize: 11.5, color: T.muted))),
                                            for (var i = 1; i <= 5; i++)
                                              InkWell(
                                                borderRadius: BorderRadius.circular(4),
                                                onTap: () => _rate(mate, {...given, c: i}),
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                                                  child: Icon(
                                                    (given[c] ?? 0) >= i ? Icons.star : Icons.star_border,
                                                    size: 17,
                                                    color: (given[c] ?? 0) >= i ? T.amber : T.faint,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        if (_teammates.isEmpty) const Text('You are not in a team yet.', style: TextStyle(fontSize: 12.5, color: T.muted)),
                      ],
                    ),
                  ),
                if (quiz && step.kind == 'trat')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: T.indigoSoft, borderRadius: BorderRadius.circular(10)),
                      child: Row(
                        children: [
                          const Icon(Icons.groups_2_outlined, size: 18, color: T.indigo),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Your team answers together: ${_team?.name ?? 'no team yet'}. One answer per team for each question, and everyone sees it.',
                              style: const TextStyle(fontSize: 12, color: T.indigoDeep),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_extraOnCurrent > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: T.tealSoft, borderRadius: BorderRadius.circular(10)),
                      child: Row(
                        children: [
                          const Icon(Icons.timer_outlined, size: 18, color: T.teal),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Your teacher gave you $_extraOnCurrent extra minutes on this step. It stays open for you after it closes for the class.',
                              style: const TextStyle(fontSize: 12, color: T.inkSoft),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (quiz)
                  for (var i = 0; i < _questions.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: AnswerCard(
                        index: i + 1,
                        total: _questions.length,
                        question: _questions[i],
                        answer: step.kind == 'trat' ? _teamAnswers[_questions[i].id]?.answer : _answers[_questions[i].id],
                        lockedBy: step.kind == 'trat' ? _teamAnswers[_questions[i].id]?.by : null,
                        teamMode: step.kind == 'trat',
                        onSubmit: (value) => _submit(_questions[i], value),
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

/// One question with the right input for its type.
class AnswerCard extends StatefulWidget {
  final int index;
  final int total;
  final Question question;
  final String? answer;
  final String? lockedBy;
  final bool teamMode;
  final Future<void> Function(String) onSubmit;
  const AnswerCard({
    super.key,
    required this.index,
    required this.total,
    required this.question,
    required this.onSubmit,
    this.answer,
    this.lockedBy,
    this.teamMode = false,
  });

  @override
  State<AnswerCard> createState() => _AnswerCardState();
}

class _AnswerCardState extends State<AnswerCard> {
  List<Option> _options = const [];
  String _value = '';
  final _text = TextEditingController();
  final List<int> _order = [];
  final Map<String, int> _pairs = {};

  @override
  void initState() {
    super.initState();
    _value = widget.answer ?? '';
    _text.text = widget.answer ?? '';
    _load();
  }

  Future<void> _load() async {
    final options = await Db.options(widget.question.id);
    if (!mounted) return;
    setState(() {
      _options = options;
      _order
        ..clear()
        ..addAll(List.generate(options.length, (i) => i));
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Widget _body() {
    final q = widget.question;
    switch (q.type) {
      case 'mcq':
      case 'tf':
        final opts = q.type == 'tf' && _options.isEmpty
            ? [Option(0, q.id, 'T', 'True', true), Option(1, q.id, 'F', 'False', false)]
            : _options;
        return Column(
          children: [
            for (final o in opts)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OptionRow(
                  letter: o.label,
                  text: o.text,
                  selected: _value == o.label,
                  onTap: () => setState(() => _value = o.label),
                ),
              ),
          ],
        );
      case 'multi':
        final selected = _value.split(',').where((e) => e.isNotEmpty).toSet();
        return Column(
          children: [
            for (final o in _options)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OptionRow(
                  letter: o.label,
                  text: o.text,
                  selected: selected.contains(o.label),
                  multi: true,
                  onTap: () => setState(() {
                    if (selected.contains(o.label)) {
                      selected.remove(o.label);
                    } else {
                      selected.add(o.label);
                    }
                    final ordered = selected.toList()..sort();
                    _value = ordered.join(',');
                  }),
                ),
              ),
          ],
        );
      case 'ordering':
        return Column(
          children: [
            for (var i = 0; i < _order.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Text('${i + 1}.', style: const TextStyle(fontSize: 12, color: T.faint)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_options[_order[i]].text, style: const TextStyle(fontSize: 13, color: T.inkSoft))),
                    IconButton(
                      icon: const Icon(Icons.arrow_upward, size: 16),
                      onPressed: i == 0
                          ? null
                          : () => setState(() {
                                final v = _order.removeAt(i);
                                _order.insert(i - 1, v);
                              }),
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_downward, size: 16),
                      onPressed: i == _order.length - 1
                          ? null
                          : () => setState(() {
                                final v = _order.removeAt(i);
                                _order.insert(i + 1, v);
                              }),
                    ),
                  ],
                ),
              ),
          ],
        );
      case 'matching':
        return Column(
          children: [
            for (final o in _options)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(flex: 2, child: Text(o.text, style: const TextStyle(fontSize: 13, color: T.inkSoft))),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<int>(
                        initialValue: _pairs[o.label],
                        decoration: const InputDecoration(hintText: 'Match'),
                        items: [
                          for (var i = 0; i < _options.length; i++)
                            DropdownMenuItem(value: i + 1, child: Text('${i + 1}. ${_options[i].pair}', overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (v) => setState(() {
                          _pairs[o.label] = v ?? 0;
                          _value = _pairs.entries.map((e) => '${e.key}=${e.value}').join(',');
                        }),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      case 'numeric':
      case 'short':
        return TextField(
          controller: _text,
          keyboardType: q.type == 'numeric' ? TextInputType.number : TextInputType.text,
          decoration: const InputDecoration(hintText: 'Your answer'),
          onChanged: (v) => _value = v,
        );
      case 'essay':
        return TextField(
          controller: _text,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Write your answer'),
          onChanged: (v) => _value = v,
        );
      case 'image':
        return GestureDetector(
          onTapDown: (details) {
            final box = context.findRenderObject() as RenderBox?;
            if (box == null) return;
            final size = box.size;
            final x = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
            final y = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
            setState(() => _value = '${x.toStringAsFixed(3)},${y.toStringAsFixed(3)}');
          },
          child: Container(
            height: 220,
            decoration: BoxDecoration(color: const Color(0xFFF1F2F6), borderRadius: BorderRadius.circular(10)),
            child: Center(
              child: q.image.isEmpty
                  ? const Text('Image question', style: TextStyle(fontSize: 12.5, color: T.muted))
                  : (_value.isEmpty
                      ? const Text('Tap the correct point on the image', style: TextStyle(fontSize: 12.5, color: T.muted))
                      : Text('Point: $_value', style: const TextStyle(fontSize: 13, color: T.ink))),
            ),
          ),
        );
      default:
        return const Text('This question is answered with your teacher.', style: TextStyle(fontSize: 12.5, color: T.muted));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      headerPadding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
      title: 'Question ${widget.index} of ${widget.total}',
      subtitle: widget.teamMode ? 'Answer once for the team' : _instruction(q.type),
      trailing: Pill(questionTypesLabel(q.type), color: T.indigo, bg: T.indigoSoft),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: widget.total == 0 ? 0 : widget.index / widget.total,
              minHeight: 5,
              backgroundColor: const Color(0xFFEDEEF4),
              valueColor: const AlwaysStoppedAnimation<Color>(T.indigo),
            ),
          ),
          const SizedBox(height: 16),
          Text(q.stem, style: const TextStyle(fontSize: 15.5, height: 1.45, fontWeight: FontWeight.w600, color: T.ink)),
          if (q.image.isNotEmpty) ...[
            const SizedBox(height: 12),
            ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(q.image, height: 180, fit: BoxFit.contain)),
          ],
          const SizedBox(height: 16),
          IgnorePointer(
            ignoring: widget.lockedBy != null,
            child: Opacity(opacity: widget.lockedBy != null ? 0.75 : 1, child: _body()),
          ),
          const SizedBox(height: 10),
          if (widget.lockedBy != null)
            Row(
              children: [
                Pill('Team answer recorded', color: T.green, bg: T.greenSoft, icon: Icons.lock_outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Submitted by ${widget.lockedBy}', style: const TextStyle(fontSize: 11.5, color: T.muted), overflow: TextOverflow.ellipsis),
                ),
              ],
            )
          else
            Row(
              children: [
                if (widget.answer != null) const Pill('Saved', color: T.green, bg: T.greenSoft, icon: Icons.check),
                const Spacer(),
                FilledButton(
                  onPressed: _value.trim().isEmpty ? null : () => widget.onSubmit(_value),
                  child: Text(widget.teamMode ? 'Submit team answer' : (widget.answer == null ? 'Submit' : 'Update')),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The one line under the question number that tells a student what to do.
String _instruction(String type) => const {
      'mcq': 'Choose one answer',
      'multi': 'Choose every correct answer',
      'tf': 'True or false',
      'essay': 'Write your answer',
      'short': 'Type a short answer',
      'numeric': 'Enter a number',
      'ordering': 'Put them in the right order',
      'matching': 'Match each row',
      'image': 'Tap the correct point',
      'case': 'Read the case, then answer',
    }[type] ??
    type;

String questionTypesLabel(String type) => const {
      'mcq': 'MCQ',
      'multi': 'Multiple response',
      'tf': 'True / False',
      'essay': 'Essay',
      'short': 'Short answer',
      'numeric': 'Numeric',
      'ordering': 'Ordering',
      'matching': 'Matching',
      'image': 'Image',
      'case': 'Case',
    }[type] ??
    type;


/// One answer option, drawn the way a paper test is laid out: a letter chip and
/// the text in a bordered row that lights up when picked.
class OptionRow extends StatelessWidget {
  final String letter;
  final String text;
  final bool selected;
  final bool multi;
  final VoidCallback onTap;
  const OptionRow({super.key, required this.letter, required this.text, required this.selected, required this.onTap, this.multi = false});

  @override
  Widget build(BuildContext context) {
    final border = selected ? T.indigo : const Color(0xFFE3E5EE);
    return Material(
      color: selected ? T.indigoSoft : Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(border: Border.all(color: border, width: selected ? 1.6 : 1), borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? T.indigo : const Color(0xFFF1F2F6),
                  borderRadius: BorderRadius.circular(multi ? 6 : 13),
                ),
                child: Text(letter, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: selected ? Colors.white : T.muted)),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: TextStyle(fontSize: 13.5, height: 1.35, color: selected ? T.ink : T.inkSoft, fontWeight: selected ? FontWeight.w600 : FontWeight.w400))),
              if (selected) Icon(multi ? Icons.check_circle : Icons.radio_button_checked, size: 18, color: T.indigo),
            ],
          ),
        ),
      ),
    );
  }
}


/// The four points every peer rating is given on.
const peerCriteria = ['Contribution', 'Preparation', 'Communication', 'Reliability'];
