import 'package:flutter/material.dart';

import '../theme.dart';

/// Student side: join with a session code, answer, then see the result.
/// The full flow is being built; the join screen already works.
class StudentJoinPage extends StatefulWidget {
  const StudentJoinPage({super.key});

  @override
  State<StudentJoinPage> createState() => _StudentJoinPageState();
}

class _StudentJoinPageState extends State<StudentJoinPage> {
  final _code = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.canvas,
      appBar: AppBar(backgroundColor: Colors.white, elevation: 0, title: const Text('Join a session', style: TextStyle(color: T.ink, fontSize: 16, fontWeight: FontWeight.w600))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: T.border)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Session code', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.inkSoft)),
                const SizedBox(height: 6),
                TextField(controller: _code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(hintText: 'e.g. CMS241')),
                const SizedBox(height: 14),
                const Text('Your name', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: T.inkSoft)),
                const SizedBox(height: 6),
                TextField(controller: _name, decoration: const InputDecoration(hintText: 'As registered in the course')),
                const SizedBox(height: 18),
                FilledButton(onPressed: () {}, child: const Text('Continue')),
                const SizedBox(height: 10),
                const Text('The answering and result screens are next in the build.', style: TextStyle(fontSize: 11.5, color: T.faint), textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
