import 'package:flutter/material.dart';

import '../theme.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsets padding;
  final EdgeInsets headerPadding;

  const AppCard({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 20),
    this.headerPadding = const EdgeInsets.fromLTRB(20, 18, 20, 0),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: T.card,
        borderRadius: T.cardRadius,
        border: Border.all(color: T.border),
        boxShadow: T.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: headerPadding,
              child: LayoutBuilder(builder: (context, c) {
                final heading = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title!, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: T.ink)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(subtitle!, style: const TextStyle(fontSize: 12.5, color: T.muted)),
                    ],
                  ],
                );
                if (trailing == null) return heading;
                if (c.maxWidth < 520) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [heading, const SizedBox(height: 10), trailing!],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Expanded(child: heading), trailing!],
                );
              }),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: T.ink, letterSpacing: -0.4)),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle!, style: const TextStyle(fontSize: 13, color: T.muted)),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: LayoutBuilder(builder: (context, c) {
        if (actions.isEmpty) return heading;
        // On a phone the buttons go under the title instead of squeezing it to
        // one letter per line.
        if (c.maxWidth < 640) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading,
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [Expanded(child: heading), ...actions],
        );
      }),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final Color bg;
  final IconData? icon;
  final bool small;
  const Pill(this.text, {super.key, this.color = T.indigo, this.bg = T.indigoSoft, this.icon, this.small = false});

  factory Pill.type(String type) => switch (type) {
        'mcq' => const Pill('MCQ', color: T.indigo, bg: T.indigoSoft),
        'tf' => const Pill('True / False', color: T.teal, bg: T.tealSoft),
        'essay' => const Pill('Essay', color: T.amber, bg: T.amberSoft),
        _ => Pill(type),
      };

  /// The three states a session can be in, in the words the teacher uses.
  factory Pill.sessionState(String status) => switch (status) {
        'live' => const Pill('In progress', color: T.green, bg: T.greenSoft, icon: Icons.radio_button_checked),
        'done' => const Pill('Finished', color: T.muted, bg: Color(0xFFF1F2F6)),
        _ => const Pill('Not started', color: T.indigo, bg: T.indigoSoft),
      };

  factory Pill.status(String status) => switch (status) {
        'live' => const Pill('Live', color: T.green, bg: T.greenSoft, icon: Icons.radio_button_checked),
        'done' => const Pill('Completed', color: T.muted, bg: Color(0xFFF1F2F6)),
        _ => const Pill('Planned', color: T.indigo, bg: T.indigoSoft),
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 7 : 9, vertical: small ? 2.5 : 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: small ? 11 : 13, color: color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(color: color, fontSize: small ? 10.5 : 11.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final IconData icon;
  final Color accent;
  final Color accentBg;
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.sub,
    this.accent = T.indigo,
    this.accentBg = T.indigoSoft,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: accentBg, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: accent, size: 21),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: T.ink, letterSpacing: -0.5)),
                const SizedBox(height: 2),
                Text(label, style: const TextStyle(fontSize: 12.5, color: T.muted)),
                if (sub != null) ...[
                  const SizedBox(height: 2),
                  Text(sub!, style: const TextStyle(fontSize: 11.5, color: T.faint)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? text;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(color: T.indigoSoft, shape: BoxShape.circle),
            child: Icon(icon, color: T.indigo, size: 24),
          ),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: T.ink)),
          if (text != null) ...[
            const SizedBox(height: 4),
            Text(text!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: T.muted)),
          ],
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  final String initials;
  final Color color;
  final double size;
  const Avatar(this.initials, {super.key, this.color = T.indigo, this.size = 34});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Text(initials, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: size * 0.36)),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: T.faint, letterSpacing: 0.8)),
      );
}

Future<bool> confirmDialog(BuildContext context, String title, String text, {String yes = 'Delete'}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: T.red),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return res ?? false;
}

InputDecoration field(String label, {String? hint, Widget? suffix}) => InputDecoration(labelText: label, hintText: hint, suffixIcon: suffix);


/// One loading look for every screen, so a slow query never shows a bare
/// spinner in an empty pane.
/// A dialog body that fits the phone first: it never grows wider than the
/// screen allows, so a dialog designed for the desktop still works with a
/// finger on a narrow phone.
class DialogBody extends StatelessWidget {
  final double maxWidth;
  final Widget child;
  const DialogBody({super.key, required this.child, this.maxWidth = 460});

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size.width;
    final available = screen - 80 < 240 ? 240.0 : screen - 80;
    return SizedBox(width: available < maxWidth ? available : maxWidth, child: child);
  }
}

class LoadingPane extends StatelessWidget {
  final String label;
  const LoadingPane({super.key, this.label = 'Loading…'});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 56),
        child: Column(
          children: [
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2)),
            const SizedBox(height: 12),
            Text(label, style: const TextStyle(fontSize: 12.5, color: T.muted)),
          ],
        ),
      );
}

/// Shown when a screen's data could not be read. Always offers a retry, so a
/// failed query never leaves the screen on a spinner.
class ErrorPane extends StatelessWidget {
  final String error;
  final Future<void> Function()? onRetry;
  const ErrorPane(this.error, {super.key, this.onRetry});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(color: T.redSoft, shape: BoxShape.circle),
              child: const Icon(Icons.error_outline, color: T.red, size: 24),
            ),
            const SizedBox(height: 12),
            const Text('Could not load this screen', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: T.ink)),
            const SizedBox(height: 6),
            SelectableText(error, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: T.muted)),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(onPressed: () => onRetry!(), icon: const Icon(Icons.refresh, size: 16), label: const Text('Try again')),
            ],
          ],
        ),
      );
}
