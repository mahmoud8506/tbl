import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'session_start.dart';
import 'widgets.dart';

class CoursesPage extends StatefulWidget {
  final Course? course;
  final VoidCallback onCoursesChanged;
  const CoursesPage({super.key, this.course, required this.onCoursesChanged});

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
        _sessionCounts = sessions;
        _sessionsByModule = byModule;
        _moduleMarks = marks;
        _sessionMaterialCounts = sessMat;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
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
            content: SizedBox(
              width: 520,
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
      builder: (ctx) => AlertDialog(
        title: Text(course == null ? 'New course' : 'Edit course'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: name, decoration: field('Course name')),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextField(controller: code, decoration: field('Code'))),
                const SizedBox(width: 12),
                Expanded(child: TextField(controller: term, decoration: field('Term'))),
              ]),
              const SizedBox(height: 12),
              TextField(controller: desc, maxLines: 3, decoration: field('Description')),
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

  Future<void> _addModule() async {
    final title = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('New module'),
        content: SizedBox(
          width: 380,
          child: TextField(controller: title, autofocus: true, decoration: field('Module title')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || title.text.trim().isEmpty || widget.course == null) return;
    await Db.insert('modules', {'course_id': widget.course!.id, 'title': title.text.trim(), 'position': _modules.length});
    await _load();
  }

  Future<void> _moduleStudents(Module module) async {
    final course = widget.course;
    if (course == null) return;
    final roster = await Db.courseStudents(course.id);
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
          content: SizedBox(
            width: 460,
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
                      await Db.insert('enrollments', {'course_id': course.id, 'student_id': id});
                      setLocal(() {
                        working.add(id);
                        name.clear();
                        number.clear();
                      });
                      final refreshed = await Db.courseStudents(course.id);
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

  /// One dialog for material, used by both a module and a session.
  Future<void> _materialDialog(String heading, Future<void> Function(Map<String, Object?> values) save) async {
    final title = TextEditingController();
    final body = TextEditingController();
    final link = TextEditingController();
    var kind = 'note';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          scrollable: true,
          title: Text(heading),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: title, autofocus: true, decoration: field('Title')),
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
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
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
      'created_at': DateTime.now().toIso8601String(),
    });
    await _load();
  }

  Future<void> _addMaterial(Module module) => _materialDialog(
        'Material · ${module.title}',
        (values) => Db.insert('materials', {...values, 'module_id': module.id}),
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
          content: SizedBox(
            width: 520,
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
            OutlinedButton.icon(onPressed: () => _editCourse(c), icon: const Icon(Icons.edit_outlined, size: 17), label: const Text('Edit course')),
            const SizedBox(width: 10),
            FilledButton.icon(onPressed: () => _editCourse(), icon: const Icon(Icons.add, size: 18), label: const Text('New course')),
          ],
        ),
        AppCard(
          title: 'All courses',
          subtitle: '${_courses.length} in this database',
          child: Column(
            children: [
              for (final course in _courses)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: course.id == c?.id ? T.indigoSoft : const Color(0xFFF9FAFD),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: course.id == c?.id ? const Color(0xFFD6D9FA) : T.borderSoft),
                  ),
                  child: Row(
                    children: [
                      Avatar(course.code.isEmpty ? 'C' : course.code.substring(0, 1)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${course.code} · ${course.name}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: T.ink)),
                            Text(course.term, style: const TextStyle(fontSize: 11.5, color: T.muted)),
                          ],
                        ),
                      ),
                      if (course.id == c?.id) const Pill('Selected', color: T.indigo, bg: Colors.white),
                    ],
                  ),
                ),
              if (_courses.isEmpty) const EmptyState(icon: Icons.school_outlined, title: 'No courses', text: 'Add your first course.'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (c != null)
          AppCard(
            title: 'Modules & materials',
            subtitle: 'Each module holds the material for its session',
            trailing: FilledButton.icon(onPressed: _addModule, icon: const Icon(Icons.add, size: 17), label: const Text('Module')),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final m in _modules)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFFF9FAFD), borderRadius: BorderRadius.circular(12), border: Border.all(color: T.borderSoft)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.folder_outlined, size: 18, color: T.indigo),
                            const SizedBox(width: 8),
                            Expanded(child: Text(m.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: T.ink))),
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
                        // The module's own sessions, each with its date and state.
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
                  ),
                if (_modules.isEmpty) const EmptyState(icon: Icons.folder_outlined, title: 'No modules', text: 'Add a module, then add its material.'),
              ],
            ),
          ),
      ],
    );
  }
}
