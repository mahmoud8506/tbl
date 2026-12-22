import 'package:flutter/material.dart';

import '../theme.dart';
import 'shell.dart';
import 'student_portal.dart';

/// Entry screen: the teacher opens the console, a student joins a session.
class RoleGate extends StatelessWidget {
  const RoleGate({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.canvas,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF6D5BF6), T.indigo], begin: Alignment.topLeft, end: Alignment.bottomRight),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  alignment: Alignment.center,
                  child: const Text('TBL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20, letterSpacing: -0.5)),
                ),
                const SizedBox(height: 18),
                const Text('Team-based learning', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: T.ink, letterSpacing: -0.6)),
                const SizedBox(height: 6),
                const Text('Sessions, readiness tests, teams and results in one place.', style: TextStyle(fontSize: 13.5, color: T.muted)),
                const SizedBox(height: 28),
                LayoutBuilder(builder: (context, c) {
                  final wide = c.maxWidth > 620;
                  final cards = [
                    _RoleCard(
                      icon: Icons.space_dashboard_outlined,
                      title: 'I am the teacher',
                      text: 'Build courses, run a session, watch teams answer, export results.',
                      button: 'Open the console',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AppShell())),
                    ),
                    _RoleCard(
                      icon: Icons.groups_2_outlined,
                      title: 'I am a student',
                      text: 'Join with the session code, answer the readiness test, rate your team.',
                      button: 'Join a session',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StudentJoinPage())),
                    ),
                  ];
                  return wide
                      ? Row(children: [
                          Expanded(child: cards[0]),
                          const SizedBox(width: 16),
                          Expanded(child: cards[1]),
                        ])
                      : Column(children: [cards[0], const SizedBox(height: 14), cards[1]]);
                }),
                const SizedBox(height: 20),
                const Text('Your data stays on this device in tbl.db', style: TextStyle(fontSize: 12, color: T.faint)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final String button;
  final VoidCallback onTap;
  const _RoleCard({required this.icon, required this.title, required this.text, required this.button, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: T.border),
        boxShadow: T.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: T.indigoSoft, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: T.indigo),
          ),
          const SizedBox(height: 14),
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: T.ink)),
          const SizedBox(height: 6),
          Text(text, style: const TextStyle(fontSize: 13, color: T.muted, height: 1.45)),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: onTap, child: Text(button)),
          ),
        ],
      ),
    );
  }
}
