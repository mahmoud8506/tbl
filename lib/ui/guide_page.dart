import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../guide.dart';
import '../open_url.dart';
import '../save_file.dart';
import '../theme.dart';
import 'widgets.dart';

/// The in-app how-to: what TBL is, how to set a course up, how a session runs,
/// and the videos the ECU module links to.
class GuidePage extends StatelessWidget {
  const GuidePage({super.key});

  Future<void> _savePdf(BuildContext context) async {
    final where = await saveBytes('TBL-how-it-works.pdf', buildGuidePdf(), mime: 'application/pdf');
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Guide saved to $where')));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'How it works',
          subtitle: 'Team-based learning, from setting up a course to the marks at the end',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _savePdf(context),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
              label: const Text('Save as PDF'),
            ),
          ],
        ),
        for (final section in guideSections) ...[
          AppCard(
            title: section.title,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in section.lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Text(line, style: const TextStyle(fontSize: 12.8, color: T.inkSoft, height: 1.45)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        AppCard(
          title: 'Videos',
          subtitle: 'From the ECU team-based learning module',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final v in guideVideos)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFD),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: T.borderSoft),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(v.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: T.ink)),
                      const SizedBox(height: 2),
                      Text(v.note, style: const TextStyle(fontSize: 11.8, color: T.muted)),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: SelectableText(v.url, style: const TextStyle(fontSize: 11.5, color: T.indigo)),
                          ),
                          IconButton(
                            tooltip: 'Copy link',
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: v.url));
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
                            },
                            icon: const Icon(Icons.copy_all_outlined, size: 16, color: T.faint),
                          ),
                          TextButton(
                            onPressed: () async {
                              final opened = await openUrl(v.url);
                              if (!opened && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Copy the link and open it in your browser.')),
                                );
                              }
                            },
                            child: const Text('Open'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
