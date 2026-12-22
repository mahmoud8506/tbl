import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'session_page.dart';
import 'widgets.dart';

/// The screen a session opens on: what the session is and the steps in order
/// with their times, before anything starts.
class SessionStartPage extends StatefulWidget {
  final int sessionId;
  const SessionStartPage({super.key, required this.sessionId});

  @override
  State<SessionStartPage> createState() => _SessionStartPageState();
}

class _SessionStartPageState extends State<SessionStartPage> {
  TblSession? _session;
  List<SessionStep> _steps = const [];
  int _students = 0;
  int _teams = 0;
  int _questions = 0;
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final session = await Db.session(widget.sessionId);
      if (session == null) {
        if (mounted) setState(() { _err = 'Session ${widget.sessionId} is not in the database.'; _loading = false; });
        return;
      }
      final steps = await Db.steps(widget.sessionId);
      final students = await Db.count('SELECT COUNT(*) FROM attendance WHERE session_id = ?', [widget.sessionId]);
      final teams = await Db.count('SELECT COUNT(*) FROM teams WHERE session_id = ?', [widget.sessionId]);
      final questions = await Db.count('SELECT COUNT(*) FROM session_questions WHERE session_id = ?', [widget.sessionId]);
      if (!mounted) return;
      setState(() {
        _session = session;
        _steps = steps;
        _students = students;
        _teams = teams;
        _questions = questions;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  int get _totalMinutes => _steps.fold(0, (sum, s) => sum + s.durationMin);

  String _hint(String kind) => switch (kind) {
        'irat' => 'Each student answers on their own',
        'trat' => 'The team answers together',
        'clarify' => 'Discuss the answers that were missed',
        'application' => 'Apply the material to a case',
        'peer' => 'Rate how each teammate contributed',
        'wrap' => 'Summary and report',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(backgroundColor: T.canvas, body: LoadingPane());
    if (_err != null) {
      return Scaffold(
        backgroundColor: T.canvas,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AppCard(child: ErrorPane(_err!, onRetry: _load)),
          ),
        ),
      );
    }
    final s = _session;
    return Scaffold(
      backgroundColor: T.canvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: T.ink), onPressed: () => Navigator.pop(context)),
        title: const Text('Session overview', style: TextStyle(color: T.ink, fontSize: 15.5, fontWeight: FontWeight.w600)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  title: s?.title ?? 'Session',
                  subtitle: '${s?.date ?? ''} · code ${s?.code ?? ''}',
                  trailing: s == null ? null : Pill.status(s.status),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Pill('$_students checked in', color: T.green, bg: T.greenSoft, icon: Icons.how_to_reg_outlined),
                          Pill('$_teams teams', color: T.indigo, bg: T.indigoSoft, icon: Icons.diversity_3_outlined),
                          Pill('$_questions questions', color: T.teal, bg: T.tealSoft, icon: Icons.quiz_outlined),
                          Pill('$_totalMinutes minutes', color: T.amber, bg: T.amberSoft, icon: Icons.timer_outlined),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: s == null
                            ? null
                            : () async {
                                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionRunPage(sessionId: s.id)));
                                await _load();
                              },
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Start the session'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AppCard(
                  title: 'Steps',
                  subtitle: 'In order, with the time for each one',
                  child: Column(
                    children: [
                      for (var i = 0; i < _steps.length; i++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9FAFD),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: T.borderSoft),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: T.indigoSoft, borderRadius: BorderRadius.circular(8)),
                                child: Text('${i + 1}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: T.indigo)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_steps[i].title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.ink)),
                                    Text(_hint(_steps[i].kind), style: const TextStyle(fontSize: 11.5, color: T.muted)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text('${_steps[i].durationMin} min', style: const TextStyle(fontSize: 11.5, color: T.muted)),
                            ],
                          ),
                        ),
                      if (_steps.isEmpty) const Text('This session has no steps yet.', style: TextStyle(fontSize: 12.5, color: T.muted)),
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
