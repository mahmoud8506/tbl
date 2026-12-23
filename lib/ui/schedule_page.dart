import 'package:flutter/material.dart';

import '../db.dart';
import '../models.dart';
import '../theme.dart';
import 'widgets.dart';

const weekDays = ['Saturday', 'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];

class SchedulePage extends StatefulWidget {
  final Course? course;
  const SchedulePage({super.key, this.course});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  List<Map<String, Object?>> _items = const [];
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await Db.schedule(widget.course?.id);
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _err = '$e'; _loading = false; });
    }
  }

  Future<void> _edit([Map<String, Object?>? item]) async {
    final topic = TextEditingController(text: (item?['topic'] ?? '') as String);
    final place = TextEditingController(text: (item?['place'] ?? '') as String);
    final university = TextEditingController(text: (item?['university'] ?? '') as String);
    final start = TextEditingController(text: (item?['start_time'] ?? '09:00') as String);
    final end = TextEditingController(text: (item?['end_time'] ?? '10:30') as String);
    var day = (item?['day'] ?? 'Saturday') as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(item == null ? 'New lecture' : 'Edit lecture'),
          content: DialogBody(
            maxWidth: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: day,
                  decoration: field('Day'),
                  items: [for (final d in weekDays) DropdownMenuItem(value: d, child: Text(d))],
                  onChanged: (v) => setLocal(() => day = v ?? 'Saturday'),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextField(controller: start, decoration: field('From', hint: '09:00'))),
                  const SizedBox(width: 12),
                  Expanded(child: TextField(controller: end, decoration: field('To', hint: '10:30'))),
                ]),
                const SizedBox(height: 12),
                TextField(controller: topic, decoration: field('Topic')),
                const SizedBox(height: 12),
                TextField(controller: place, decoration: field('Place')),
                const SizedBox(height: 12),
                TextField(controller: university, decoration: field('University')),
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
    if (ok != true || topic.text.trim().isEmpty) return;
    final values = {
      'course_id': widget.course?.id,
      'day': day,
      'start_time': start.text.trim(),
      'end_time': end.text.trim(),
      'topic': topic.text.trim(),
      'place': place.text.trim(),
      'university': university.text.trim(),
    };
    if (item == null) {
      await Db.insert('schedule_items', values);
    } else {
      await Db.update('schedule_items', values, where: 'id = ?', whereArgs: [item['id']]);
    }
    await _load();
  }

  Future<void> _delete(Map<String, Object?> item) async {
    final ok = await confirmDialog(context, 'Delete lecture', 'Remove "${item['topic']}" from the schedule?');
    if (!ok) return;
    await Db.delete('schedule_items', where: 'id = ?', whereArgs: [item['id']]);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingPane();
    if (_err != null) return ErrorPane(_err!, onRetry: _load);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Weekly schedule',
          subtitle: widget.course == null ? 'Every lecture with its day, time, topic, place and university' : '${widget.course!.code} · ${widget.course!.name}',
          actions: [FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add, size: 18), label: const Text('New lecture'))],
        ),
        if (_items.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.calendar_month_outlined,
              title: 'No lectures yet',
              text: 'Add the weekly lectures: day, time, topic, place and university.',
              action: FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add, size: 18), label: const Text('New lecture')),
            ),
          )
        else
        LayoutBuilder(builder: (context, cons) {
          final cols = cons.maxWidth > 1100 ? 4 : (cons.maxWidth > 760 ? 2 : 1);
          final cards = <Widget>[
            for (final day in weekDays)
              AppCard(
                title: day,
                subtitle: '${_items.where((e) => e['day'] == day).length} lectures',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in _items.where((e) => e['day'] == day))
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(color: const Color(0xFFF9FAFD), borderRadius: BorderRadius.circular(10), border: Border.all(color: T.borderSoft)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.schedule, size: 14, color: T.indigo),
                                const SizedBox(width: 6),
                                Text('${item['start_time']} – ${item['end_time'] ?? ''}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: T.indigo)),
                                const Spacer(),
                                InkWell(
                                  onTap: () => _delete(item),
                                  child: const Icon(Icons.close, size: 14, color: T.faint),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text('${item['topic']}', style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w600, color: T.ink)),
                            if ('${item['place'] ?? ''}'.isNotEmpty)
                              Text('${item['place']}', style: const TextStyle(fontSize: 11.5, color: T.muted)),
                            if ('${item['university'] ?? ''}'.isNotEmpty)
                              Text('${item['university']}', style: const TextStyle(fontSize: 11, color: T.faint)),
                          ],
                        ),
                      ),
                    if (_items.where((e) => e['day'] == day).isEmpty)
                      const Text('No lecture', style: TextStyle(fontSize: 11.5, color: T.faint)),
                  ],
                ),
              ),
          ];
          final rows = <Widget>[];
          for (var i = 0; i < cards.length; i += cols) {
            final slice = cards.sublist(i, (i + cols).clamp(0, cards.length));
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
      ],
    );
  }
}
