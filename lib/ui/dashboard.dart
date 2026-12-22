import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'session_start.dart';
import 'widgets.dart';

class DashboardPage extends StatefulWidget {
  final Course? course;
  final void Function(int) onNavigate;
  const DashboardPage({super.key, this.course, required this.onNavigate});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  Map<String, int> _stats = {};
  List<TblSession> _sessions = const [];
  List<Module> _modules = const [];
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DashboardPage old) {
    super.didUpdateWidget(old);
    if (old.course?.id != widget.course?.id) _load();
  }

  Future<void> _load() async {
    try {
      final c = widget.course;
      if (c == null) {
        setState(() => _loading = false);
        return;
      }
      final stats = <String, int>{};
      stats['students'] = await Db.count('SELECT COUNT(*) FROM enrollments WHERE course_id = ?', [c.id]);
      stats['sessions'] = await Db.count('SELECT COUNT(*) FROM sessions WHERE course_id = ?', [c.id]);
      stats['questions'] = await Db.count('SELECT COUNT(*) FROM questions WHERE course_id = ?', [c.id]);
      stats['modules'] = await Db.count('SELECT COUNT(*) FROM modules WHERE course_id = ?', [c.id]);
      final sessions = await Db.sessions(courseId: c.id);
      final modules = await Db.modules(c.id);
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _sessions = sessions;
        _modules = modules;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    if (c == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHeader(title: 'Dashboard'),
          AppCard(child: EmptyState(icon: Icons.school_outlined, title: 'No course yet', text: 'Create a course to start building sessions.')),
        ],
      );
    }
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    final next = _sessions.isEmpty ? null : _sessions.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Dashboard',
          subtitle: '${c.code} · ${c.name}${c.term.isEmpty ? '' : ' · ${c.term}'}',
          actions: [
            FilledButton.icon(
              onPressed: _sessions.isEmpty
                  ? () => widget.onNavigate(4)
                  : () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => SessionStartPage(sessionId: _sessions.first.id)))
                      .then((_) => _load()),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Open session'),
            ),
          ],
        ),
        LayoutBuilder(builder: (context, cons) {
          final cards = [
            StatCard(label: 'Students', value: '${_stats['students'] ?? 0}', icon: Icons.groups_2_outlined),
            StatCard(label: 'Sessions', value: '${_stats['sessions'] ?? 0}', icon: Icons.play_circle_outline, accent: T.teal, accentBg: T.tealSoft),
            StatCard(label: 'Questions', value: '${_stats['questions'] ?? 0}', icon: Icons.quiz_outlined, accent: T.amber, accentBg: T.amberSoft),
            StatCard(label: 'Modules', value: '${_stats['modules'] ?? 0}', icon: Icons.menu_book_outlined, accent: const Color(0xFFDB2777), accentBg: const Color(0xFFFCE8F3)),
          ];
          final perRow = cons.maxWidth > 1000 ? 4 : (cons.maxWidth > 620 ? 2 : 1);
          final rows = <Widget>[];
          for (var i = 0; i < cards.length; i += perRow) {
            final slice = cards.sublist(i, (i + perRow).clamp(0, cards.length));
            rows.add(Row(
              children: [
                for (var j = 0; j < slice.length; j++) ...[
                  Expanded(child: slice[j]),
                  if (j != slice.length - 1) const SizedBox(width: 14),
                ],
              ],
            ));
            if (i + perRow < cards.length) rows.add(const SizedBox(height: 14));
          }
          return Column(children: rows);
        }),
        const SizedBox(height: 18),
        LayoutBuilder(builder: (context, cons) {
          final wide = cons.maxWidth > 900;
          final left = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                title: next == null ? 'No session yet' : next.title,
                subtitle: next == null ? 'Create a session to run the readiness tests' : '${next.date} · code ${next.code}',
                trailing: next == null ? null : Pill.status(next.status),
                child: next == null
                    ? EmptyState(icon: Icons.event_outlined, title: 'Nothing scheduled', text: 'A session holds the iRAT, tRAT, application and peer steps.')
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Steps', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: T.faint, letterSpacing: 0.6)),
                          const SizedBox(height: 10),
                          _StepsPreview(sessionId: next.id),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              FilledButton.icon(
                                onPressed: () => Navigator.of(context)
                                    .push(MaterialPageRoute(builder: (_) => SessionStartPage(sessionId: next.id)))
                                    .then((_) => _load()),
                                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                                label: const Text('Run session'),
                              ),
                              const SizedBox(width: 10),
                              OutlinedButton.icon(
                                onPressed: () => widget.onNavigate(3),
                                icon: const Icon(Icons.diversity_3_outlined, size: 17),
                                label: const Text('Teams'),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 16),
              AppCard(
                title: 'Course outline',
                subtitle: '${_modules.length} modules',
                trailing: TextButton(onPressed: () => widget.onNavigate(1), child: const Text('Open')),
                child: Column(
                  children: [
                    for (final m in _modules)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(color: T.indigo, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(m.title, style: const TextStyle(fontSize: 13, color: T.inkSoft))),
                          ],
                        ),
                      ),
                    if (_modules.isEmpty) const Text('No modules yet.', style: TextStyle(fontSize: 12.5, color: T.muted)),
                  ],
                ),
              ),
            ],
          );
          final right = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                title: 'Sessions',
                subtitle: 'Newest first',
                child: Column(
                  children: [
                    for (final s in _sessions.take(6))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(s.title, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w600, color: T.ink)),
                                  Text(s.date, style: const TextStyle(fontSize: 11.5, color: T.faint)),
                                ],
                              ),
                            ),
                            Pill.status(s.status),
                          ],
                        ),
                      ),
                    if (_sessions.isEmpty) const Text('No sessions yet.', style: TextStyle(fontSize: 12.5, color: T.muted)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AppCard(
                title: 'Quick actions',
                child: Column(
                  children: [
                    _Quick(icon: Icons.groups_2_outlined, text: 'Students & attendance', onTap: () => widget.onNavigate(2)),
                    _Quick(icon: Icons.quiz_outlined, text: 'Question bank', onTap: () => widget.onNavigate(5)),
                    _Quick(icon: Icons.insights_outlined, text: 'Results', onTap: () => widget.onNavigate(6)),
                  ],
                ),
              ),
            ],
          );
          return wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 3, child: left),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: right),
                ])
              : Column(children: [left, const SizedBox(height: 16), right]);
        }),
      ],
    );
  }
}

class _StepsPreview extends StatefulWidget {
  final int sessionId;
  const _StepsPreview({required this.sessionId});

  @override
  State<_StepsPreview> createState() => _StepsPreviewState();
}

class _StepsPreviewState extends State<_StepsPreview> {
  List<SessionStep> _steps = const [];

  @override
  void initState() {
    super.initState();
    Db.steps(widget.sessionId).then((v) {
      if (mounted) setState(() => _steps = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_steps.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final s in _steps)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: const Color(0xFFF7F8FC), borderRadius: BorderRadius.circular(8), border: Border.all(color: T.border)),
            child: Text('${s.title} · ${s.durationMin} min', style: const TextStyle(fontSize: 11.5, color: T.inkSoft)),
          ),
      ],
    );
  }
}

class _Quick extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback onTap;
  const _Quick({required this.icon, required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 17, color: T.indigo),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12.8, color: T.inkSoft))),
            const Icon(Icons.chevron_right, size: 16, color: T.faint),
          ],
        ),
      ),
    );
  }
}
