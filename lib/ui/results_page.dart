import 'package:flutter/material.dart';

import '../analysis.dart';
import '../db.dart';
import '../models.dart';
import '../save_file.dart';
import '../pptx.dart';
import '../theme.dart';
import '../xlsx.dart';
import 'widgets.dart';

class ResultsPage extends StatefulWidget {
  final Course? course;
  const ResultsPage({super.key, this.course});

  @override
  State<ResultsPage> createState() => _ResultsPageState();
}

class _ResultsPageState extends State<ResultsPage> {
  List<TblSession> _sessions = const [];
  TblSession? _session;
  List<Question> _questions = const [];
  List<Student> _students = const [];
  List<Team> _teams = const [];
  Map<int, int> _teamOf = {};
  Map<int, double> _irat = {};
  Map<int, double> _trat = {};
  Map<int, double> _peer = {};
  Map<int, double> _questionIrat = {};
  Map<int, double> _questionTrat = {};
  Map<int, ItemStat> _items = {};
  List<Map<String, Object?>> _reports = const [];
  bool _peerApproved = false;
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
      final sessions = await Db.sessions(courseId: c.id);
      final session = _session ?? (sessions.isEmpty ? null : sessions.first);
      if (session == null) {
        setState(() {
          _sessions = sessions;
          _loading = false;
        });
        return;
      }
      final questions = await Db.sessionQuestions(session.id);
      final students = await Db.courseStudents(c.id);
      final teams = await Db.teams(session.id);
      final teamOf = await Db.teamOfStudent(session.id);
      final iratRows = await Db.q(
        'SELECT student_id, SUM(score) AS s FROM responses WHERE session_id = ? AND phase = ? GROUP BY student_id',
        [session.id, 'irat'],
      );
      final irat = {for (final r in iratRows) (r['student_id'] as int): ((r['s'] as num?) ?? 0).toDouble()};
      final tratRows = await Db.q(
        'SELECT team_id, SUM(score) AS s FROM team_responses WHERE session_id = ? AND phase = ? GROUP BY team_id',
        [session.id, 'trat'],
      );
      final trat = {for (final r in tratRows) (r['team_id'] as int): ((r['s'] as num?) ?? 0).toDouble()};
      final peerRows = await Db.q(
        'SELECT ratee_id, AVG(score) AS a FROM peer_ratings WHERE session_id = ? GROUP BY ratee_id',
        [session.id],
      );
      final peer = {for (final r in peerRows) (r['ratee_id'] as int): ((r['a'] as num?) ?? 0).toDouble()};
      final qiRows = await Db.q(
        'SELECT question_id, AVG(score) AS a FROM responses WHERE session_id = ? AND phase = ? GROUP BY question_id',
        [session.id, 'irat'],
      );
      final qtRows = await Db.q(
        'SELECT question_id, AVG(score) AS a FROM team_responses WHERE session_id = ? AND phase = ? GROUP BY question_id',
        [session.id, 'trat'],
      );
      final items = await itemAnalysis(session.id, questions, students);
      final approvedRow = await Db.q('SELECT peer_approved FROM sessions WHERE id = ?', [session.id]);
      final peerApproved = approvedRow.isNotEmpty && ((approvedRow.first['peer_approved'] as String?) ?? '').isNotEmpty;
      final reports = await Db.q('SELECT kind, name, created_at FROM session_reports WHERE session_id = ? ORDER BY created_at DESC, id DESC', [session.id]);
      if (!mounted) return;
      setState(() {
        _items = items;
        _reports = reports;
        _peerApproved = peerApproved;
        _sessions = sessions;
        _session = session;
        _questions = questions;
        _students = students;
        _teams = teams;
        _teamOf = teamOf;
        _irat = irat;
        _trat = trat;
        _peer = peer;
        _questionIrat = {for (final r in qiRows) (r['question_id'] as int): ((r['a'] as num?) ?? 0).toDouble()};
        _questionTrat = {for (final r in qtRows) (r['question_id'] as int): ((r['a'] as num?) ?? 0).toDouble()};
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  double get _avgIrat {
    final values = _irat.values.toList();
    if (values.isEmpty) return 0;
    return values.reduce((a, b) => a + b) / values.length;
  }

  double get _avgTrat {
    final values = _trat.values.toList();
    if (values.isEmpty) return 0;
    return values.reduce((a, b) => a + b) / values.length;
  }

  Future<void> _export() async {
    final s = _session;
    if (s == null) return;
    final studentRows = <List<Object?>>[
      ['Student', 'Number', 'Team', 'iRAT score', 'Team tRAT score', 'Peer rating'],
      for (final st in _students)
        [
          st.name,
          st.number,
          _teams.where((t) => t.id == _teamOf[st.id]).map((t) => t.name).firstOrNull ?? '',
          (_irat[st.id] ?? 0).toStringAsFixed(2),
          (_trat[_teamOf[st.id]] ?? 0).toStringAsFixed(2),
          (_peer[st.id] ?? 0).toStringAsFixed(2),
        ],
    ];
    final questionRows = <List<Object?>>[
      ['Question', 'Type', 'iRAT % correct', 'tRAT % correct', 'Difficulty %', 'Discrimination', 'Picked (correct marked *)', 'Review'],
      for (final q in _questions)
        [
          q.stem,
          q.type,
          ((_questionIrat[q.id] ?? 0) * 100).toStringAsFixed(0),
          ((_questionTrat[q.id] ?? 0) * 100).toStringAsFixed(0),
          _items[q.id] == null ? '' : (_items[q.id]!.difficulty * 100).toStringAsFixed(0),
          _items[q.id] == null ? '' : _items[q.id]!.discrimination.toStringAsFixed(2),
          _items[q.id] == null ? '' : pickedLine(_items[q.id]!),
          _items[q.id]?.review == true ? 'review' : '',
        ],
    ];
    final teamRows = <List<Object?>>[
      ['Team', 'Members', 'tRAT score'],
      for (final t in _teams) [t.name, '${_teamOf.values.where((e) => e == t.id).length}', (_trat[t.id] ?? 0).toStringAsFixed(2)],
    ];
    // Every answer with the moment it was submitted, so the timing can be
    // analysed outside the app.
    final answerRows = await Db.q(
      'SELECT r.student_id, r.question_id, r.answer, r.is_correct, r.submitted_at '
      'FROM responses r WHERE r.session_id = ? AND r.phase = ? ORDER BY r.student_id, r.question_id',
      [s.id, 'irat'],
    );
    final answerSheet = <List<Object?>>[
      ['Student', 'Number', 'Question', 'Question text', 'Answer', 'Correct', 'Submitted at'],
      for (final r in answerRows)
        [
          _students.where((st) => st.id == r['student_id']).map((st) => st.name).firstOrNull ?? '${r['student_id']}',
          _students.where((st) => st.id == r['student_id']).map((st) => st.number).firstOrNull ?? '',
          'Q${_questions.indexWhere((q) => q.id == r['question_id']) + 1}',
          _questions.where((q) => q.id == r['question_id']).map((q) => q.stem.replaceAll('\n', ' ')).firstOrNull ?? '',
          (r['answer'] as String?) ?? '',
          ((r['is_correct'] as int?) ?? 0) == 1 ? 'yes' : 'no',
          (r['submitted_at'] as String?) ?? '',
        ],
    ];
    final teamAnswerRows = await Db.q(
      'SELECT team_id, question_id, answer, is_correct, submitted_at FROM team_responses WHERE session_id = ? AND phase = ? ORDER BY team_id, question_id',
      [s.id, 'trat'],
    );
    final teamAnswerSheet = <List<Object?>>[
      ['Team', 'Question', 'Question text', 'Answer', 'Correct', 'Submitted at'],
      for (final r in teamAnswerRows)
        [
          _teams.where((t) => t.id == r['team_id']).map((t) => t.name).firstOrNull ?? '${r['team_id']}',
          'Q${_questions.indexWhere((q) => q.id == r['question_id']) + 1}',
          _questions.where((q) => q.id == r['question_id']).map((q) => q.stem.replaceAll('\n', ' ')).firstOrNull ?? '',
          (r['answer'] as String?) ?? '',
          ((r['is_correct'] as int?) ?? 0) == 1 ? 'yes' : 'no',
          (r['submitted_at'] as String?) ?? '',
        ],
    ];
    final bytes = buildXlsx([
      XlsxSheet('Students', studentRows),
      XlsxSheet('Questions', questionRows),
      XlsxSheet('Teams', teamRows),
      XlsxSheet('Answers', answerSheet),
      XlsxSheet('Team answers', teamAnswerSheet),
    ]);
    final where = await saveBytes('TBL-session-${s.date}.xlsx', bytes);
    await Db.exec('INSERT INTO session_reports(session_id, kind, name, created_at) VALUES(?,?,?,?)',
        [s.id, 'excel', 'TBL-session-${s.date}.xlsx', DateTime.now().toIso8601String()]);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Session report saved to $where')));
  }

  /// The session report as a slide deck: team ranking, the questions every
  /// team missed, per-student marks, and the peer results.
  Future<void> _exportDeck() async {
    final s = _session;
    if (s == null) return;

    // teams, best first
    final ranked = [..._teams]..sort((a, b) => (_trat[b.id] ?? 0).compareTo(_trat[a.id] ?? 0));
    final teamRows = <List<String>>[
      for (var i = 0; i < ranked.length; i++)
        [
          '${i + 1}',
          ranked[i].name,
          '${_teamOf.values.where((e) => e == ranked[i].id).length}',
          (_trat[ranked[i].id] ?? 0).toStringAsFixed(2),
        ],
    ];

    // questions that every team got wrong (or nobody answered correctly)
    final missed = <List<String>>[];
    for (var i = 0; i < _questions.length; i++) {
      final q = _questions[i];
      final pct = (_questionTrat[q.id] ?? 0) * 100;
      if (pct <= 0.01) {
        missed.add(['${i + 1}', q.stem.replaceAll('\n', ' '), '${pct.toStringAsFixed(0)}%']);
      }
    }

    // per-student marks
    final studentRows = <List<String>>[
      for (final st in _students)
        [
          st.name,
          st.number,
          (_irat[st.id] ?? 0).toStringAsFixed(2),
          (_trat[_teamOf[st.id]] ?? 0).toStringAsFixed(2),
          (_peer[st.id] ?? 0).toStringAsFixed(2),
        ],
    ];

    // peer results, lowest first so the ones to talk to are on top
    final peerList = [..._students]..sort((a, b) => (_peer[a.id] ?? 0).compareTo(_peer[b.id] ?? 0));
    final peerRows = <List<String>>[
      for (final st in peerList)
        [
          st.name,
          _teams.where((t) => t.id == _teamOf[st.id]).map((t) => t.name).firstOrNull ?? '',
          (_peer[st.id] ?? 0).toStringAsFixed(2),
          (_peer[st.id] ?? 0) > 0 && (_peer[st.id] ?? 0) < 3 ? 'review' : '',
        ],
    ];

    final itemRows = <List<String>>[
      for (var i = 0; i < _questions.length; i++)
        if (_items[_questions[i].id] != null)
          [
            '${i + 1}',
            _questions[i].stem.replaceAll('\n', ' '),
            '${(_items[_questions[i].id]!.difficulty * 100).toStringAsFixed(0)}%',
            _items[_questions[i].id]!.discrimination.toStringAsFixed(2),
            _items[_questions[i].id]!.key,
            pickedLine(_items[_questions[i].id]!) + (_items[_questions[i].id]!.review ? '   review' : ''),
          ],
    ];

    final bytes = buildReportDeck(
      title: 'Session report',
      subtitle: '${widget.course?.code ?? ''} · ${s.title}'.trim(),
      date: s.date,
      tables: [
        DeckTable(
          title: 'Team ranking',
          note: 'By tRAT score, highest first',
          head: const ['#', 'Team', 'Members', 'tRAT'],
          right: const [true, false, true, true],
          weights: const [1, 5, 2, 2],
          rows: teamRows,
        ),
        DeckTable(
          title: 'Questions every team missed',
          note: missed.length > 1 ? 'These are the ones to discuss in the clarification step' : 'No question was missed by every team',
          head: const ['Q', 'Question', 'Teams correct'],
          right: const [true, false, true],
          weights: const [1, 9, 2],
          rows: missed,
        ),
        DeckTable(
          title: 'Item analysis',
          note: 'Difficulty is the share who got it right; discrimination compares the top third of iRAT scores with the bottom third',
          head: const ['Q', 'Question', 'Diff.', 'Disc.', 'Key', 'Picked'],
          right: const [true, false, true, true, false, false],
          weights: const [1, 9, 2, 2, 2, 6],
          rows: itemRows,
        ),
        DeckTable(
          title: 'Per-student marks',
          note: 'iRAT is individual, tRAT is the team score, Peer is the average rating',
          head: const ['Student', 'ID', 'iRAT', 'tRAT', 'Peer'],
          right: const [false, false, true, true, true],
          weights: const [5, 3, 2, 2, 2],
          rows: studentRows,
        ),
        DeckTable(
          title: 'Peer evaluation',
          note: 'Lowest first; anyone under 3 is flagged for review',
          head: const ['Student', 'Team', 'Peer average', 'Flag'],
          right: const [false, false, true, false],
          weights: const [5, 3, 2, 2],
          rows: peerRows,
        ),
      ],
    );
    final where = await saveBytes('TBL-report-${s.date}.pptx', bytes,
        mime: 'application/vnd.openxmlformats-officedocument.presentationml.presentation');
    await Db.exec('INSERT INTO session_reports(session_id, kind, name, created_at) VALUES(?,?,?,?)',
        [s.id, 'report', 'TBL-report-${s.date}.pptx', DateTime.now().toIso8601String()]);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Report deck saved to $where')));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    if (widget.course == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PageHeader(title: 'Results'),
        AppCard(child: EmptyState(icon: Icons.insights_outlined, title: 'No course selected', text: 'Create a course first.')),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Results',
          subtitle: _session == null ? 'No session yet' : _session!.title,
          actions: [
            OutlinedButton.icon(onPressed: _export, icon: const Icon(Icons.download_outlined, size: 17), label: const Text('Session Excel')),
            const SizedBox(width: 8),
            OutlinedButton.icon(onPressed: _exportDeck, icon: const Icon(Icons.slideshow_outlined, size: 17), label: const Text('Report PPTX')),
          ],
        ),
        if (_sessions.isNotEmpty)
          AppCard(
            padding: const EdgeInsets.all(14),
            child: DropdownButtonFormField<int>(
              initialValue: _session?.id,
              decoration: field('Session'),
              items: [for (final s in _sessions) DropdownMenuItem(value: s.id, child: Text(s.title, overflow: TextOverflow.ellipsis))],
              onChanged: (v) async {
                setState(() {
                  _session = _sessions.firstWhere((e) => e.id == v);
                  _loading = true;
                });
                await _load();
              },
            ),
          ),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, cons) {
          final cards = [
            StatCard(label: 'Students answered (iRAT)', value: '${_irat.length}', icon: Icons.person_outline),
            StatCard(label: 'Average iRAT', value: _avgIrat.toStringAsFixed(1), icon: Icons.insights_outlined, accent: T.teal, accentBg: T.tealSoft),
            StatCard(label: 'Average tRAT', value: _avgTrat.toStringAsFixed(1), icon: Icons.groups_2_outlined, accent: T.amber, accentBg: T.amberSoft),
            StatCard(label: 'Teams', value: '${_teams.length}', icon: Icons.diversity_3_outlined, accent: const Color(0xFFDB2777), accentBg: const Color(0xFFFCE8F3)),
          ];
          final perRow = cons.maxWidth > 1000 ? 4 : (cons.maxWidth > 620 ? 2 : 1);
          final rows = <Widget>[];
          for (var i = 0; i < cards.length; i += perRow) {
            final slice = cards.sublist(i, (i + perRow).clamp(0, cards.length));
            rows.add(Row(children: [
              for (var j = 0; j < slice.length; j++) ...[
                Expanded(child: slice[j]),
                if (j != slice.length - 1) const SizedBox(width: 14),
              ],
            ]));
            if (i + perRow < cards.length) rows.add(const SizedBox(height: 14));
          }
          return Column(children: rows);
        }),
        const SizedBox(height: 16),
        if (!_peerApproved)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              decoration: BoxDecoration(color: T.amberSoft, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  const Icon(Icons.lock_outline, size: 18, color: T.amber),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Peer ratings are hidden until you approve them. Students have rated each other on four points; approving shows the averages.',
                      style: TextStyle(fontSize: 12, color: T.inkSoft),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: T.amber, foregroundColor: Colors.white),
                    onPressed: () async {
                      await Db.exec('UPDATE sessions SET peer_approved = ? WHERE id = ?',
                          [DateTime.now().toIso8601String(), _session!.id]);
                      await _load();
                    },
                    child: const Text('Approve and show'),
                  ),
                ],
              ),
            ),
          ),
        AppCard(
          title: 'iRAT against tRAT',
          subtitle: 'Individual score next to the team score for the same questions',
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
          child: Column(
            children: [
              for (final st in _students)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                  child: Row(
                    children: [
                      Avatar(st.initials, color: st.gender == 'F' ? const Color(0xFFDB2777) : T.indigo, size: 30),
                      const SizedBox(width: 10),
                      Expanded(child: Text(st.name, style: const TextStyle(fontSize: 12.8, color: T.inkSoft))),
                      SizedBox(
                        width: 80,
                        child: Text(
                          _teams.where((t) => t.id == _teamOf[st.id]).map((t) => t.name).firstOrNull ?? '—',
                          style: const TextStyle(fontSize: 11.5, color: T.muted),
                        ),
                      ),
                      _Score(value: _irat[st.id] ?? 0, total: _questions.length.toDouble()),
                      const SizedBox(width: 10),
                      _Score(value: _trat[_teamOf[st.id]] ?? 0, total: _questions.length.toDouble(), color: T.teal),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 66,
                        child: Text(
                          !_peerApproved || (_peer[st.id] ?? 0) == 0
                              ? '—'
                              : '${(_peer[st.id] ?? 0).toStringAsFixed(1)} / 5',
                          style: const TextStyle(fontSize: 11.5, color: T.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_students.isEmpty) const EmptyState(icon: Icons.insights_outlined, title: 'No students', text: 'Add students to the course first.'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          title: 'Question breakdown',
          subtitle: 'Percent of students who answered correctly',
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
                      Expanded(child: Text(_questions[i].stem, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: T.inkSoft))),
                      const SizedBox(width: 8),
                      SizedBox(width: 60, child: Text('${((_questionIrat[_questions[i].id] ?? 0) * 100).toStringAsFixed(0)}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: T.indigo))),
                      SizedBox(width: 60, child: Text('${((_questionTrat[_questions[i].id] ?? 0) * 100).toStringAsFixed(0)}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: T.teal))),
                    ],
                  ),
                ),
              if (_questions.isEmpty) const Text('No questions in this session.', style: TextStyle(fontSize: 12.5, color: T.muted)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          title: 'Reports',
          subtitle: _reports.isEmpty
              ? 'Every report you generate for this session is listed here'
              : '${_reports.length} generated · regenerate one at any time from the current data',
          child: _reports.isEmpty
              ? const EmptyState(
                  icon: Icons.folder_open_outlined,
                  title: 'No reports yet',
                  text: 'Use Session Excel or Report PPTX above; each one is recorded here.',
                )
              : Column(
                  children: [
                    for (final r in _reports)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Icon((r['kind'] as String?) == 'report' ? Icons.slideshow_outlined : Icons.grid_on_outlined,
                                size: 16, color: T.indigo),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text((r['name'] as String?) ?? '', style: const TextStyle(fontSize: 12.5, color: T.ink, fontWeight: FontWeight.w600)),
                                  Text(_when((r['created_at'] as String?) ?? ''),
                                      style: const TextStyle(fontSize: 11, color: T.muted)),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: (r['kind'] as String?) == 'report' ? _exportDeck : _export,
                              child: const Text('Regenerate'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  /// "23 Dec 2026, 1:04 AM" from the stored ISO time, without a package.
  String _when(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return iso;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final ampm = d.hour < 12 ? 'AM' : 'PM';
    return '${d.day} ${months[d.month - 1]} ${d.year}, $h:${d.minute.toString().padLeft(2, '0')} $ampm';
  }
}

class _Score extends StatelessWidget {
  final double value;
  final double total;
  final Color color;
  const _Score({required this.value, required this.total, this.color = T.indigo});

  @override
  Widget build(BuildContext context) {
    final pct = total <= 0 ? 0.0 : (value / total).clamp(0.0, 1.0);
    return SizedBox(
      width: 92,
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: pct, minHeight: 6, backgroundColor: const Color(0xFFF1F2F6), color: color),
            ),
          ),
          const SizedBox(width: 6),
          Text('${value.toStringAsFixed(0)}/${total.toStringAsFixed(0)}', style: const TextStyle(fontSize: 10.5, color: T.muted)),
        ],
      ),
    );
  }
}
