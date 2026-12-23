import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'courses_page.dart';
import 'dashboard.dart';
import 'questions_page.dart';
import 'results_page.dart';
import 'schedule_page.dart';
import 'session_page.dart';
import 'settings_page.dart';
import 'guide_page.dart';
import 'students_page.dart';
import 'teams_page.dart';
import 'widgets.dart';

/// The teacher console: dark sidebar, white cards on a light canvas.
class AppShell extends StatefulWidget {
  final int initialIndex;
  const AppShell({super.key, this.initialIndex = 0});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index = widget.initialIndex.clamp(0, 9);
  bool _ready = false;
  List<Course> _courses = const [];
  Course? _course;

  static const _items = <List<Object>>[
    ['Dashboard', Icons.space_dashboard_outlined],
    ['Courses & materials', Icons.menu_book_outlined],
    ['Students & attendance', Icons.groups_2_outlined],
    ['Teams', Icons.diversity_3_outlined],
    ['Sessions', Icons.play_circle_outline],
    ['Schedule', Icons.calendar_month_outlined],
    ['Question bank', Icons.quiz_outlined],
    ['Results', Icons.insights_outlined],
    ['Settings', Icons.settings_outlined],
    ['How it works', Icons.help_outline],
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  String? _error;

  Future<void> _load() async {
    try {
      final courses = await Db.courses().timeout(const Duration(seconds: 25));
      if (!mounted) return;
      setState(() {
        _courses = courses;
        // A course can be deleted while it is the one being shown, so keep the
        // current one only if it still exists.
        _course = courses.isEmpty
            ? null
            : (_course != null && courses.any((x) => x.id == _course!.id) ? _course : courses.first);
        _ready = true;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ready = true;
        _error = '${Db.lastError ?? e}';
      });
    }
  }

  Widget _page() {
    final c = _course;
    switch (_index) {
      case 0:
        return DashboardPage(course: c, onNavigate: (i) => setState(() => _index = i));
      case 1:
        return CoursesPage(
          course: c,
          onCoursesChanged: _load,
          onSelectCourse: (id) {
            final match = _courses.where((x) => x.id == id);
            if (match.isEmpty) return;
            setState(() => _course = match.first);
          },
        );
      case 2:
        return StudentsPage(course: c);
      case 3:
        return TeamsPage(course: c);
      case 4:
        return SessionsPage(course: c);
      case 5:
        return SchedulePage(course: c);
      case 6:
        return QuestionBankPage(course: c);
      case 7:
        return ResultsPage(course: c);
      case 9:
        return const GuidePage();
      default:
        return const SettingsPage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 980;
    return Scaffold(
      backgroundColor: T.canvas,
      body: Row(
        children: [
          Container(
            width: wide ? 250 : 76,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [T.sidebarTop, T.sidebarBottom], begin: Alignment.topCenter, end: Alignment.bottomCenter),
            ),
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(wide ? 18 : 14, 20, wide ? 18 : 14, 18),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [Color(0xFF6D5BF6), T.indigo]),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: const Text('T', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
                        if (wide) ...[
                          const SizedBox(width: 10),
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('TBL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16, letterSpacing: 0.2)),
                              Text('Team-based learning', style: TextStyle(color: Color(0xFF9A96C8), fontSize: 10.5)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (wide && _courses.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(color: T.sidebarItem, borderRadius: BorderRadius.circular(10)),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _course?.id,
                            dropdownColor: T.sidebarTop,
                            isExpanded: true,
                            icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white70, size: 18),
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                            items: [for (final c in _courses) DropdownMenuItem(value: c.id, child: Text('${c.code} · ${c.name}', overflow: TextOverflow.ellipsis))],
                            onChanged: (v) => setState(() => _course = _courses.firstWhere((c) => c.id == v)),
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [
                        for (var i = 0; i < _items.length; i++)
                          _NavItem(
                            label: _items[i][0] as String,
                            icon: _items[i][1] as IconData,
                            selected: _index == i,
                            wide: wide,
                            onTap: () => setState(() => _index = i),
                          ),
                      ],
                    ),
                  ),
                  if (wide)
                    const Padding(
                      padding: EdgeInsets.all(14),
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: T.sidebarItem, borderRadius: BorderRadius.all(Radius.circular(12))),
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Icon(Icons.shield_outlined, color: Color(0xFFB9B5E8), size: 16),
                              SizedBox(width: 8),
                              Expanded(child: Text('Data stays on this device', style: TextStyle(color: Color(0xFFB9B5E8), fontSize: 11))),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: wide ? 28 : 16, vertical: 22),
                child: !_ready
                    ? const Padding(padding: EdgeInsets.only(top: 80), child: Center(child: CircularProgressIndicator()))
                    : _error != null
                        ? AppCard(
                            title: 'The database could not be opened',
                            subtitle: 'Your data is safe; the app needs another try',
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SelectableText(_error!, style: const TextStyle(fontSize: 12.5, color: T.red)),
                                const SizedBox(height: 14),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: FilledButton.icon(
                                    onPressed: () {
                                      setState(() {
                                        _ready = false;
                                        _error = null;
                                      });
                                      _load();
                                    },
                                    icon: const Icon(Icons.refresh, size: 17),
                                    label: const Text('Try again'),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextButton(
                                  onPressed: () async {
                                    setState(() {
                                      _ready = false;
                                      _error = null;
                                    });
                                    await Db.resetLocal();
                                    _load();
                                  },
                                  child: const Text('Start fresh (deletes the local database)'),
                                ),
                              ],
                            ),
                          )
                        : _page(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool wide;
  final VoidCallback onTap;
  const _NavItem({required this.label, required this.icon, required this.selected, required this.wide, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? T.indigo : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 0, vertical: 11),
            child: Row(
              mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: selected ? Colors.white : const Color(0xFFB9B5E8)),
                if (wide) ...[
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(color: selected ? Colors.white : const Color(0xFFCFCBF0), fontSize: 12.8, fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
