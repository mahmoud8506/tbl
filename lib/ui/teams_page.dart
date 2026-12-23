import 'dart:math';

import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../pdf.dart';
import '../save_file.dart';
import '../theme.dart';
import 'widgets.dart';

class TeamsPage extends StatefulWidget {
  final Course? course;
  const TeamsPage({super.key, this.course});

  @override
  State<TeamsPage> createState() => _TeamsPageState();
}

class _TeamsPageState extends State<TeamsPage> {
  List<TblSession> _sessions = const [];
  TblSession? _session;
  List<Student> _students = const [];
  Set<int> _attended = {};
  List<Team> _teams = const [];
  Map<int, List<Student>> _members = {};
  int _size = 4;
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
      final students = await Db.courseStudents(c.id);
      final attended = session == null ? <int>{} : await Db.attendees(session.id);
      final teams = session == null ? <Team>[] : await Db.teams(session.id);
      // One query for every team's members instead of one per team.
      final members = await Db.teamMembersFor(teams.map((t) => t.id));
      if (!mounted) return;
      setState(() {
        _sessions = sessions;
        _session = session;
        _students = students;
        _attended = attended;
        _teams = teams;
        _members = members;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  /// Teams can be formed on any day, from the students who checked in or from
  /// the whole course roster, so a session's teams can be ready before it runs.
  Future<void> _formTeams() async {
    final s = _session;
    if (s == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Create a session first.')));
      return;
    }
    var useRoster = _attended.isEmpty;
    var size = _size;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final pool = useRoster ? _students : _students.where((st) => _attended.contains(st.id)).toList();
          final teams = (pool.length / size).ceil();
          return AlertDialog(
            title: const Text('Form teams'),
            content: DialogBody(
              maxWidth: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Who goes into the draw?', style: TextStyle(fontSize: 12.5, color: T.muted)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text('Checked in (${_attended.length})'),
                        selected: !useRoster,
                        onSelected: (_) => setSt(() => useRoster = false),
                      ),
                      ChoiceChip(
                        label: Text('Whole course (${_students.length})'),
                        selected: useRoster,
                        onSelected: (_) => setSt(() => useRoster = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text('Students per team', style: TextStyle(fontSize: 12.5, color: T.inkSoft)),
                      const Spacer(),
                      SizedBox(
                        width: 90,
                        child: DropdownButtonFormField<int>(
                          initialValue: size,
                          decoration: const InputDecoration(labelText: 'Size'),
                          items: [for (final n in [2, 3, 4, 5, 6]) DropdownMenuItem(value: n, child: Text('$n'))],
                          onChanged: (v) => setSt(() => size = v ?? 4),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${pool.length} students -> $teams teams. Males stay with males and females with females. '
                    'Teams already formed for this session are replaced.',
                    style: const TextStyle(fontSize: 12, color: T.muted),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: pool.isEmpty ? null : () => Navigator.pop(ctx, true), child: const Text('Form teams')),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    _size = size;
    final pool = useRoster ? _students : _students.where((st) => _attended.contains(st.id)).toList();
    if (pool.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No students to draw from.')));
      return;
    }
    for (final t in _teams) {
      await Db.delete('teams', where: 'id = ?', whereArgs: [t.id]);
    }
    final males = pool.where((e) => e.gender != 'F').toList()..shuffle(Random());
    final females = pool.where((e) => e.gender == 'F').toList()..shuffle(Random());
    final groups = <List<Student>>[];
    for (final group in [males, females]) {
      for (var i = 0; i < group.length; i += size) {
        groups.add(group.sublist(i, min(i + size, group.length)));
      }
    }
    const colors = ['#4F46E5', '#0D9488', '#DB2777', '#F59E0B', '#2563EB', '#7C3AED'];
    for (var i = 0; i < groups.length; i++) {
      final id = await Db.insert('teams', {
        'session_id': s.id,
        'name': 'Team ${String.fromCharCode(65 + i)}',
        'color': colors[i % colors.length],
        'created_at': DateTime.now().toIso8601String(),
      });
      for (final st in groups[i]) {
        await Db.insert('team_members', {'team_id': id, 'student_id': st.id});
      }
    }
    await _load();
    // The sheet goes out the moment the teams exist.
    await _exportPdf(automatic: true);
  }

  /// A team made by hand, for the cases the random draw cannot cover.
  Future<void> _newTeam() async {
    final s = _session;
    if (s == null) return;
    final name = TextEditingController(text: 'Team ${String.fromCharCode(65 + _teams.length)}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('New team'),
          content: DialogBody(
            maxWidth: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(controller: name, autofocus: true, onChanged: (_) => setLocal(() {}), decoration: field('Team name')),
                const SizedBox(height: 10),
                const Text('Students are added to the team from its card afterwards.', style: TextStyle(fontSize: 11.5, color: T.muted)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: name.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('Create team'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    const colors = ['#4F46E5', '#0D9488', '#DB2777', '#F59E0B', '#2563EB', '#7C3AED'];
    await Db.insert('teams', {
      'session_id': s.id,
      'name': name.text.trim(),
      'color': colors[_teams.length % colors.length],
      'created_at': DateTime.now().toIso8601String(),
    });
    await _load();
  }

  /// Delete a team, saying what goes with it. The students stay in the course.
  Future<void> _deleteTeam(Team t) async {
    final members = (_members[t.id] ?? const <Student>[]).length;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${t.name}?'),
        content: Text(
          members == 0
              ? 'This team has no members. Deleting it cannot be undone.'
              : 'Its $members member(s) stay in the course and in the session, they just leave this team. Any team answers recorded for it are deleted. This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB4232B)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete team'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await Db.delete('teams', where: 'id = ?', whereArgs: [t.id]);
    await _load();
  }

  /// Every team with its members, as a PDF.
  Future<void> _exportPdf({bool automatic = false}) async {
    final s = _session;
    if (s == null || _teams.isEmpty) {
      if (!automatic) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Form teams first.')));
      }
      return;
    }
    final total = _teams.fold<int>(0, (a, t) => a + (_members[t.id]?.length ?? 0));
    final pdf = PdfDoc(title: 'TBL teams');
    pdf.heading('Teams');
    pdf.text('${widget.course?.code ?? ''} - ${widget.course?.name ?? ''}');
    pdf.text('${s.title} - ${s.date}');
    pdf.muted('${_teams.length} teams - $total students - printed ${DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ')}');
    for (final t in _teams) {
      final list = _members[t.id] ?? const <Student>[];
      pdf.rule();
      pdf.subheading('${t.name} - ${list.length} members');
      for (var i = 0; i < list.length; i++) {
        final st = list[i];
        pdf.text('${i + 1}. ${st.name}${st.number.isEmpty ? '' : '  (${st.number})'}', indent: 12);
      }
      pdf.gap(6);
    }
    final where = await saveBytes('TBL-teams-${s.date}.pdf', pdf.build(), mime: 'application/pdf');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(automatic ? 'Teams formed. PDF saved to $where' : 'Teams PDF saved to $where')),
    );
  }

  /// The teacher names the teams himself; anything he types is kept as is, so
  /// Arabic names work and print on the answer sheets.
  Future<void> _renameTeam(Team team) async {
    final name = TextEditingController(text: team.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Team name'),
        content: DialogBody(
          maxWidth: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: field('Name', hint: 'Team A, تيم الأمل, Team Life'),
                onSubmitted: (_) => Navigator.pop(ctx, true),
              ),
              const SizedBox(height: 8),
              const Text('This name shows to the students and prints on their answer sheets.',
                  style: TextStyle(fontSize: 11.5, color: T.muted)),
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
    final value = name.text.trim();
    if (value.isEmpty) return;
    await Db.update('teams', {'name': value}, where: 'id = ?', whereArgs: [team.id]);
    await _load();
  }

  Future<void> _move(Student student, int? teamId) async {
    for (final t in _teams) {
      await Db.delete('team_members', where: 'team_id = ? AND student_id = ?', whereArgs: [t.id, student.id]);
    }
    if (teamId != null) {
      await Db.insert('team_members', {'team_id': teamId, 'student_id': student.id});
    }
    await _load();
  }

  Color _hex(String hex) {
    final v = hex.replaceAll('#', '');
    return Color(int.parse('FF$v', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    if (widget.course == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PageHeader(title: 'Teams'),
        AppCard(child: EmptyState(icon: Icons.diversity_3_outlined, title: 'No course selected', text: 'Create a course first.')),
      ]);
    }
    final teamOf = <int, int>{};
    _members.forEach((teamId, list) {
      for (final s in list) {
        teamOf[s.id] = teamId;
      }
    });
    final unassigned = _students.where((s) => _attended.contains(s.id) && !teamOf.containsKey(s.id)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Teams',
          subtitle: _session == null ? 'No session yet' : '${_session!.title} · ${_attended.length} checked in',
          actions: [
            SizedBox(
              width: 90,
              child: DropdownButtonFormField<int>(
                initialValue: _size,
                decoration: const InputDecoration(labelText: 'Size'),
                items: [for (final n in [3, 4, 5, 6]) DropdownMenuItem(value: n, child: Text('$n'))],
                onChanged: (v) => setState(() => _size = v ?? 4),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(onPressed: () => _exportPdf(), icon: const Icon(Icons.picture_as_pdf_outlined, size: 17), label: const Text('Export PDF')),
            const SizedBox(width: 8),
            OutlinedButton.icon(onPressed: _session == null ? null : _newTeam, icon: const Icon(Icons.group_add_outlined, size: 17), label: const Text('New team')),
            const SizedBox(width: 10),
            FilledButton.icon(onPressed: _formTeams, icon: const Icon(Icons.shuffle, size: 17), label: const Text('Form teams')),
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
        if (_teams.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.diversity_3_outlined,
              title: 'No teams yet',
              text: 'Form teams on any day, from the students who checked in or from the whole course roster.',
            ),
          )
        else
          LayoutBuilder(builder: (context, cons) {
            final cols = cons.maxWidth > 1000 ? 3 : (cons.maxWidth > 640 ? 2 : 1);
            final cards = [
              for (final t in _teams)
                AppCard(
                  title: t.name,
                  subtitle: '${(_members[t.id] ?? const []).length} members',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 12, height: 12, decoration: BoxDecoration(color: _hex(t.color), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Rename team',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _renameTeam(t),
                        icon: const Icon(Icons.edit_outlined, size: 16, color: T.faint),
                      ),
                      IconButton(
                        tooltip: 'Delete team',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _deleteTeam(t),
                        icon: const Icon(Icons.delete_outline, size: 16, color: T.faint),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final s in (_members[t.id] ?? const <Student>[]))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Avatar(s.initials, color: _hex(t.color), size: 28),
                              const SizedBox(width: 8),
                              Expanded(child: Text(s.name, style: const TextStyle(fontSize: 12.5, color: T.inkSoft))),
                              PopupMenuButton<int?>(
                                tooltip: 'Move',
                                icon: const Icon(Icons.more_horiz, size: 16, color: T.faint),
                                onSelected: (v) => _move(s, v),
                                itemBuilder: (ctx) => [
                                  for (final other in _teams)
                                    if (other.id != t.id) PopupMenuItem(value: other.id, child: Text('Move to ${other.name}')),
                                  const PopupMenuItem(value: null, child: Text('Remove from team')),
                                ],
                              ),
                            ],
                          ),
                        ),
                      if ((_members[t.id] ?? const []).isEmpty)
                        const Text('No members', style: TextStyle(fontSize: 11.5, color: T.faint)),
                    ],
                  ),
                ),
            ];
            final rows = <Widget>[];
            for (var i = 0; i < cards.length; i += cols) {
              final slice = cards.sublist(i, min(i + cols, cards.length));
              rows.add(Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var j = 0; j < slice.length; j++) ...[
                    Expanded(child: slice[j]),
                    if (j != slice.length - 1) const SizedBox(width: 14),
                  ],
                ],
              ));
              if (i + cols < cards.length) rows.add(const SizedBox(height: 14));
            }
            return Column(children: rows);
          }),
        if (unassigned.isNotEmpty) ...[
          const SizedBox(height: 16),
          AppCard(
            title: 'Not in a team yet',
            subtitle: '${unassigned.length} checked-in students',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in unassigned)
                  PopupMenuButton<int>(
                    onSelected: (v) => _move(s, v),
                    itemBuilder: (ctx) => [for (final t in _teams) PopupMenuItem(value: t.id, child: Text('Add to ${t.name}'))],
                    child: Chip(label: Text(s.name), avatar: Avatar(s.initials, size: 20)),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
