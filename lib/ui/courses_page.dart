import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'session_start.dart';
import 'widgets.dart';

class CoursesPage extends StatefulWidget {
  final Course? course;
  final VoidCallback onCoursesChanged;

  /// Tapping a course in the list switches the whole app to that course.
  final ValueChanged<int>? onSelectCourse;
  const CoursesPage({super.key, this.course, required this.onCoursesChanged, this.onSelectCourse});

  @override
  State<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends State<CoursesPage> {
  List<Course> _courses = const [];
  List<Module> _modules = const [];
  Map<int, List<TblMaterial>> _materials = {};
  Map<int, int> _sessionCounts = {};
  Map<int, List<TblSession>> _sessionsByModule = {};
  Map<int, double> _moduleMarks = {};
  Map<int, int> _sessionMaterialCounts = {};
  Map<int, int> _moduleCounts = {};
  bool _loading = true;
  String? _err;

  /// Courses opened in the list, and the modules of each, so a course can show
  /// its modules in place without switching the whole app away from the one
  /// being worked on.
  /// How many modules each course has, for the row subtitle before it is opened.
  Map<int, int> _moduleTotals = {};
  final Set<int> _expanded = {};
  final Map<int, List<Module>> _courseModules = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final courses = await Db.courses();
      final modules = widget.course == null ? <Module>[] : await Db.modules(widget.course!.id);
      // Two queries for the whole course instead of two per module.
      final materials = await Db.materialsFor(modules.map((m) => m.id));
      final counts = await Db.moduleStudentCounts();
      final totals = await Db.q('SELECT course_id, COUNT(*) AS n FROM modules GROUP BY course_id');
      final sessions = await Db.sessionCountsByModule();
      final byModule = await Db.sessionsByModule();
      final marks = await Db.moduleMarks();
      final sessMat = await Db.sessionMaterialCounts();
      if (!mounted) return;
      setState(() {
        _courses = courses;
        _modules = modules;
        _materials = materials;
        _moduleCounts = counts;
        _moduleTotals = {for (final r in totals) (r['course_id'] as int): ((r['n'] as num?) ?? 0).toInt()};
        _sessionCounts = sessions;
        _sessionsByModule = byModule;
        _moduleMarks = marks;
        _sessionMaterialCounts = sessMat;
        _loading = false;
      });
      await _refreshExpanded();
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  /// Loads the modules (and their material) of every course that is open in the
  /// list, so counts and titles stay right after any edit.
  Future<void> _refreshExpanded() async {
    if (_expanded.isEmpty) return;
    final found = <int, List<Module>>{};
    final material = <int, List<TblMaterial>>{};
    for (final id in _expanded.toList()) {
      final mods = await Db.modules(id);
      found[id] = mods;
      material.addAll(await Db.materialsFor(mods.map((m) => m.id)));
    }
    if (!mounted) return;
    setState(() {
      _courseModules.addAll(found);
      _materials = {..._materials, ...material};
    });
  }

  /// Tapping a course opens it in place and also makes it the course the rest
  /// of the app is working on.
  Future<void> _toggleCourse(Course course) async {
    final opening = !_expanded.contains(course.id);
    setState(() {
      if (opening) {
        _expanded.add(course.id);
      } else {
        _expanded.remove(course.id);
      }
    });
    if (!opening) return;
    widget.onSelectCourse?.call(course.id);
    await _refreshExpanded();
  }

  String _marks(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  /// Sessions that belong to one module: a module holds as many as the teacher
  /// runs for it, and the card shows how many.
  Future<void> _moduleSessions(Module m) async {
    var list = await Db.sessionsForModule(m.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          Future<void> add() async {
            await Db.createSession(
              courseId: m.courseId,
              moduleId: m.id,
              title: 'Session ${list.length + 1} — ${m.title}',
              code: (widget.course?.code ?? 'TBL').replaceAll(' ', '').toUpperCase(),
            );
            list = await Db.sessionsForModule(m.id);
            if (ctx.mounted) setSt(() {});
            await _load();
          }

          return AlertDialog(
            title: Text('Sessions · ${m.title}'),
            content: DialogBody(
              maxWidth: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${list.length} session${list.length == 1 ? '' : 's'} in this module',
                      style: const TextStyle(fontSize: 12, color: T.muted)),
                  const SizedBox(height: 10),
                  if (list.isEmpty)
                    const EmptyState(
                      icon: Icons.play_circle_outline,
                      title: 'No sessions yet',
                      text: 'A session runs the readiness tests, the application and the peer step for this module.',
                    )
                  else
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            for (final s in list)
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
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(s.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.ink)),
                                          Text('${s.date} · code ${s.code}', style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                        ],
                                      ),
                                    ),
                                    Pill.sessionState(s.status),
                                    const SizedBox(width: 8),
                                    TextButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        Navigator.of(context)
                                            .push(MaterialPageRoute(builder: (_) => SessionStartPage(sessionId: s.id)))
                                            .then((_) => _load());
                                      },
                                      child: const Text('Open'),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
              FilledButton.icon(onPressed: add, icon: const Icon(Icons.add, size: 16), label: const Text('New session')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editCourse([Course? course]) async {
    final name = TextEditingController(text: course?.name ?? '');
    final code = TextEditingController(text: course?.code ?? '');
    final term = TextEditingController(text: course?.term ?? '');
    final desc = TextEditingController(text: course?.description ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          scrollable: true,
          title: Text(course == null ? 'New course' : 'Edit course'),
          content: DialogBody(
            maxWidth: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  onChanged: (_) => setLocal(() {}),
                  decoration: field('Course name', hint: 'e.g. Cardiac output & blood pressure'),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextField(controller: code, decoration: field('Code', hint: 'CMS241'))),
                  const SizedBox(width: 12),
                  Expanded(child: TextField(controller: term, decoration: field('Term', hint: '2026 · Semester 1'))),
                ]),
                const SizedBox(height: 12),
                TextField(controller: desc, maxLines: 3, decoration: field('Description')),
                const SizedBox(height: 10),
                Text(
                  course == null
                      ? 'The code is used as the default attendance code for new sessions.'
                      : 'Saving updates this course in place. Modules, students and sessions stay attached.',
                  style: const TextStyle(fontSize: 11.5, color: T.muted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: name.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text(course == null ? 'Create' : 'Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (course == null) {
      await Db.insert('courses', {
        'name': name.text.trim(),
        'code': code.text.trim(),
        'term': term.text.trim(),
        'description': desc.text.trim(),
        'created_at': DateTime.now().toIso8601String(),
      });
    } else {
      await Db.update('courses', {
        'name': name.text.trim(),
        'code': code.text.trim(),
        'term': term.text.trim(),
        'description': desc.text.trim(),
      }, where: 'id = ?', whereArgs: [course.id]);
    }
    widget.onCoursesChanged();
    await _load();
  }

  /// Rename a module, or remove it. Sessions of a removed module are kept and
  /// become unassigned, because the schema sets sessions.module_id to NULL.
  Future<void> _editModule(Module m) async {
    final title = TextEditingController(text: m.title);
    final sessionCount = (_sessionsByModule[m.id] ?? const <TblSession>[]).length;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          scrollable: true,
          title: const Text('Edit module'),
          content: DialogBody(
            maxWidth: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: title,
                  autofocus: true,
                  onChanged: (_) => setLocal(() {}),
                  decoration: field('Module / subject'),
                ),
                const SizedBox(height: 10),
                Text(
                  '${(_materials[m.id] ?? const <TblMaterial>[]).length} material item(s) · '
                  '$sessionCount session(s) · ${_moduleCounts[m.id] ?? 0} student(s)',
                  style: const TextStyle(fontSize: 11.5, color: T.muted),
                ),
                const SizedBox(height: 6),
                Text(
                  sessionCount == 0
                      ? 'Deleting a module also deletes its material.'
                      : 'Deleting a module deletes its material. Its $sessionCount session(s) are kept and become unassigned.',
                  style: const TextStyle(fontSize: 11.5, color: T.muted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: const Text('Delete', style: TextStyle(color: Color(0xFFB4232B))),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: title.text.trim().isEmpty ? null : () => Navigator.pop(ctx, 'save'),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (action == 'save') {
      await Db.update('modules', {'title': title.text.trim()}, where: 'id = ?', whereArgs: [m.id]);
    } else if (action == 'delete') {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Delete "${m.title}"?'),
          content: Text(
            sessionCount == 0
                ? 'Its material is deleted too. This cannot be undone.'
                : 'Its material is deleted too. Its $sessionCount session(s) stay in the app, unassigned. This cannot be undone.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4232B)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete module'),
            ),
          ],
        ),
      );
      if (sure != true) return;
      await Db.delete('modules', where: 'id = ?', whereArgs: [m.id]);
    } else {
      return;
    }
    await _load();
  }

  /// Delete a course, saying first what goes with it and what stays.
  Future<void> _deleteCourse(Course course) async {
    final rows = await Db.q(
      'SELECT (SELECT COUNT(*) FROM modules WHERE course_id = ?) AS modules, '
      '(SELECT COUNT(*) FROM sessions WHERE course_id = ?) AS sessions, '
      '(SELECT COUNT(*) FROM enrollments WHERE course_id = ?) AS students, '
      '(SELECT COUNT(*) FROM questions WHERE course_id = ?) AS questions',
      [course.id, course.id, course.id, course.id],
    );
    final r = rows.isEmpty ? const <String, Object?>{} : rows.first;
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Delete "${course.code} · ${course.name}"?'),
        content: DialogBody(
          maxWidth: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('This deletes the course and everything inside it, and it cannot be undone:', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
              const SizedBox(height: 8),
              _row('Modules and their material', '${n('modules')}'),
              _row('Sessions, with their steps, answers and check-ins', '${n('sessions')}'),
              _row('Students taken off the course', '${n('students')}'),
              const SizedBox(height: 8),
              Text(
                n('students') == 0 && n('questions') == 0
                    ? 'Nothing else is affected.'
                    : 'The ${n('students')} student(s) and the ${n('questions')} question(s) stay in the app: the students are taken off this course, the questions stay in the bank without a course.',
                style: const TextStyle(fontSize: 11.5, color: T.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4232B)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete course'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await Db.delete('courses', where: 'id = ?', whereArgs: [course.id]);
    _expanded.remove(course.id);
    _courseModules.remove(course.id);
    widget.onCoursesChanged();
    await _load();
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: T.muted))),
            Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T.ink)),
          ],
        ),
      );

  Future<void> _addModule([int? courseId]) async {
    final title = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('New module'),
        content: DialogBody(
          maxWidth: 380,
          child: TextField(controller: title, autofocus: true, decoration: field('Module title')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    final target = courseId ?? widget.course?.id;
    if (ok != true || title.text.trim().isEmpty || target == null) return;
    final existing = _courseModules[target] ?? _modules;
    await Db.insert('modules', {'course_id': target, 'title': title.text.trim(), 'position': existing.length});
    _expanded.add(target);
    await _load();
  }

  Future<void> _moduleStudents(Module module) async {
    // The module's own course, not whichever course is selected: a module can
    // be opened from a course that is not the active one.
    final courseId = module.courseId;
    final roster = await Db.courseStudents(courseId);
    final memberIds = {for (final s in await Db.moduleStudents(module.id)) s.id};
    final name = TextEditingController();
    final number = TextEditingController();
    var gender = 'M';
    var working = {...memberIds};

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          scrollable: true,
          title: Text('Students · ${module.title}'),
          content: DialogBody(
            maxWidth: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${working.length} of ${roster.length} students are in this module',
                    style: const TextStyle(fontSize: 12.5, color: T.muted)),
                const SizedBox(height: 8),
                for (final s in roster)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: working.contains(s.id),
                    title: Text(s.name, style: const TextStyle(fontSize: 13)),
                    subtitle: Text('${s.number} · ${s.gender == 'F' ? 'Female' : 'Male'}', style: const TextStyle(fontSize: 11.5)),
                    onChanged: (v) => setLocal(() {
                      if (v == true) {
                        working.add(s.id);
                      } else {
                        working.remove(s.id);
                      }
                    }),
                  ),
                const Divider(height: 24),
                const Text('Add a new student to this module', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.inkSoft)),
                const SizedBox(height: 8),
                TextField(controller: name, decoration: field('Full name')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: number, decoration: field('Student number'))),
                    const SizedBox(width: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'M', label: Text('M')),
                        ButtonSegment(value: 'F', label: Text('F')),
                      ],
                      selected: {gender},
                      onSelectionChanged: (v) => setLocal(() => gender = v.first),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      if (name.text.trim().isEmpty) return;
                      final id = await Db.insert('students', {
                        'name': name.text.trim(),
                        'student_no': number.text.trim(),
                        'gender': gender,
                        'email': '',
                        'active': 1,
                        'created_at': DateTime.now().toIso8601String(),
                      });
                      await Db.insert('enrollments', {'course_id': courseId, 'student_id': id});
                      setLocal(() {
                        working.add(id);
                        name.clear();
                        number.clear();
                      });
                      final refreshed = await Db.courseStudents(courseId);
                      if (ctx.mounted) {
                        setLocal(() => roster
                          ..clear()
                          ..addAll(refreshed));
                      }
                    },
                    icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
                    label: const Text('Add student'),
                  ),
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
    if (saved != true) return;
    for (final s in roster) {
      final shouldBe = working.contains(s.id);
      final was = memberIds.contains(s.id);
      if (shouldBe != was) await Db.setModuleStudent(module.id, s.id, shouldBe);
    }
    await _load();
  }

  /// One dialog for material, used by both a module and a session. Pass
  /// [existing] to open it filled in for an edit instead of a new item.
  Future<void> _materialDialog(String heading, Future<void> Function(Map<String, Object?> values) save, {TblMaterial? existing}) async {
    final title = TextEditingController(text: existing?.title ?? '');
    final body = TextEditingController(text: existing?.body ?? '');
    final link = TextEditingController(text: existing?.link ?? '');
    var kind = existing?.kind ?? 'note';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          scrollable: true,
          title: Text(heading),
          content: DialogBody(
            maxWidth: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: title, autofocus: true, onChanged: (_) => setLocal(() {}), decoration: field('Title')),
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
            FilledButton(
              onPressed: title.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text(existing == null ? 'Save' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || title.text.trim().isEmpty) return;
    await save({
      'title': title.text.trim(),
      'kind': kind,
      'body': body.text.trim(),
      'link': link.text.trim(),
      if (existing == null) 'created_at': DateTime.now().toIso8601String(),
    });
    await _load();
  }

  Future<void> _addMaterial(Module module) => _materialDialog(
        'Material · ${module.title}',
        (values) => Db.insert('materials', {...values, 'module_id': module.id}),
      );

  Future<void> _editMaterial(Module module, TblMaterial mat) => _materialDialog(
        'Edit material · ${module.title}',
        (values) => Db.update('materials', values, where: 'id = ?', whereArgs: [mat.id]),
        existing: mat,
      );

  /// Material that belongs to one session, listed and edited from the module.
  Future<void> _sessionMaterials(TblSession sess) async {
    var list = await Db.sessionMaterials(sess.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          scrollable: true,
          title: Text('Material · ${sess.title}'),
          content: DialogBody(
            maxWidth: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${list.length} item${list.length == 1 ? '' : 's'} for this session only',
                    style: const TextStyle(fontSize: 12, color: T.muted)),
                const SizedBox(height: 10),
                if (list.isEmpty)
                  const EmptyState(
                    icon: Icons.description_outlined,
                    title: 'No material yet',
                    text: 'Anything you add here is for this session; module material stays on the module.',
                  )
                else
                  for (final mat in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Icon(mat.kind == 'link' ? Icons.link : Icons.description_outlined, size: 16, color: T.muted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(mat.title, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w500, color: T.inkSoft)),
                                Text(mat.kind == 'link' ? mat.link : mat.body,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11.5, color: T.muted)),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Edit material',
                            onPressed: () async {
                              await _materialDialog(
                                'Edit material · ${sess.title}',
                                (values) => Db.update('session_materials', values, where: 'id = ?', whereArgs: [mat.id]),
                                existing: mat,
                              );
                              list = await Db.sessionMaterials(sess.id);
                              if (ctx.mounted) setSt(() {});
                            },
                            icon: const Icon(Icons.edit_outlined, size: 17, color: T.faint),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            onPressed: () async {
                              await Db.delete('session_materials', where: 'id = ?', whereArgs: [mat.id]);
                              list = await Db.sessionMaterials(sess.id);
                              if (ctx.mounted) setSt(() {});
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
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            FilledButton.icon(
              onPressed: () async {
                await _materialDialog(
                  'Material · ${sess.title}',
                  (values) => Db.insert('session_materials', {...values, 'session_id': sess.id}),
                );
                list = await Db.sessionMaterials(sess.id);
                if (ctx.mounted) setSt(() {});
              },
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add material'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    final c = widget.course;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Courses & materials',
          subtitle: c == null ? 'Create the course first' : '${c.code} · ${c.name}',
          actions: [
            if (c != null) ...[
              OutlinedButton.icon(onPressed: () => _editCourse(c), icon: const Icon(Icons.edit_outlined, size: 17), label: const Text('Edit course')),
              const SizedBox(width: 10),
            ],
            FilledButton.icon(onPressed: () => _editCourse(), icon: const Icon(Icons.add, size: 18), label: const Text('New course')),
          ],
        ),
        AppCard(
          title: 'All courses',
          subtitle: '${_courses.length} in this database · tap a course to open its modules',
          child: Column(
            children: [
              for (final course in _courses) _courseCard(course, course.id == c?.id),
              if (_courses.isEmpty) const EmptyState(icon: Icons.school_outlined, title: 'No courses', text: 'Add your first course.'),
            ],
          ),
        ),
      ],
    );
  }

  /// One course, with its modules folded underneath when it is open.
  Widget _courseCard(Course course, bool selected) {
    final open = _expanded.contains(course.id);
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: selected ? T.indigoSoft : const Color(0xFFF9FAFD),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? const Color(0xFFD6D9FA) : T.borderSoft),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => _toggleCourse(course),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                child: Row(
                  children: [
                    Icon(open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right, size: 20, color: T.muted),
                    const SizedBox(width: 6),
                    Avatar(course.code.isEmpty ? 'C' : course.code.substring(0, 1)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${course.code} · ${course.name}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: T.ink)),
                          Text(
                            [
                              if (course.term.trim().isNotEmpty) course.term,
                              '${_moduleTotals[course.id] ?? (_courseModules[course.id] ?? const <Module>[]).length} modules',
                            ].join(' · '),
                            style: const TextStyle(fontSize: 11.5, color: T.muted),
                          ),
                        ],
                      ),
                    ),
                    if (selected) const Pill('Selected', color: T.indigo, bg: Colors.white),
                    IconButton(
                      tooltip: 'Edit course',
                      onPressed: () => _editCourse(course),
                      icon: const Icon(Icons.edit_outlined, size: 17, color: T.muted),
                    ),
                    IconButton(
                      tooltip: 'Delete course',
                      onPressed: () => _deleteCourse(course),
                      icon: const Icon(Icons.delete_outline, size: 17, color: T.muted),
                    ),
                  ],
                ),
              ),
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: _modulesArea(course),
              ),
          ],
        ),
      ),
    );
  }

  Widget _modulesArea(Course course) {
    final mods = _courseModules[course.id];
    if (mods == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Text('Loading modules…', style: TextStyle(fontSize: 12, color: T.muted)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Modules & materials', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.inkSoft)),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _addModule(course.id),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Module'),
            ),
          ],
        ),
        for (final m in mods) _moduleCard(m),
        if (mods.isEmpty)
          const EmptyState(icon: Icons.folder_outlined, title: 'No modules', text: 'Add a module, then add its material.'),
      ],
    );
  }

  Widget _moduleCard(Module m) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: T.borderSoft)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.folder_outlined, size: 18, color: T.indigo),
              const SizedBox(width: 8),
              Expanded(child: Text(m.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: T.ink))),
              IconButton(
                tooltip: 'Edit module',
                onPressed: () => _editModule(m),
                icon: const Icon(Icons.edit_outlined, size: 17, color: T.muted),
              ),
            ],
          ),
          Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => _moduleStudents(m),
                icon: const Icon(Icons.groups_2_outlined, size: 16),
                label: Text('Students (${_moduleCounts[m.id] ?? 0})'),
              ),
              TextButton.icon(
                onPressed: () => _moduleSessions(m),
                icon: const Icon(Icons.play_circle_outline, size: 16),
                label: Text('Sessions (${_sessionCounts[m.id] ?? 0})'),
              ),
              TextButton.icon(onPressed: () => _addMaterial(m), icon: const Icon(Icons.add, size: 16), label: const Text('Material')),
              if ((_moduleMarks[m.id] ?? 0) > 0)
                Pill('${_marks(_moduleMarks[m.id]!)} marks', color: T.teal, bg: T.tealSoft, icon: Icons.straighten),
            ],
          ),
          for (final sess in (_sessionsByModule[m.id] ?? const <TblSession>[]))
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFD),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: T.borderSoft),
              ),
              child: Row(
                children: [
                  const Icon(Icons.event_note_outlined, size: 16, color: T.indigo),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sess.title, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w600, color: T.inkSoft)),
                        Text('${sess.date} · code ${sess.code}', style: const TextStyle(fontSize: 11.5, color: T.muted)),
                      ],
                    ),
                  ),
                  Pill.sessionState(sess.status),
                  TextButton.icon(
                    onPressed: () => _sessionMaterials(sess),
                    icon: const Icon(Icons.description_outlined, size: 15),
                    label: Text('Material (${_sessionMaterialCounts[sess.id] ?? 0})'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => SessionStartPage(sessionId: sess.id)))
                        .then((_) => _load()),
                    child: const Text('Open'),
                  ),
                ],
              ),
            ),
          for (final mat in (_materials[m.id] ?? const <TblMaterial>[]))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Icon(mat.kind == 'link' ? Icons.link : Icons.description_outlined, size: 16, color: T.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(mat.title, style: const TextStyle(fontSize: 12.8, color: T.inkSoft, fontWeight: FontWeight.w500)),
                        if (mat.kind == 'link')
                          Text(mat.link, style: const TextStyle(fontSize: 11.5, color: T.indigo), overflow: TextOverflow.ellipsis)
                        else
                          Text(mat.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: T.muted)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit material',
                    onPressed: () => _editMaterial(m, mat),
                    icon: const Icon(Icons.edit_outlined, size: 17, color: T.faint),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: () async {
                      await Db.delete('materials', where: 'id = ?', whereArgs: [mat.id]);
                      await _load();
                    },
                    icon: const Icon(Icons.delete_outline, size: 17, color: T.faint),
                  ),
                ],
              ),
            ),
          if ((_materials[m.id] ?? const []).isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('No material yet.', style: TextStyle(fontSize: 11.5, color: T.faint)),
            ),
        ],
      ),
    );
  }
}
