import 'dart:async';

import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'session_start.dart';
import 'widgets.dart';

class SessionsPage extends StatefulWidget {
  final Course? course;
  const SessionsPage({super.key, this.course});

  @override
  State<SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends State<SessionsPage> {
  List<TblSession> _sessions = const [];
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
      if (!mounted) return;
      setState(() {
        _sessions = list;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  Future<void> _newSession() async {
    final title = TextEditingController();
    final code = TextEditingController(text: (widget.course?.code ?? 'TBL').replaceAll(' ', '').toUpperCase());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New session'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: title, decoration: field('Session title')),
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
    );
    if (ok != true || widget.course == null) return;
    final c = widget.course!;
    final id = await Db.insert('sessions', {
      'course_id': c.id,
      'title': title.text.trim().isEmpty ? 'TBL session' : title.text.trim(),
      'session_date': Db.today(),
      'status': 'planned',
      'attendance_code': code.text.trim().isEmpty ? 'TBL' : code.text.trim().toUpperCase(),
      'current_step': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    final steps = <List<Object>>[
      ['irat', 'iRAT — individual readiness', 10],
      ['trat', 'tRAT — team readiness', 20],
      ['clarify', 'Clarification', 10],
      ['application', 'Application exercise', 25],
      ['peer', 'Peer evaluation', 5],
      ['wrap', 'Wrap-up & report', 5],
    ];
    for (var i = 0; i < steps.length; i++) {
      await Db.insert('session_steps', {
        'session_id': id,
        'kind': steps[i][0],
        'title': steps[i][1],
        'position': i,
        'duration_min': steps[i][2],
      });
    }
    final questions = await Db.questions(courseId: c.id);
    for (var i = 0; i < questions.length; i++) {
      await Db.insert('session_questions', {'session_id': id, 'question_id': questions[i].id, 'position': i, 'phase': 'irat'});
    }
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
                  child: Row(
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
                            Text('${s.date} · code ${s.code}', style: const TextStyle(fontSize: 11.5, color: T.muted)),
                          ],
                        ),
                      ),
                      Pill.status(s.status),
                      const SizedBox(width: 10),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: T.indigoSoft, foregroundColor: T.indigo),
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionStartPage(sessionId: s.id))).then((_) => _load()),
                        child: const Text('Open'),
                      ),
                    ],
                  ),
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
  DateTime? _startedAt;
  int _elapsedBefore = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_running) _tick.value++;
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
      if (!mounted) return;
      setState(() {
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
                LayoutBuilder(builder: (context, cons) {
                  final wide = cons.maxWidth > 820;
                  final timer = AppCard(
                    title: step?.title ?? 'No steps',
                    subtitle: step == null ? '' : 'Step ${(_session?.currentStep ?? 0) + 1} of ${_steps.length} · ${step.durationMin} minutes',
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
                const SizedBox(height: 16),
                AppCard(
                  title: 'Steps',
                  subtitle: 'Tap a step to jump to it',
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
                                Text('${_steps[i].durationMin} min', style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                if (_steps[i].endedAt != null) ...[
                                  const SizedBox(width: 8),
                                  const Icon(Icons.check_circle, size: 16, color: T.green),
                                ],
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
