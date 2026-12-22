import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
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
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final courses = await Db.courses();
    final modules = widget.course == null ? <Module>[] : await Db.modules(widget.course!.id);
    final materials = <int, List<TblMaterial>>{};
    for (final m in modules) {
      materials[m.id] = await Db.materials(m.id);
    }
    if (!mounted) return;
    setState(() {
      _courses = courses;
      _modules = modules;
      _materials = materials;
      _loading = false;
    });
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
        title: const Text('New module'),
        content: SizedBox(width: 380, child: TextField(controller: title, decoration: field('Module title'))),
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

  Future<void> _addMaterial(Module module) async {
    final title = TextEditingController();
    final body = TextEditingController();
    final link = TextEditingController();
    var kind = 'note';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Material · ${module.title}'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: title, decoration: field('Title')),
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
    await Db.insert('materials', {
      'module_id': module.id,
      'title': title.text.trim(),
      'kind': kind,
      'body': body.text.trim(),
      'link': link.text.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator()));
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
                            TextButton.icon(onPressed: () => _addMaterial(m), icon: const Icon(Icons.add, size: 16), label: const Text('Material')),
                          ],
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
