import 'dart:math';

import 'models.dart';

/// One place that decides whether an answer is right, for every question type.
/// Returns (isCorrect, score between 0 and 1).
({bool correct, double score}) gradeAnswer(Question q, List<Option> options, String answer) {
  final a = answer.trim();
  if (a.isEmpty) return (correct: false, score: 0);
  switch (q.type) {
    case 'mcq':
    case 'tf':
      final chosen = options.where((o) => o.label.toUpperCase() == a.toUpperCase()).toList();
      return (correct: chosen.isNotEmpty && chosen.first.correct, score: chosen.isNotEmpty && chosen.first.correct ? 1 : 0);
    case 'multi':
      final correctLabels = options.where((o) => o.correct).map((o) => o.label.toUpperCase()).toSet();
      final chosen = a.toUpperCase().split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
      if (correctLabels.isEmpty) return (correct: false, score: 0);
      final hits = chosen.intersection(correctLabels).length;
      final wrong = chosen.difference(correctLabels).length;
      final score = ((hits - wrong) / correctLabels.length).clamp(0.0, 1.0);
      return (correct: chosen.length == correctLabels.length && hits == correctLabels.length, score: score);
    case 'ordering':
      final correctOrder = [...options]..sort((x, y) => x.id.compareTo(y.id));
      final expected = correctOrder.map((o) => o.label.toUpperCase()).join(',');
      return (correct: a.toUpperCase().replaceAll(' ', '') == expected, score: a.toUpperCase().replaceAll(' ', '') == expected ? 1 : 0);
    case 'matching':
      // Answer format: "A=1,B=3" where the number is the position of the right item.
      final pairs = <String, String>{};
      for (final part in a.split(',')) {
        final bits = part.split('=');
        if (bits.length == 2) pairs[bits[0].trim().toUpperCase()] = bits[1].trim();
      }
      var hits = 0;
      for (var i = 0; i < options.length; i++) {
        final left = options[i];
        final right = options.where((o) => o.pair.isNotEmpty).toList();
        final expectedIndex = right.indexWhere((o) => o.id == left.id);
        if (pairs[left.label.toUpperCase()] == '${expectedIndex + 1}') hits++;
      }
      final score = options.isEmpty ? 0.0 : hits / options.length;
      return (correct: hits == options.length && options.isNotEmpty, score: score);
    case 'numeric':
      final value = double.tryParse(a.replaceAll(',', '.'));
      final target = double.tryParse(q.answer.replaceAll(',', '.'));
      if (value == null || target == null) return (correct: false, score: 0);
      final ok = (value - target).abs() <= (q.tolerance <= 0 ? 0.0001 : q.tolerance);
      return (correct: ok, score: ok ? 1 : 0);
    case 'short':
      final expected = q.answer.trim().toLowerCase();
      final ok = expected.isNotEmpty && a.toLowerCase() == expected;
      return (correct: ok, score: ok ? 1 : 0);
    case 'image':
      final bits = a.split(',');
      final target = q.answer.split(',');
      if (bits.length != 2 || target.length != 2) return (correct: false, score: 0);
      final dx = (double.tryParse(bits[0].trim()) ?? 0) - (double.tryParse(target[0].trim()) ?? 0);
      final dy = (double.tryParse(bits[1].trim()) ?? 0) - (double.tryParse(target[1].trim()) ?? 0);
      final ok = sqrt(dx * dx + dy * dy) <= (q.tolerance <= 0 ? 0.08 : q.tolerance);
      return (correct: ok, score: ok ? 1 : 0);
    case 'essay':
      return (correct: false, score: 0); // marked by hand
    default:
      return (correct: false, score: 0);
  }
}

bool needsManualMarking(Question q) => q.type == 'essay';
