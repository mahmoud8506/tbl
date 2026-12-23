import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../analysis.dart';
import '../db.dart';
import '../models.dart';
import '../save_file.dart';
import '../theme.dart';
import '../xlsx.dart';
import 'widgets.dart';

const questionTypes = <String, String>{
  'mcq': 'MCQ',
  'multi': 'Multiple response',
  'tf': 'True / False',
  'essay': 'Essay',
  'short': 'Short answer',
  'numeric': 'Numeric',
  'ordering': 'Ordering',
  'matching': 'Matching',
  'image': 'Image / hotspot',
  'case': 'Case scenario',
};

class QuestionBankPage extends StatefulWidget {
  final Course? course;
  const QuestionBankPage({super.key, this.course});

  @override
  State<QuestionBankPage> createState() => _QuestionBankPageState();
}

class _QuestionBankPageState extends State<QuestionBankPage> {
  List<Question> _questions = const [];
  /// Questions the last session flagged: too easy, too hard, or they do not
  /// tell the strong students from the weak ones.
  Set<int> _review = {};
  List<Module> _modules = const [];
  int? _moduleFilter;
  String? _typeFilter;
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      // ?role=teacher&page=6&new=1 opens the editor straight away.
      if (Uri.base.queryParameters['new'] == '1' && mounted && widget.course != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openEditor(null));
      }
    });
  }

  /// How this question did in every session it was used in.
  Future<void> _history(Question q) async {
    final rows = await Db.questionHistory(q.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Performance over time'),
        content: DialogBody(
          maxWidth: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(q.stem, style: const TextStyle(fontSize: 12.5, color: T.inkSoft, height: 1.4)),
              const SizedBox(height: 12),
              if (rows.isEmpty)
                const Text('This question has not been used in a session yet, so there is nothing to compare.',
                    style: TextStyle(fontSize: 12, color: T.muted))
              else ...[
                const Text('Share of the iRAT who got it right, session by session',
                    style: TextStyle(fontSize: 11.5, color: T.muted)),
                const SizedBox(height: 8),
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${r['title']}', style: const TextStyle(fontSize: 12.3, fontWeight: FontWeight.w600, color: T.ink), overflow: TextOverflow.ellipsis),
                              Text('${r['date']} · ${r['answered']} answered', style: const TextStyle(fontSize: 11, color: T.muted)),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 110,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (((r['difficulty'] as num?) ?? 0).toDouble()).clamp(0.0, 1.0),
                              minHeight: 8,
                              backgroundColor: const Color(0xFFEDEEF4),
                              valueColor: const AlwaysStoppedAnimation<Color>(T.indigo),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 44,
                          child: Text('${(((r['difficulty'] as num?) ?? 0) * 100).toStringAsFixed(0)}%',
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T.ink)),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _openEditor(Question? question) async {
    final c = widget.course;
    if (c == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => QuestionEditorPage(
        courseId: c.id,
        moduleId: question?.moduleId ?? _moduleFilter ?? (_modules.isEmpty ? null : _modules.first.id),
        modules: _modules,
        question: question,
      ),
    ));
    await _load();
  }

  Future<void> _load() async {
    try {
      final c = widget.course;
      if (c == null) {
        setState(() => _loading = false);
        return;
      }
      final questions = await Db.questions(courseId: c.id);
      final modules = await Db.modules(c.id);
      // The newest session of this course tells us which questions to look at.
      final sessions = await Db.sessions(courseId: c.id);
      final review = <int>{};
      if (sessions.isNotEmpty) {
        final students = await Db.courseStudents(c.id);
        final stats = await itemAnalysis(sessions.first.id, questions, students);
        review.addAll(stats.values.where((st) => st.review).map((st) => st.questionId));
      }
      if (!mounted) return;
      setState(() {
        _questions = questions;
        _modules = modules;
        _review = review;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  Future<void> _import() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx']);
    final file = picked.firstOrNull;
    if (file == null || widget.course == null) return;
    final bytes = await file.readAsBytes();
    final rows = readXlsx(bytes);
    var added = 0;
    var updated = 0;
    int? lastCase;
    final moduleByName = {for (final m in _modules) m.title.toLowerCase(): m.id};
    // Stems already in this course, so importing the same file twice updates
    // instead of duplicating. This is what makes the round trip safe.
    final existingByStem = <String, int>{};
    for (final r in await Db.q('SELECT id, stem, parent_id FROM questions WHERE course_id = ?', [widget.course!.id])) {
      if ((r['parent_id'] as int?) == null) existingByStem[(r['stem'] as String).trim().toLowerCase()] = r['id'] as int;
    }
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty) continue;
      final type = row[0].trim().toLowerCase();
      if (i == 0 && (type == 'type' || type.contains('question'))) continue;
      if (!questionTypes.containsKey(type) && !type.startsWith('case:')) continue;
      final stem = row.length > 2 ? row[2].trim() : '';
      if (stem.isEmpty) continue;
      final moduleId = row.length > 1 && moduleByName.containsKey(row[1].trim().toLowerCase()) ? moduleByName[row[1].trim().toLowerCase()] : _modules.isEmpty ? null : _modules.first.id;
      final answer = row.length > 3 ? row[3].trim() : '';
      final extras = [for (var k = 4; k < row.length; k++) row[k].trim()].where((e) => e.isNotEmpty).toList();
      final known = existingByStem[stem.toLowerCase()];
      if (type.startsWith('case:')) {
        final childType = type.substring(5);
        final id = await _insertQuestion(widget.course!.id, moduleId, childType, stem, answer, extras, parentId: lastCase);
        if (id > 0) added++;
        continue;
      }
      final id = await _insertQuestion(widget.course!.id, moduleId, type, stem, answer, extras, existingId: known);
      if (id > 0) {
        if (known == null) {
          added++;
          existingByStem[stem.toLowerCase()] = id;
        } else {
          updated++;
        }
      }
      if (type == 'case') lastCase = id;
    }
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(updated == 0 ? 'Imported $added questions' : 'Imported $added new questions and updated $updated that were already here')));
  }

  Future<int> _insertQuestion(int courseId, int? moduleId, String type, String stem, String answer, List<String> extras,
      {int? parentId, int? existingId}) async {
    final values = <String, Object?>{
      'course_id': courseId,
      'module_id': moduleId,
      'type': type,
      'parent_id': parentId,
      'stem': stem,
      'difficulty': 'medium',
      'points': 1,
      'answer': answer,
      'tolerance': type == 'numeric' && extras.isNotEmpty ? double.tryParse(extras.first) ?? 0 : 0,
    };
    final int qid;
    if (existingId == null) {
      qid = await Db.insert('questions', {...values, 'explanation': '', 'created_at': DateTime.now().toIso8601String()});
    } else {
      // A question with the same text already exists: the import updates it in
      // place instead of adding a second copy, and its options are rewritten.
      qid = existingId;
      await Db.update('questions', values, where: 'id = ?', whereArgs: [qid]);
      await Db.delete('question_options', where: 'question_id = ?', whereArgs: [qid]);
    }
    if (type == 'mcq' || type == 'multi' || type == 'tf') {
      final correct = answer.toUpperCase().replaceAll(' ', '').split(',');
      for (var j = 0; j < extras.length; j++) {
        final label = String.fromCharCode(65 + j);
        await Db.insert('question_options', {
          'question_id': qid,
          'label': label,
          'text': extras[j],
          'is_correct': correct.contains(label) ? 1 : 0,
          'position': j,
        });
      }
    } else if (type == 'ordering') {
      for (var j = 0; j < extras.length; j++) {
        await Db.insert('question_options', {'question_id': qid, 'label': String.fromCharCode(65 + j), 'text': extras[j], 'is_correct': 0, 'position': j});
      }
    } else if (type == 'matching') {
      for (var j = 0; j < extras.length; j++) {
        final parts = extras[j].split('=');
        await Db.insert('question_options', {
          'question_id': qid,
          'label': String.fromCharCode(65 + j),
          'text': parts.first.trim(),
          'pair': parts.length > 1 ? parts.sublist(1).join('=').trim() : '',
          'is_correct': 0,
          'position': j,
        });
      }
    }
    return qid;
  }

  Future<void> _exportTemplate() async {
    final rows = <List<Object?>>[
      ['Type', 'Module', 'Question', 'Answer', 'Option A', 'Option B', 'Option C', 'Option D', 'Option E'],
      ['mcq', _modules.isEmpty ? '' : _modules.first.title, 'Which factor determines systolic pressure?', 'A', 'Stroke volume', 'Heart rate alone', 'Respiratory rate', '', ''],
      ['multi', _modules.isEmpty ? '' : _modules.first.title, 'Which are antihypertensives?', 'A,C', 'ACE inhibitor', 'Paracetamol', 'Thiazide', '', ''],
      ['tf', '', 'Cardiac output = HR x SV', 'T', 'True', 'False', '', '', ''],
      ['short', '', 'Name the reflex that corrects a fall in blood pressure', 'baroreceptor', '', '', '', '', ''],
      ['numeric', '', 'Cardiac output in L/min for HR 70 and SV 70 ml', '4.9', '0.2', '', '', '', ''],
      ['ordering', '', 'Order the cardiac cycle', '', 'Atrial systole', 'Isovolumetric contraction', 'Ejection', 'Isovolumetric relaxation', 'Filling'],
      ['matching', '', 'Match the drug to its class', '', 'ACE inhibitor=Ramipril', 'Beta blocker=Atenolol', 'CCB=Amlodipine', '', ''],
      ['case', '', 'A 62-year-old man presents with sudden breathlessness...', '', '', '', '', '', ''],
      ['case:mcq', '', 'What is the most likely diagnosis?', 'A', 'Pulmonary embolism', 'Pneumonia', 'Pneumothorax', '', ''],
    ];
    final bytes = buildXlsx([XlsxSheet('Questions', rows)]);
    final where = await saveBytes('TBL-question-import-template.xlsx', bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Template saved to $where')));
  }

  Future<void> _exportAll() async {
    final rows = <List<Object?>>[
      ['Type', 'Module', 'Question', 'Answer', 'Option A', 'Option B', 'Option C', 'Option D', 'Option E'],
    ];
    for (final q in _questions) {
      final options = await Db.options(q.id);
      final module = _modules.where((m) => m.id == q.moduleId).map((m) => m.title).firstOrNull ?? '';
      final type = q.parentId != null ? 'case:${q.type}' : q.type;
      final answer = (q.type == 'mcq' || q.type == 'multi' || q.type == 'tf')
          ? options.where((o) => o.correct).map((o) => o.label).join(',')
          : (q.type == 'ordering' || q.type == 'matching')
              ? ''
              : q.answer;
      rows.add([
        type,
        module,
        q.stem,
        answer,
        for (var i = 0; i < 5; i++)
          i < options.length ? (q.type == 'matching' ? '${options[i].text}=${options[i].pair}' : options[i].text) : '',
      ]);
    }
    final bytes = buildXlsx([XlsxSheet('Questions', rows)]);
    final where = await saveBytes('TBL-questions.xlsx', bytes);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Exported ${_questions.length} questions to $where')));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    final c = widget.course;
    if (c == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PageHeader(title: 'Question bank'),
        AppCard(child: EmptyState(icon: Icons.quiz_outlined, title: 'No course selected', text: 'Create a course first.')),
      ]);
    }
    final roots = _questions.where((q) => q.parentId == null).toList();
    final filtered = roots.where((q) => (_moduleFilter == null || q.moduleId == _moduleFilter) && (_typeFilter == null || q.type == _typeFilter)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Question bank',
          subtitle: '${roots.length} questions · ${_questions.length - roots.length} sub-questions',
          actions: [
            OutlinedButton.icon(onPressed: _exportTemplate, icon: const Icon(Icons.description_outlined, size: 17), label: const Text('Template')),
            const SizedBox(width: 8),
            OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.upload_file_outlined, size: 17), label: const Text('Import Excel')),
            const SizedBox(width: 8),
            OutlinedButton.icon(onPressed: _exportAll, icon: const Icon(Icons.download_outlined, size: 17), label: const Text('Export for MedQ')),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => _openEditor(null),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New question'),
            ),
          ],
        ),
        AppCard(
          title: 'Modules',
          subtitle: 'Questions per module',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(label: Text('All (${roots.length})'), selected: _moduleFilter == null, onSelected: (_) => setState(() => _moduleFilter = null)),
              for (final m in _modules)
                ChoiceChip(
                  label: Text('${m.title} (${roots.where((q) => q.moduleId == m.id).length})'),
                  selected: _moduleFilter == m.id,
                  onSelected: (_) => setState(() => _moduleFilter = m.id),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppCard(
          title: 'Questions',
          subtitle: 'Tap a question to edit it',
          child: Column(
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(label: const Text('All types'), selected: _typeFilter == null, onSelected: (_) => setState(() => _typeFilter = null)),
                  for (final entry in questionTypes.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: _typeFilter == entry.key,
                      onSelected: (_) => setState(() => _typeFilter = entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              for (final q in filtered)
                _QuestionRow(
                  question: q,
                  children: _questions.where((e) => e.parentId == q.id).toList(),
                  review: _review.contains(q.id),
                  onTap: () => _openEditor(q),
                  onHistory: () => _history(q),
                ),
              if (filtered.isEmpty) const EmptyState(icon: Icons.quiz_outlined, title: 'No questions here', text: 'Add a question or import the Excel template.'),
            ],
          ),
        ),
      ],
    );
  }
}

class _QuestionRow extends StatelessWidget {
  final Question question;
  final List<Question> children;
  final bool review;
  final VoidCallback onTap;
  final VoidCallback? onHistory;
  const _QuestionRow({required this.question, required this.children, required this.onTap, this.review = false, this.onHistory});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.borderSoft))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Pill.type(question.type),
            if (question.reviewFlag) ...[
              const SizedBox(width: 6),
              const Pill('flagged', color: T.amber, bg: T.amberSoft, small: true),
            ],
            if (review && !question.reviewFlag) ...[
              const SizedBox(width: 6),
              const Pill('review', color: T.amber, bg: T.amberSoft, small: true),
            ],
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(question.stem, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: T.inkSoft)),
                  if (children.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('${children.length} sub-questions', style: const TextStyle(fontSize: 11.5, color: T.faint)),
                    ),
                ],
              ),
            ),
            if (onHistory != null)
              IconButton(
                tooltip: 'Performance over time',
                onPressed: onHistory,
                icon: const Icon(Icons.timeline, size: 17, color: T.faint),
              ),
            const Icon(Icons.chevron_right, size: 18, color: T.faint),
          ],
        ),
      ),
    );
  }
}

class _Opt {
  TextEditingController text;
  TextEditingController pair;
  bool correct;
  _Opt({String t = '', String p = '', this.correct = false})
      : text = TextEditingController(text: t),
        pair = TextEditingController(text: p);
}

class _Sub {
  TextEditingController stem;
  TextEditingController answer;
  String type;
  List<_Opt> options;
  _Sub({String s = '', this.type = 'mcq', List<_Opt>? options})
      : stem = TextEditingController(text: s),
        answer = TextEditingController(),
        options = options ?? [_Opt(), _Opt(), _Opt()];
}

class QuestionEditorPage extends StatefulWidget {
  final int courseId;
  final int? moduleId;
  final List<Module> modules;
  final Question? question;
  const QuestionEditorPage({super.key, required this.courseId, this.moduleId, required this.modules, this.question});

  @override
  State<QuestionEditorPage> createState() => _QuestionEditorPageState();
}

class _QuestionEditorPageState extends State<QuestionEditorPage> {
  late String _type;
  late TextEditingController _stem;
  late TextEditingController _explanation;
  late TextEditingController _answer;
  late TextEditingController _tolerance;
  late TextEditingController _image;
  late List<_Opt> _options;
  late List<_Sub> _subs;
  int? _moduleId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final q = widget.question;
    _type = q?.type ?? 'mcq';
    _stem = TextEditingController(text: q?.stem ?? '');
    _explanation = TextEditingController(text: q?.explanation ?? '');
    _answer = TextEditingController(text: q?.answer ?? '');
    _tolerance = TextEditingController(text: q == null || q.tolerance == 0 ? '' : q.tolerance.toString());
    _image = TextEditingController(text: q?.image ?? '');
    _moduleId = q?.moduleId ?? widget.moduleId;
    _options = [_Opt(), _Opt(), _Opt()];
    _subs = [];
    if (q != null) _loadExisting(q);
  }

  Future<void> _loadExisting(Question q) async {
    final options = await Db.options(q.id);
    final children = (await Db.questions(courseId: widget.courseId)).where((e) => e.parentId == q.id).toList();
    final subs = <_Sub>[];
    for (final child in children) {
      final childOptions = await Db.options(child.id);
      subs.add(_Sub(s: child.stem, type: child.type, options: childOptions.isEmpty ? [_Opt(), _Opt(), _Opt()] : [for (final o in childOptions) _Opt(t: o.text, correct: o.correct)]));
    }
    if (!mounted) return;
    setState(() {
      _options = options.isEmpty
          ? [_Opt(), _Opt(), _Opt()]
          : [for (final o in options) _Opt(t: o.text, p: o.pair, correct: o.correct)];
      _subs = subs;
    });
  }

  @override
  void dispose() {
    _stem.dispose();
    _explanation.dispose();
    _answer.dispose();
    _tolerance.dispose();
    _image.dispose();
    for (final o in _options) {
      o.text.dispose();
      o.pair.dispose();
    }
    for (final s in _subs) {
      s.stem.dispose();
      s.answer.dispose();
      for (final o in s.options) {
        o.text.dispose();
        o.pair.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    final file = picked.firstOrNull;
    if (file == null) return;
    final ext = (file.name.split('.').last).toLowerCase();
    final mime = ext == 'png' ? 'image/png' : 'image/jpeg';
    final bytes = await file.readAsBytes();
    setState(() => _image.text = 'data:$mime;base64,${base64Encode(bytes)}');
  }

  Future<void> _save() async {
    if (_stem.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The question text is empty')));
      return;
    }
    setState(() => _saving = true);
    final existing = widget.question;
    final data = <String, Object?>{
      'course_id': widget.courseId,
      'module_id': _moduleId,
      'type': _type,
      'stem': _stem.text.trim(),
      'explanation': _explanation.text.trim(),
      'difficulty': existing?.difficulty ?? 'medium',
      'points': existing?.points ?? 1,
      'answer': _type == 'numeric' || _type == 'short' ? _answer.text.trim() : existing?.answer ?? '',
      'tolerance': _type == 'numeric' ? double.tryParse(_tolerance.text.trim()) ?? 0 : 0,
      'image': _type == 'image' ? _image.text : '',
    };
    int qid;
    if (existing == null) {
      data['created_at'] = DateTime.now().toIso8601String();
      qid = await Db.insert('questions', data);
    } else {
      qid = existing.id;
      await Db.update('questions', data, where: 'id = ?', whereArgs: [qid]);
      await Db.delete('question_options', where: 'question_id = ?', whereArgs: [qid]);
      final children = (await Db.questions(courseId: widget.courseId)).where((e) => e.parentId == qid).toList();
      for (final child in children) {
        await Db.delete('questions', where: 'id = ?', whereArgs: [child.id]);
      }
    }
    if (_type == 'mcq' || _type == 'multi' || _type == 'tf' || _type == 'ordering' || _type == 'matching') {
      final options = _type == 'tf'
          ? [_Opt(t: 'True', correct: _answer.text.trim().toUpperCase() == 'T' || _answer.text.trim().toLowerCase() == 'true'), _Opt(t: 'False', correct: _answer.text.trim().toUpperCase() == 'F' || _answer.text.trim().toLowerCase() == 'false')]
          : _options;
      for (var i = 0; i < options.length; i++) {
        if (options[i].text.text.trim().isEmpty) continue;
        await Db.insert('question_options', {
          'question_id': qid,
          'label': String.fromCharCode(65 + i),
          'text': options[i].text.text.trim(),
          'pair': options[i].pair.text.trim(),
          'is_correct': options[i].correct ? 1 : 0,
          'position': i,
        });
      }
    }
    if (_type == 'case') {
      for (final sub in _subs) {
        if (sub.stem.text.trim().isEmpty) continue;
        final sid = await Db.insert('questions', {
          'course_id': widget.courseId,
          'module_id': _moduleId,
          'parent_id': qid,
          'type': sub.type,
          'stem': sub.stem.text.trim(),
          'explanation': '',
          'difficulty': 'medium',
          'points': 1,
          'answer': sub.answer.text.trim(),
          'created_at': DateTime.now().toIso8601String(),
        });
        for (var i = 0; i < sub.options.length; i++) {
          if (sub.options[i].text.text.trim().isEmpty) continue;
          await Db.insert('question_options', {
            'question_id': sid,
            'label': String.fromCharCode(65 + i),
            'text': sub.options[i].text.text.trim(),
            'is_correct': sub.options[i].correct ? 1 : 0,
            'position': i,
          });
        }
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final optionsLike = _type == 'mcq' || _type == 'multi' || _type == 'ordering' || _type == 'matching';
    return Scaffold(
      backgroundColor: T.canvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: T.ink), onPressed: () => Navigator.pop(context)),
        title: Text(widget.question == null ? 'New question' : 'Edit question', style: const TextStyle(color: T.ink, fontSize: 15.5, fontWeight: FontWeight.w600)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 17),
              label: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  title: 'Type',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in questionTypes.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: _type == entry.key,
                          onSelected: (_) => setState(() => _type = entry.key),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                AppCard(
                  title: _type == 'case' ? 'Scenario' : 'Question',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.modules.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: DropdownButtonFormField<int>(
                            initialValue: _moduleId,
                            decoration: field('Module'),
                            items: [for (final m in widget.modules) DropdownMenuItem(value: m.id, child: Text(m.title))],
                            onChanged: (v) => setState(() => _moduleId = v),
                          ),
                        ),
                      TextField(
                        controller: _stem,
                        maxLines: _type == 'case' ? 6 : 3,
                        decoration: field(_type == 'case' ? 'The scenario the students read' : 'Question text'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (optionsLike)
                  AppCard(
                    title: _type == 'ordering'
                        ? 'Items in the correct order'
                        : _type == 'matching'
                            ? 'Pairs (left and right)'
                            : 'Options',
                    subtitle: _type == 'multi' ? 'Tick every correct answer' : (_type == 'matching' ? 'Each row is one pair' : 'Tick the correct answer'),
                    child: Column(
                      children: [
                        for (var i = 0; i < _options.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              children: [
                                if (_type == 'mcq' || _type == 'multi')
                                  Checkbox(
                                    value: _options[i].correct,
                                    onChanged: (v) => setState(() {
                                      if (_type == 'mcq') {
                                        for (final o in _options) {
                                          o.correct = false;
                                        }
                                      }
                                      _options[i].correct = v ?? false;
                                    }),
                                  )
                                else
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    child: Text('${i + 1}.', style: const TextStyle(fontSize: 12, color: T.faint)),
                                  ),
                                Expanded(
                                  flex: 3,
                                  child: TextField(controller: _options[i].text, decoration: field(_type == 'matching' ? 'Left' : 'Option ${String.fromCharCode(65 + i)}')),
                                ),
                                if (_type == 'matching') ...[
                                  const SizedBox(width: 10),
                                  Expanded(flex: 3, child: TextField(controller: _options[i].pair, decoration: field('Right'))),
                                ],
                                if (_options.length > 2)
                                  IconButton(
                                    onPressed: () => setState(() => _options.removeAt(i)),
                                    icon: const Icon(Icons.close, size: 16, color: T.faint),
                                  ),
                              ],
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => setState(() => _options.add(_Opt())),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Add row'),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_type == 'tf')
                  AppCard(
                    title: 'Correct answer',
                    child: SegmentedButton<String>(
                      segments: const [ButtonSegment(value: 'T', label: Text('True')), ButtonSegment(value: 'F', label: Text('False'))],
                      selected: {_answer.text.toUpperCase() == 'F' ? 'F' : 'T'},
                      onSelectionChanged: (v) => setState(() => _answer.text = v.first),
                    ),
                  ),
                if (_type == 'essay')
                  AppCard(
                    title: 'Model answer',
                    child: TextField(controller: _explanation, maxLines: 4, decoration: field('Used when marking by hand')),
                  ),
                if (_type == 'short')
                  AppCard(
                    title: 'Accepted answer',
                    subtitle: 'Matched case-insensitively',
                    child: TextField(controller: _answer, decoration: field('Answer')),
                  ),
                if (_type == 'numeric')
                  AppCard(
                    title: 'Numeric answer',
                    child: Row(
                      children: [
                        Expanded(child: TextField(controller: _answer, keyboardType: TextInputType.number, decoration: field('Correct value'))),
                        const SizedBox(width: 12),
                        Expanded(child: TextField(controller: _tolerance, keyboardType: TextInputType.number, decoration: field('Tolerance ±'))),
                      ],
                    ),
                  ),
                if (_type == 'image')
                  AppCard(
                    title: 'Image',
                    subtitle: 'Students tap the correct point on the image',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: TextField(controller: _image, maxLines: 1, decoration: field('Image data or file name'))),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(onPressed: _pickImage, icon: const Icon(Icons.image_outlined, size: 17), label: const Text('Choose file')),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text('Correct point: enter x,y between 0 and 1 (0,0 is top left), tolerance in the same units.', style: TextStyle(fontSize: 11.5, color: T.muted)),
                        const SizedBox(height: 8),
                        TextField(controller: _answer, decoration: field('Correct point', hint: '0.42,0.61')),
                        const SizedBox(height: 10),
                        TextField(controller: _tolerance, keyboardType: TextInputType.number, decoration: field('Tolerance (radius)', hint: '0.08')),
                      ],
                    ),
                  ),
                if (_type == 'case')
                  AppCard(
                    title: 'Sub-questions',
                    subtitle: 'Each has its own type, options and marks',
                    trailing: TextButton.icon(
                      onPressed: () => setState(() => _subs.add(_Sub())),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Sub-question'),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < _subs.length; i++)
                          Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: const Color(0xFFF9FAFD), borderRadius: BorderRadius.circular(10), border: Border.all(color: T.borderSoft)),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Text('Q${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: T.faint)),
                                    const SizedBox(width: 10),
                                    DropdownButton<String>(
                                      value: _subs[i].type,
                                      items: const [
                                        DropdownMenuItem(value: 'mcq', child: Text('MCQ')),
                                        DropdownMenuItem(value: 'short', child: Text('Short essay')),
                                      ],
                                      onChanged: (v) => setState(() => _subs[i].type = v ?? 'mcq'),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      onPressed: () => setState(() => _subs.removeAt(i)),
                                      icon: const Icon(Icons.delete_outline, size: 17, color: T.faint),
                                    ),
                                  ],
                                ),
                                TextField(controller: _subs[i].stem, decoration: field('Sub-question')),
                                if (_subs[i].type == 'mcq') ...[
                                  const SizedBox(height: 10),
                                  for (var j = 0; j < _subs[i].options.length; j++)
                                    Row(
                                      children: [
                                        Checkbox(
                                          value: _subs[i].options[j].correct,
                                          onChanged: (v) => setState(() {
                                            for (final o in _subs[i].options) {
                                              o.correct = false;
                                            }
                                            _subs[i].options[j].correct = v ?? false;
                                          }),
                                        ),
                                        Expanded(child: TextField(controller: _subs[i].options[j].text, decoration: field('Option ${String.fromCharCode(65 + j)}'))),
                                      ],
                                    ),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton(onPressed: () => setState(() => _subs[i].options.add(_Opt())), child: const Text('Add option')),
                                  ),
                                ] else
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: TextField(controller: _subs[i].answer, maxLines: 2, decoration: field('Model answer')),
                                  ),
                              ],
                            ),
                          ),
                        if (_subs.isEmpty) const Text('No sub-questions yet.', style: TextStyle(fontSize: 12.5, color: T.muted)),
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
