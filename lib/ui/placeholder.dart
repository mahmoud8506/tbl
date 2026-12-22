import 'package:flutter/material.dart';

import '../theme.dart';
import 'widgets.dart';

class PlaceholderPage extends StatelessWidget {
  final String title;
  final String text;
  final IconData icon;
  const PlaceholderPage({super.key, required this.title, required this.text, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: title),
        AppCard(
          child: EmptyState(icon: icon, title: 'Being built', text: text),
        ),
        const SizedBox(height: 14),
        const Text('This screen is next in the build queue.', style: TextStyle(fontSize: 12, color: T.faint)),
      ],
    );
  }
}
