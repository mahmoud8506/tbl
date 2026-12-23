import 'package:flutter/material.dart';

import '../analysis.dart';
import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'widgets.dart';

/// The deeper view of one session, laid out as tabs per phase the way the LAMS
/// monitor is: the teacher opens it when they want the numbers behind the
/// runner, not while standing in the room.
class MonitorPage extends StatefulWidget {
  final int sessionId;
  final Course? course;
  const MonitorPage({super.key, required this.sessionId, this.course});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 5, vsync: this);
  bool _loading = true;
  String? _err;

  TblSession? _session;
  List<Question> _questions = const [];
  List<Student> _students = const [];
  List<Team> _teams = const [];
  Map<int, int> _teamOf = {};
  List<SessionStep> _steps = const [];
  Map<int, ItemStat> _items = {};
  /// student_id -> question_id -> is_correct
  Map<int, Map<int, int>> _irat = {};
  /// team_id -> question_id -> is_correct
  Map<int, Map<int, int>> _trat = {};
  Map<int, double> _peer = {};
  int? _openTeam;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await Db.q('SELECT * FROM sessions WHERE id = ?', [widget.sessionId]);
      if (rows.isEmpty) {
        setState(() {
          _loading = false;
          _err = 'That session no longer exists.';
        });
        return;
      }
      final session = TblSession.from(rows.first);
      final courseId = widget.course?.id ?? session.courseId;
      final questions = await Db.sessionQuestions(session.id);
      final students = await Db.courseStudents(courseId);
      final teams = await Db.teams(session.id);
      final teamOf = await Db.teamOfStudent(session.id);
      final steps = await Db.steps(session.id);
      final items = await itemAnalysis(session.id, questions, students);

      final irat = <int, Map<int, int>>{};
      for (final r in await Db.q(
          'SELECT student_id, question_id, is_correct FROM responses WHERE session_id = ? AND phase = ?', [session.id, 'irat'])) {
        irat.putIfAbsent(r['student_id'] as int, () => {})[r['question_id'] as int] = (r['is_correct'] as int?) ?? 0;
      }
      final trat = <int, Map<int, int>>{};
      for (final r in await Db.q(
          'SELECT team_id, question_id, is_correct FROM team_responses WHERE session_id = ? AND phase = ?', [session.id, 'trat'])) {
        trat.putIfAbsent(r['team_id'] as int, () => {})[r['question_id'] as int] = (r['is_correct'] as int?) ?? 0;
      }
      final peerRows = await Db.q('SELECT ratee_id, AVG(score) AS a FROM peer_ratings WHERE session_id = ? GROUP BY ratee_id', [session.id]);
      final peer = {for (final r in peerRows) (r['ratee_id'] as int): ((r['a'] as num?) ?? 0).toDouble()};

      if (!mounted) return;
      setState(() {
        _session = session;
        _questions = questions;
        _students = students;
        _teams = teams;
        _teamOf = teamOf;
        _steps = steps;
        _items = items;
        _irat = irat;
        _trat = trat;
        _peer = peer;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _err = '$e';
          _loading = false;
        });
      }
    }
  }

  // ---------------------------------------------------------------- numbers

  List<int> _members(int teamId) => _teamOf.entries.where((e) => e.value == teamId).map((e) => e.key).toList();

  /// Average over the members who have actually answered, so a team with two
  /// students who have not started yet is not dragged towards zero.
  double _teamIratAvg(int teamId) {
    final answered = _members(teamId).where((m) => _answeredCount(m) > 0).toList();
    if (answered.isEmpty) return 0;
    var sum = 0.0;
    for (final m in answered) {
      sum += _irat[m]?.values.fold<int>(0, (a, b) => a + b) ?? 0;
    }
    return sum / answered.length;
  }

  double _teamTrat(int teamId) => (_trat[teamId]?.values.fold<int>(0, (a, b) => a + b) ?? 0).toDouble();

  int _answeredCount(int studentId) => _irat[studentId]?.length ?? 0;

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(backgroundColor: T.canvas, body: LoadingPane());
    if (_err != null) {
      return Scaffold(
        backgroundColor: T.canvas,
        appBar: AppBar(backgroundColor: Colors.white, elevation: 0, title: const Text('Monitor')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AppCard(child: ErrorPane(_err!, onRetry: _load)),
          ),
        ),
      );
    }
    final wide = MediaQuery.of(context).size.width >= 980;
    return Scaffold(
      backgroundColor: T.canvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: T.ink), onPressed: () => Navigator.pop(context)),
        title: Text('Monitor · ${_session?.title ?? ''}', style: const TextStyle(color: T.ink, fontSize: 15, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(child: Pill('${_students.length} students · ${_teams.length} teams', color: T.indigo, bg: T.indigoSoft)),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: TabBar(
              controller: _tabs,
              isScrollable: true,
              labelColor: T.indigo,
              unselectedLabelColor: T.muted,
              indicatorColor: T.indigo,
              indicatorWeight: 2.5,
              labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              tabs: const [
                Tab(text: 'Teams'),
                Tab(text: 'iRAT'),
                Tab(text: 'tRAT'),
                Tab(text: 'Application'),
                Tab(text: 'Peer review'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _withRail(wide, _teamsTab()),
                _withRail(wide, _iratTab()),
                _withRail(wide, _tratTab()),
                _withRail(wide, _applicationTab()),
                _withRail(wide, _peerTab()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Content on the left, the team list on the right, the way their monitor is
  /// laid out. On a phone the rail drops away and the tabs carry the content.
  Widget _withRail(bool wide, Widget content) {
    if (!wide) return SingleChildScrollView(padding: const EdgeInsets.all(14), child: content);
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: SingleChildScrollView(child: content)),
          const SizedBox(width: 16),
          SizedBox(width: 280, child: SingleChildScrollView(child: _rail())),
        ],
      ),
    );
  }

  Widget _rail() {
    return AppCard(
      title: 'Teams',
      subtitle: '${_teams.length} in this session',
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: Column(
        children: [
          for (final t in _teams)
            InkWell(
              onTap: () => setState(() => _openTeam = _openTeam == t.id ? null : t.id),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    Avatar('${_members(t.id).length}', color: T.indigo, size: 26),
                    const SizedBox(width: 10),
                    Expanded(child: Text(t.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.ink), overflow: TextOverflow.ellipsis)),
                    Text(_teamTrat(t.id).toStringAsFixed(0), style: const TextStyle(fontSize: 12, color: T.muted)),
                  ],
                ),
              ),
            ),
          if (_teams.isEmpty) const Text('No teams yet', style: TextStyle(fontSize: 12, color: T.muted)),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------- tabs

  Widget _teamsTab() {
    final rows = <DataRow>[];
    for (final t in _teams) {
      final irat = _teamIratAvg(t.id);
      final trat = _teamTrat(t.id);
      final delta = irat == 0 ? 0.0 : (trat - irat) / irat * 100;
      final drop = trat < irat;
      rows.add(DataRow(cells: [
        DataCell(Text(t.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.ink))),
        DataCell(Text('${_members(t.id).length}', style: const TextStyle(fontSize: 12.5, color: T.muted))),
        DataCell(Text(irat.toStringAsFixed(2), style: const TextStyle(fontSize: 12.5))),
        DataCell(Text(trat.toStringAsFixed(2), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
        DataCell(Text(delta == 0 ? '—' : '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(0)}%',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: drop ? T.red : T.green))),
        DataCell(drop ? const Pill('review', color: T.red, bg: T.redSoft, small: true) : const Text('')),
      ]));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          title: 'iRAT against tRAT, per team',
          subtitle: 'The team score should be above the average individual score. A drop means the team did not talk it through.',
          child: _teams.isEmpty
              ? const EmptyState(icon: Icons.groups_2_outlined, title: 'No teams yet', text: 'Form teams from the session, then the numbers appear here.')
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingTextStyle: const TextStyle(fontSize: 11, letterSpacing: .4, fontWeight: FontWeight.w700, color: T.faint),
                    columns: const [
                      DataColumn(label: Text('TEAM')),
                      DataColumn(label: Text('MEMBERS')),
                      DataColumn(label: Text('iRAT AVG')),
                      DataColumn(label: Text('tRAT')),
                      DataColumn(label: Text('DELTA')),
                      DataColumn(label: Text('')),
                    ],
                    rows: rows,
                  ),
                ),
        ),
        const SizedBox(height: 14),
        if (_openTeam != null) _teamBreakdown(_openTeam!),
      ],
    );
  }

  Widget _teamBreakdown(int teamId) {
    final team = _teams.where((t) => t.id == teamId).firstOrNull;
    final members = _members(teamId);
    // Only the members who answered take part in the best and lowest marks;
    // a student who has not started is not the weakest in the team.
    final scores = <int, int>{};
    for (final m in members) {
      if (_answeredCount(m) > 0) scores[m] = _irat[m]!.values.fold<int>(0, (a, b) => a + b);
    }
    final best = scores.values.isEmpty ? 0 : scores.values.reduce((a, b) => a > b ? a : b);
    final worst = scores.values.isEmpty ? 0 : scores.values.reduce((a, b) => a < b ? a : b);
    return AppCard(
      title: 'Inside ${team?.name ?? 'the team'}',
      subtitle: 'Each member iRAT next to the team tRAT',
      trailing: TextButton(onPressed: () => setState(() => _openTeam = null), child: const Text('Close')),
      child: Column(
        children: [
          for (final m in members)
            Builder(builder: (context) {
              final st = _students.where((s) => s.id == m).firstOrNull;
              final answered = scores.containsKey(m);
              final score = scores[m] ?? 0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(st?.name ?? 'Student $m',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: answered ? T.ink : T.muted,
                            fontWeight: score == best && answered ? FontWeight.w700 : FontWeight.w400,
                          )),
                    ),
                    if (!answered)
                      const Pill('not started', color: T.muted, bg: Color(0xFFF1F2F6), small: true)
                    else ...[
                      if (score == best) const Pill('top', color: T.green, bg: T.greenSoft, small: true),
                      if (score == worst && best != worst) const Pill('lowest', color: T.amber, bg: T.amberSoft, small: true),
                    ],
                    const SizedBox(width: 8),
                    SizedBox(width: 40, child: Text(answered ? '$score' : '—', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                  ],
                ),
              );
            }),
          const Divider(height: 18),
          Row(
            children: [
              const Expanded(child: Text('Team tRAT', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.ink))),
              Text(_teamTrat(teamId).toStringAsFixed(0), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: T.indigo)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _iratTab() {
    final answered = _students.where((s) => _answeredCount(s.id) > 0).length;
    final notStarted = _students.length - answered;
    final complete = _students.where((s) => _questions.isNotEmpty && _answeredCount(s.id) >= _questions.length).length;
    final inProgress = answered - complete;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: StatCard(label: 'Not started', value: '$notStarted', icon: Icons.hourglass_empty, accent: T.muted, accentBg: const Color(0xFFF1F2F6))),
          const SizedBox(width: 10),
          Expanded(child: StatCard(label: 'In progress', value: '$inProgress', icon: Icons.pending_outlined, accent: T.amber, accentBg: T.amberSoft)),
          const SizedBox(width: 10),
          Expanded(child: StatCard(label: 'Completed', value: '$complete', icon: Icons.check_circle_outline, accent: T.green, accentBg: T.greenSoft)),
        ]),
        const SizedBox(height: 14),
        AppCard(
          title: 'Per question',
          subtitle: 'Difficulty, discrimination and what the students picked',
          child: _questions.isEmpty
              ? const EmptyState(icon: Icons.quiz_outlined, title: 'No questions', text: 'This session has no questions yet.')
              : Column(
                  children: [
                    for (var i = 0; i < _questions.length; i++)
                      Builder(builder: (context) {
                        final q = _questions[i];
                        final stat = _items[q.id];
                        return InkWell(
                          onTap: () => _questionReview(q),
                          child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 24, child: Text('${i + 1}.', style: const TextStyle(fontSize: 12, color: T.faint, fontWeight: FontWeight.w700))),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(q.stem, style: const TextStyle(fontSize: 12.5, color: T.ink), maxLines: 2, overflow: TextOverflow.ellipsis),
                                    if (stat != null)
                                      Text(pickedLine(stat), style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(width: 52, child: Text(stat == null ? '—' : '${(stat.difficulty * 100).toStringAsFixed(0)}%', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.indigo))),
                              SizedBox(width: 52, child: Text(stat == null ? '—' : stat.discrimination.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: T.muted))),
                              SizedBox(
                                width: 64,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: q.reviewFlag
                                      ? const Pill('flagged', color: T.amber, bg: T.amberSoft, small: true)
                                      : (stat?.review == true ? const Pill('review', color: T.amber, bg: T.amberSoft, small: true) : const SizedBox()),
                                ),
                              ),
                              const Icon(Icons.chevron_right, size: 16, color: T.faint),
                            ],
                          ),
                          ),
                        );
                      }),
                  ],
                ),
        ),
      ],
    );
  }

  /// One question as the teacher reviews it: the options with how many picked
  /// each, the key, the item-analysis numbers, and a flag that is remembered.
  Future<void> _questionReview(Question q) async {
    final opts = await Db.options(q.id);
    final stat = _items[q.id];
    var flagged = q.reviewFlag;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final answered = stat?.answered ?? 0;
          final key = (stat?.key ?? q.answer).toUpperCase();
          final keySet = key.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
          return AlertDialog(
            scrollable: true,
            title: Row(
              children: [
                Expanded(child: Text('Question ${_questions.indexWhere((x) => x.id == q.id) + 1} of ${_questions.length}')),
                if (flagged) const Pill('flagged', color: T.amber, bg: T.amberSoft, small: true),
              ],
            ),
            content: DialogBody(
              maxWidth: 560,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(q.stem, style: const TextStyle(fontSize: 13.5, color: T.ink, height: 1.4)),
                  const SizedBox(height: 12),
                  for (final o in opts)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: keySet.contains(o.label.toUpperCase()) ? T.greenSoft : const Color(0xFFF9FAFD),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: keySet.contains(o.label.toUpperCase()) ? const Color(0xFFBFE3D0) : T.borderSoft),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: T.border),
                            ),
                            child: Text(o.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: T.inkSoft)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(o.text, style: const TextStyle(fontSize: 12.5, color: T.inkSoft))),
                          if (keySet.contains(o.label.toUpperCase()))
                            const Padding(
                              padding: EdgeInsets.only(right: 8),
                              child: Text('correct', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: T.green)),
                            ),
                          Text(
                            '${stat?.picked[o.label] ?? 0}',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: T.ink),
                          ),
                          SizedBox(
                            width: 46,
                            child: Text(
                              answered == 0 ? '' : '${(((stat?.picked[o.label] ?? 0) / answered) * 100).toStringAsFixed(0)}%',
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 11.5, color: T.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (opts.isEmpty)
                    Text('This question is answered in writing: "${q.answer}".', style: const TextStyle(fontSize: 12.5, color: T.muted)),
                  const SizedBox(height: 6),
                  const Divider(height: 20),
                  Row(
                    children: [
                      Expanded(child: _num('Answered', '$answered')),
                      Expanded(child: _num('Difficulty', stat == null ? '—' : '${(stat.difficulty * 100).toStringAsFixed(0)}%')),
                      Expanded(child: _num('Discrimination', stat == null ? '—' : stat.discrimination.toStringAsFixed(2))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    stat == null
                        ? 'No iRAT answers for this question yet, so there is nothing to analyse.'
                        : stat.review
                            ? 'This question is worth a look: ${stat.difficulty < 0.3 ? 'too few got it right' : stat.difficulty > 0.95 ? 'almost everyone got it right' : 'it does not separate the strong from the weak'}.'
                            : 'This question behaved well in the iRAT.',
                    style: const TextStyle(fontSize: 11.5, color: T.muted),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () async {
                  final next = flagged ? 0 : 1;
                  await Db.update('questions', {'review_flag': next}, where: 'id = ?', whereArgs: [q.id]);
                  setLocal(() => flagged = next == 1);
                  await _load();
                },
                icon: Icon(flagged ? Icons.flag : Icons.outlined_flag, size: 16),
                label: Text(flagged ? 'Remove flag' : 'Flag for review'),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
      ),
    );
  }

  Widget _num(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: const TextStyle(fontSize: 10, letterSpacing: .4, fontWeight: FontWeight.w700, color: T.faint)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T.ink)),
        ],
      );

  /// The grid their monitor is built around: every team against every question.
  Widget _grid(String title, String subtitle, Map<int, Map<int, int>> data, {bool showTotal = true}) {
    if (_teams.isEmpty || _questions.isEmpty) {
      return AppCard(
        title: title,
        subtitle: subtitle,
        child: const EmptyState(icon: Icons.grid_on_outlined, title: 'Nothing to show yet', text: 'This needs teams and questions in the session.'),
      );
    }
    return AppCard(
      title: title,
      subtitle: subtitle,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const FixedColumnWidth(34),
          border: TableBorder.all(color: const Color(0xFFEDEEF4), width: 1),
          columnWidths: {0: const FixedColumnWidth(110)},
          children: [
            TableRow(
              decoration: const BoxDecoration(color: Color(0xFFF8F9FC)),
              children: [
                const Padding(padding: EdgeInsets.all(6), child: Text('TEAM', style: TextStyle(fontSize: 10, letterSpacing: .4, fontWeight: FontWeight.w700, color: T.faint))),
                for (var i = 0; i < _questions.length; i++)
                  InkWell(
                    onTap: () => _questionReview(_questions[i]),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text('Q${i + 1}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: T.indigo)),
                    ),
                  ),
                if (showTotal)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Σ', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: T.faint))),
              ],
            ),
            for (final t in _teams)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(t.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.ink), overflow: TextOverflow.ellipsis),
                  ),
                  for (final q in _questions)
                    Builder(builder: (context) {
                      final v = data[t.id]?[q.id];
                      return Container(
                        height: 30,
                        alignment: Alignment.center,
                        color: v == null ? null : (v == 1 ? T.greenSoft : T.redSoft),
                        child: Text(v == null ? '·' : (v == 1 ? '✓' : '✗'),
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: v == null ? T.faint : (v == 1 ? T.green : T.red))),
                      );
                    }),
                  if (showTotal)
                    Container(
                      height: 30,
                      alignment: Alignment.center,
                      child: Text('${data[t.id]?.values.fold<int>(0, (a, b) => a + b) ?? 0}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: T.indigo)),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _tratTab() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _grid('Teams by question', 'What each team answered, question by question', _trat),
        ],
      );

  Widget _applicationTab() {
    final appQuestions = _steps.where((s) => s.kind == 'application').toList();
    return AppCard(
      title: 'Application',
      subtitle: appQuestions.isEmpty ? 'No application step in this session' : '${appQuestions.length} application step${appQuestions.length == 1 ? '' : 's'}',
      child: appQuestions.isEmpty
          ? const EmptyState(icon: Icons.lightbulb_outline, title: 'No application step', text: 'Add an application step to the session and the team answers show here.')
          : _grid('Team answers', 'Each team’s answer to the application question', _trat),
    );
  }

  Widget _peerTab() {
    final sorted = [..._students]..sort((a, b) => (_peer[a.id] ?? 0).compareTo(_peer[b.id] ?? 0));
    return AppCard(
      title: 'Peer review',
      subtitle: 'Lowest first; anyone under 3 is flagged for review',
      child: sorted.isEmpty
          ? const EmptyState(icon: Icons.star_border, title: 'No students', text: 'Peer ratings appear after the peer step.')
          : Column(
              children: [
                for (final st in sorted)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(child: Text(st.name, style: const TextStyle(fontSize: 12.5, color: T.ink))),
                        Text(_teams.where((t) => t.id == _teamOf[st.id]).map((t) => t.name).firstOrNull ?? '—',
                            style: const TextStyle(fontSize: 11.5, color: T.muted)),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 44,
                          child: Text((_peer[st.id] ?? 0).toStringAsFixed(1), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        ),
                        SizedBox(
                          width: 64,
                          child: (_peer[st.id] ?? 0) > 0 && (_peer[st.id] ?? 0) < 3
                              ? const Align(alignment: Alignment.centerRight, child: Pill('review', color: T.red, bg: T.redSoft, small: true))
                              : const SizedBox(),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
