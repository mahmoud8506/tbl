import 'dart:math' as math;

import 'db.dart';
import 'models.dart';

/// How one question behaved in the iRAT, the numbers a teacher uses to decide
/// whether a question belongs in the bank.
class ItemStat {
  final int questionId;
  final int answered;

  /// Share of the students who answered it correctly, 0 to 1.
  final double difficulty;

  /// Correct rate of the top third of the iRAT scores minus the bottom third.
  /// A question that strong and weak students get right equally does not
  /// separate them, and its value is near zero.
  final double discrimination;

  /// How many picked each option, in the order the options are printed.
  final Map<String, int> picked;
  final String key;

  const ItemStat({
    required this.questionId,
    required this.answered,
    required this.difficulty,
    required this.discrimination,
    required this.picked,
    required this.key,
  });

  /// Too easy, too hard, or it does not tell the strong from the weak.
  bool get review => answered > 0 && (difficulty < 0.3 || difficulty > 0.95 || discrimination < 0.1);
}

/// Item analysis for one session's iRAT: difficulty, discrimination and the
/// distractor counts per question.
Future<Map<int, ItemStat>> itemAnalysis(int sessionId, List<Question> questions, List<Student> students) {
  return _analyse(sessionId, questions, students);
}

Future<Map<int, ItemStat>> _analyse(int sessionId, List<Question> questions, List<Student> students) async {
  final rows = await Db.q(
    'SELECT question_id, student_id, answer, score FROM responses WHERE session_id = ? AND phase = ?',
    [sessionId, 'irat'],
  );
  if (rows.isEmpty) return {};

  final totals = <int, double>{};
  for (final r in rows) {
    final sid = r['student_id'] as int;
    totals[sid] = (totals[sid] ?? 0) + ((r['score'] as num?) ?? 0).toDouble();
  }
  final ranked = totals.keys.toList()..sort((a, b) => totals[b]!.compareTo(totals[a]!));
  final third = math.max(1, (ranked.length / 3).ceil());
  final top = ranked.take(third).toSet();
  final bottom = ranked.skip(math.max(0, ranked.length - third)).toSet();

  // The correct option is stored on the options, not on the question.
  final keyRows = await Db.q('SELECT question_id, label FROM question_options WHERE is_correct = 1');
  final keys = <int, List<String>>{};
  for (final r in keyRows) {
    keys.putIfAbsent(r['question_id'] as int, () => []).add((r['label'] as String).toUpperCase());
  }

  final byQuestion = <int, List<Map<String, Object?>>>{};
  for (final r in rows) {
    byQuestion.putIfAbsent(r['question_id'] as int, () => []).add(r);
  }

  final out = <int, ItemStat>{};
  for (final q in questions) {
    final list = byQuestion[q.id];
    if (list == null || list.isEmpty) continue;
    double score(Map<String, Object?> r) => ((r['score'] as num?) ?? 0).toDouble();
    final difficulty = list.map(score).reduce((a, b) => a + b) / list.length;
    final topScores = list.where((r) => top.contains(r['student_id'])).map(score).toList();
    final bottomScores = list.where((r) => bottom.contains(r['student_id'])).map(score).toList();
    final topMean = topScores.isEmpty ? 0.0 : topScores.reduce((a, b) => a + b) / topScores.length;
    final bottomMean = bottomScores.isEmpty ? 0.0 : bottomScores.reduce((a, b) => a + b) / bottomScores.length;
    final picked = <String, int>{};
    for (final r in list) {
      final a = (r['answer'] as String?) ?? '';
      if (a.isEmpty) continue;
      picked[a] = (picked[a] ?? 0) + 1;
    }
    out[q.id] = ItemStat(
      questionId: q.id,
      answered: list.length,
      difficulty: difficulty,
      discrimination: topMean - bottomMean,
      picked: picked,
      key: (keys[q.id] ?? const []).join(',') == '' ? q.answer : (keys[q.id]!).join(','),
    );
  }
  return out;
}

/// "A 8 · B 2 · C 1" with the correct option marked, for a table cell.
String pickedLine(ItemStat stat) {
  if (stat.picked.isEmpty) return 'written answer';
  final labels = stat.picked.keys.toList()..sort();
  final key = stat.key.toUpperCase();
  return labels.map((l) {
    final mark = key.split(',').map((e) => e.trim()).contains(l.toUpperCase()) ? '*' : '';
    return '$l$mark ${stat.picked[l]}';
  }).join('  ');
}
