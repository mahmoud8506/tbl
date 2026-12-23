import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../analysis.dart';
import '../db.dart';
import '../pdf.dart';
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
  /// One row per session of the course: average iRAT, average tRAT and the gain.
  List<Map<String, Object?>> _comparison = const [];
  /// Students who missed an iRAT or whose average is low.
  List<Map<String, Object?>> _warnings = const [];
  /// How the final mark is weighted. The teacher sets these once.
  double _wIrat = 40;
  double _wTrat = 40;
  double _wPeer = 20;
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
      final w = await Db.meta('mark_weights');
      final parts = (w ?? '').split(',');
      final wI = parts.length == 3 ? double.tryParse(parts[0]) : null;
      final wT = parts.length == 3 ? double.tryParse(parts[1]) : null;
      final wP = parts.length == 3 ? double.tryParse(parts[2]) : null;

      // Every session of the course, so the teacher sees the trend rather than
      // one session in isolation.
      final comparison = <Map<String, Object?>>[];
      for (final sess in sessions) {
        final i = await Db.q(
          'SELECT AVG(s) AS a FROM (SELECT student_id, SUM(score) AS s FROM responses WHERE session_id = ? AND phase = ? GROUP BY student_id)',
          [sess.id, 'irat'],
        );
        final t = await Db.q(
          'SELECT AVG(s) AS a FROM (SELECT team_id, SUM(score) AS s FROM team_responses WHERE session_id = ? AND phase = ? GROUP BY team_id)',
          [sess.id, 'trat'],
        );
        comparison.add({
          'id': sess.id,
          'title': sess.title,
          'date': sess.date,
          'irat': (i.isEmpty ? null : (i.first['a'] as num?)?.toDouble()),
          'trat': (t.isEmpty ? null : (t.first['a'] as num?)?.toDouble()),
        });
      }

      // Early warning: a missed iRAT, or an average below half the questions.
      final warnings = <Map<String, Object?>>[];
      final questionCount = questions.isEmpty ? 1 : questions.length;
      for (final st in students) {
        final rows = await Db.q(
          'SELECT session_id, SUM(score) AS s FROM responses WHERE phase = ? AND student_id = ? GROUP BY session_id',
          ['irat', st.id],
        );
        final missed = sessions.length - rows.length;
        final scores = rows.map((r) => ((r['s'] as num?) ?? 0).toDouble()).toList();
        final pct = scores.isEmpty ? 0.0 : (scores.reduce((a, b) => a + b) / scores.length) / questionCount * 100;
        if (missed > 0 || (scores.isNotEmpty && pct < 50)) {
          warnings.add({
            'name': st.name,
            'number': st.number,
            'missed': missed,
            'pct': scores.isEmpty ? null : pct,
          });
        }
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _reports = reports;
        _comparison = comparison;
        _warnings = warnings;
        _wIrat = wI ?? 40;
        _wTrat = wT ?? 40;
        _wPeer = wP ?? 20;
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

  /// The final mark: iRAT, tRAT and peer average, each turned into a
  /// percentage of its own maximum and then weighted the way the teacher set.
  double _finalMark(Student st) {
    final qCount = _questions.isEmpty ? 1 : _questions.length;
    final irat = (_irat[st.id] ?? 0) / qCount * 100;
    final trat = (_trat[_teamOf[st.id]] ?? 0) / qCount * 100;
    final peer = (_peer[st.id] ?? 0) / 5 * 100;
    final total = _wIrat + _wTrat + _wPeer;
    if (total <= 0) return 0;
    return (irat * _wIrat + trat * _wTrat + peer * _wPeer) / total;
  }

  String get _weightsLabel =>
      'iRAT ${_wIrat.toStringAsFixed(0)}% · tRAT ${_wTrat.toStringAsFixed(0)}% · Peer ${_wPeer.toStringAsFixed(0)}%';

  Future<void> _editWeights() async {
    final a = TextEditingController(text: _wIrat.toStringAsFixed(0));
    final b = TextEditingController(text: _wTrat.toStringAsFixed(0));
    final c = TextEditingController(text: _wPeer.toStringAsFixed(0));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Marks weights'),
        content: DialogBody(
          maxWidth: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('How much each part counts towards the final mark. They do not have to add up to 100; they are used as proportions.',
                  style: TextStyle(fontSize: 12, color: T.muted)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextField(controller: a, keyboardType: TextInputType.number, decoration: field('iRAT %'))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: b, keyboardType: TextInputType.number, decoration: field('tRAT %'))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: c, keyboardType: TextInputType.number, decoration: field('Peer %'))),
              ]),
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
    final wi = double.tryParse(a.text.trim()) ?? _wIrat;
    final wt = double.tryParse(b.text.trim()) ?? _wTrat;
    final wp = double.tryParse(c.text.trim()) ?? _wPeer;
    if (wi + wt + wp <= 0) return;
    await Db.setMeta('mark_weights', '${wi.toStringAsFixed(0)},${wt.toStringAsFixed(0)},${wp.toStringAsFixed(0)}');
    await _load();
  }

  /// The marks as a CSV a university can open in Excel.
  Future<void> _exportCsv() async {
    final s = _session;
    if (s == null) return;
    final qCount = _questions.isEmpty ? 1 : _questions.length;
    String two(double v) => v.toStringAsFixed(2);
    final buf = StringBuffer('Student,Number,Team,iRAT %,tRAT %,Peer %,Final mark\n');
    for (final st in _students) {
      final team = _teams.where((t) => t.id == _teamOf[st.id]).map((t) => t.name).firstOrNull ?? '';
      final irat = (_irat[st.id] ?? 0) / qCount * 100;
      final trat = (_trat[_teamOf[st.id]] ?? 0) / qCount * 100;
      final peer = (_peer[st.id] ?? 0) / 5 * 100;
      String cell(String v) => v.contains(',') ? '"$v"' : v;
      buf.writeln([cell(st.name), cell(st.number), cell(team), two(irat), two(trat), two(peer), two(_finalMark(st))].join(','));
    }
    final where = await saveBytes('TBL-marks-${s.date}.csv', Uint8List.fromList(utf8.encode(buf.toString())), mime: 'text/csv');
    await Db.exec('INSERT INTO session_reports(session_id, kind, name, created_at) VALUES(?,?,?,?)',
        [s.id, 'csv', 'TBL-marks-${s.date}.csv', DateTime.now().toIso8601String()]);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Marks CSV saved to $where')));
  }

  /// The session report as one print-ready PDF: the team scores and the item
  /// analysis in a single file a teacher can hand out or file.
  Future<void> _exportPdf() async {
    final s = _session;
    if (s == null) return;
    final doc = PdfDoc(title: 'TBL session report');
    doc.heading('Session report');
    doc.text('${widget.course?.code ?? ''} - ${widget.course?.name ?? ''}');
    doc.text('${s.title}');
    doc.muted('Session date ${s.date}  -  printed ${DateTime.now().toString().substring(0, 16)}');
    doc.gap(6);
    doc.rule();

    final iratValues = _irat.values.toList();
    final tratValues = _trat.values.toList();
    final avgIrat = iratValues.isEmpty ? 0.0 : iratValues.reduce((a, b) => a + b) / iratValues.length;
    final avgTrat = tratValues.isEmpty ? 0.0 : tratValues.reduce((a, b) => a + b) / tratValues.length;
    doc.subheading('At a glance');
    doc.text('Students ${_students.length}   -   Teams ${_teams.length}   -   Questions ${_questions.length}');
    doc.text('Average iRAT ${avgIrat.toStringAsFixed(1)}   -   Average tRAT ${avgTrat.toStringAsFixed(1)}   -   '
        'Gain ${(avgTrat - avgIrat).toStringAsFixed(1)}');
    doc.gap(8);

    doc.subheading('Team scores');
    final teamRows = <List<String>>[];
    for (final t in _teams) {
      final members = _students.where((st) => _teamOf[st.id] == t.id).toList();
      final values = members.map((st) => _irat[st.id]).whereType<double>().toList();
      final teamIrat = values.isEmpty ? 0.0 : values.reduce((a, b) => a + b) / values.length;
      final trat = _trat[t.id] ?? 0.0;
      teamRows.add([
        t.name,
        '${members.length}',
        teamIrat.toStringAsFixed(1),
        trat.toStringAsFixed(1),
        (trat - teamIrat).toStringAsFixed(1),
      ]);
    }
    _pdfTable(doc,
        head: const ['Team', 'Members', 'iRAT avg', 'tRAT', 'Gain'],
        xs: const [56, 240, 320, 400, 470],
        rows: teamRows);
    doc.gap(10);

    doc.subheading('Item analysis');
    doc.muted('Difficulty is the share of the iRAT who got the question right. '
        'Discrimination compares the top third of iRAT scores with the bottom third: '
        'near zero means the question does not separate the strong from the weak.');
    final itemRows = <List<String>>[];
    for (var i = 0; i < _questions.length; i++) {
      final q = _questions[i];
      final stat = _items[q.id];
      final stem = q.stem.replaceAll('\n', ' ');
      itemRows.add([
        'Q${i + 1}',
        stem.length > 42 ? '${stem.substring(0, 42)}...' : stem,
        stat == null ? '-' : '${(stat.difficulty * 100).toStringAsFixed(0)}%',
        stat == null ? '-' : stat.discrimination.toStringAsFixed(2),
        stat == null ? '-' : pickedLine(stat),
        (q.reviewFlag || (stat?.review ?? false)) ? 'review' : '',
      ]);
    }
    _pdfTable(doc,
        head: const ['Q', 'Question', 'Diff.', 'Disc.', 'Picked (key marked *)', 'Flag'],
        xs: const [56, 82, 330, 372, 412, 520],
        rows: itemRows);
    doc.gap(10);
    doc.muted('Picked shows how many students chose each option in the iRAT; '
        'the correct option is marked with *. A question marked review is either flagged by '
        'the teacher or came out too easy, too hard, or unable to separate strong from weak students.');

    final bytes = doc.build();
    final where = await saveBytes('TBL-report-${s.date}.pdf', bytes, mime: 'application/pdf');
    await Db.exec('INSERT INTO session_reports(session_id, kind, name, created_at) VALUES(?,?,?,?)',
        [s.id, 'pdf', 'TBL-report-${s.date}.pdf', DateTime.now().toIso8601String()]);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Report PDF saved to $where')));
  }

  Widget _pair(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(label.toUpperCase(), style: const TextStyle(fontSize: 9.5, letterSpacing: .4, fontWeight: FontWeight.w700, color: T.faint)),
          Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
        ],
      );

  /// A table with fixed columns, breaking to a new page when the page fills.
  void _pdfTable(PdfDoc doc,
      {required List<String> head, required List<double> xs, required List<List<String>> rows, double size = 8.5}) {
    var y = doc.cursorY;
    void header() {
      for (var i = 0; i < head.length; i++) {
        doc.textAt(xs[i], y, head[i], size: size, bold: true);
      }
      doc.lineAt(56, y - 4, 539, y - 4);
      y -= 15;
    }

    header();
    for (final r in rows) {
      if (y < 90) {
        doc.newPage();
        y = 770;
        header();
      }
      for (var i = 0; i < r.length; i++) {
        doc.textAt(xs[i], y, r[i], size: size);
      }
      y -= 13;
    }
    // Hand the flow cursor back below the last row.
    doc.cursorY = y;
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
            const SizedBox(width: 10),
            OutlinedButton.icon(onPressed: _exportPdf, icon: const Icon(Icons.picture_as_pdf_outlined, size: 17), label: const Text('Report PDF')),
            const SizedBox(width: 10),
            OutlinedButton.icon(onPressed: _exportCsv, icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Marks CSV')),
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
        // The number that goes to the university, and how it was built.
        if (_students.isNotEmpty)
          AppCard(
            title: 'Final mark',
            subtitle: _weightsLabel,
            trailing: TextButton.icon(
              onPressed: _editWeights,
              icon: const Icon(Icons.tune, size: 16),
              label: const Text('Weights'),
            ),
            child: Column(
              children: [
                for (final st in (_students.toList()..sort((a, b) => _finalMark(b).compareTo(_finalMark(a)))))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Avatar(st.initials, size: 28, color: st.gender == 'F' ? const Color(0xFFDB2777) : T.indigo),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(st.name, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w600, color: T.ink), overflow: TextOverflow.ellipsis),
                              Text(
                                'iRAT ${((_irat[st.id] ?? 0) / (_questions.isEmpty ? 1 : _questions.length) * 100).toStringAsFixed(0)}% · '
                                'tRAT ${((_trat[_teamOf[st.id]] ?? 0) / (_questions.isEmpty ? 1 : _questions.length) * 100).toStringAsFixed(0)}% · '
                                'peer ${((_peer[st.id] ?? 0) / 5 * 100).toStringAsFixed(0)}%',
                                style: const TextStyle(fontSize: 11, color: T.muted),
                              ),
                            ],
                          ),
                        ),
                        Text('${_finalMark(st).toStringAsFixed(1)}%',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: T.indigo)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (_students.isNotEmpty) const SizedBox(height: 16),
        // How this course is going across its sessions, not just tonight.
        if (_comparison.length > 1)
          AppCard(
            title: 'Session to session',
            subtitle: 'Average iRAT and tRAT for every session of this course',
            child: Column(
              children: [
                for (final row in _comparison)
                  Builder(builder: (context) {
                    final irat = row['irat'] as double?;
                    final trat = row['trat'] as double?;
                    final gain = (irat == null || trat == null) ? null : trat - irat;
                    final here = row['id'] == _session?.id;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: here ? T.indigoSoft : const Color(0xFFF9FAFD),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: here ? const Color(0xFFD6D9FA) : T.borderSoft),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${row['title']}', style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w600, color: T.ink), overflow: TextOverflow.ellipsis),
                                Text('${row['date']}', style: const TextStyle(fontSize: 11, color: T.muted)),
                              ],
                            ),
                          ),
                          _pair('iRAT', irat == null ? '—' : irat.toStringAsFixed(1), T.teal),
                          const SizedBox(width: 14),
                          _pair('tRAT', trat == null ? '—' : trat.toStringAsFixed(1), T.amber),
                          const SizedBox(width: 14),
                          _pair('gain', gain == null ? '—' : (gain >= 0 ? '+' : '') + gain.toStringAsFixed(1), T.indigo),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        if (_comparison.length > 1) const SizedBox(height: 16),
        // Who needs a word before the next session.
        if (_warnings.isNotEmpty)
          AppCard(
            title: 'Early warning',
            subtitle: '${_warnings.length} student${_warnings.length == 1 ? '' : 's'} missed an iRAT or average under 50%',
            child: Column(
              children: [
                for (final w in _warnings)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Avatar((w['name'] as String).split(' ').take(2).map((e) => e.isEmpty ? '' : e[0]).join(), size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(w['name'] as String, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w600, color: T.ink)),
                              Text(w['number'] as String, style: const TextStyle(fontSize: 11, color: T.muted)),
                            ],
                          ),
                        ),
                        if ((w['missed'] as int) > 0)
                          Pill('missed ${w['missed']} iRAT', color: T.amber, bg: T.amberSoft, small: true),
                        if (w['pct'] != null) ...[
                          const SizedBox(width: 6),
                          Pill('${(w['pct'] as double).toStringAsFixed(0)}% average', color: T.red, bg: T.redSoft, small: true),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (_warnings.isNotEmpty) const SizedBox(height: 16),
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
