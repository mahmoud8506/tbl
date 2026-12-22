import 'dart:math';
import 'dart:typed_data';

import 'pdf.dart';

/// One student's place on the sheet.
class SheetStudent {
  final String name;
  final String number;
  final String team;
  final List<String> teammates;
  const SheetStudent({required this.name, required this.number, required this.team, this.teammates = const []});
}

/// One question as it appears on the sheet: how many bubbles and what they are
/// labelled (A-E for a multiple choice, T/F for a true-or-false). Zero bubbles
/// means the student writes the answer on a line.
class SheetQuestion {
  final int options;
  final String label;
  const SheetQuestion({required this.options, this.label = ''});
}

/// Six answer sheets on an A4 page (two across, three down). The rows follow
/// the questions actually in the session, and a student with more questions
/// than fit gets a continuation sheet in the next cell.
Uint8List buildAnswerSheets({
  required String courseCode,
  required String sessionTitle,
  required String date,
  required List<SheetStudent> students,
  required List<SheetQuestion> questions,
}) {
  final doc = PdfDoc(title: 'TBL answer sheets');
  const pageW = 595.0;
  const pageH = 842.0;
  const margin = 18.0;
  const gap = 6.0;
  final cellW = (pageW - margin * 2 - gap) / 2;
  final cellH = (pageH - margin * 2 - gap * 2) / 3;

  // How many question rows fit in one cell.
  const headerSpace = 84.0;
  const minRowH = 12.0; // the tightest a row may get before it continues on another sheet
  final perSheet = max(1, ((cellH - headerSpace) / minRowH).floor());

  final slots = <({SheetStudent st, List<SheetQuestion> qs, int part, int parts, int offset})>[];
  for (final st in students) {
    final chunks = <List<SheetQuestion>>[];
    for (var i = 0; i < questions.length; i += perSheet) {
      chunks.add(questions.sublist(i, min(i + perSheet, questions.length)));
    }
    if (chunks.isEmpty) chunks.add(const []);
    for (var c = 0; c < chunks.length; c++) {
      slots.add((st: st, qs: chunks[c], part: c + 1, parts: chunks.length, offset: c * perSheet));
    }
  }

  for (var i = 0; i < slots.length; i++) {
    final slot = i % 6;
    if (slot == 0) doc.newPage();
    final col = slot % 2;
    final row = slot ~/ 2;
    final x = margin + col * (cellW + gap);
    final top = pageH - margin - row * (cellH + gap);
    _drawSheet(doc, slots[i], x, top, cellW, cellH, courseCode, sessionTitle, date);
  }
  return doc.build();
}

void _drawSheet(
  PdfDoc doc,
  ({SheetStudent st, List<SheetQuestion> qs, int part, int parts, int offset}) slot,
  double x,
  double top,
  double w,
  double h,
  String courseCode,
  String sessionTitle,
  String date,
) {
  final st = slot.st;
  doc.rectAt(x, top - h, w, h);
  final left = x + 7;
  final right = x + w - 7;
  var y = top - 13;

  doc.textAt(left, y, '$courseCode · $date', size: 7, bold: true);
  if (slot.parts > 1) doc.textAt(right - 42, y, 'Sheet ${slot.part}/${slot.parts}', size: 6);
  y -= 12;
  doc.textAt(left, y, 'Name: ${st.name}', size: 8.5, bold: true);
  y -= 10;
  doc.textAt(left, y, 'ID: ${st.number.isEmpty ? '—' : st.number}', size: 7.5);
  doc.textAt(left + w * 0.52, y, 'Team: ${st.team.isEmpty ? '—' : st.team}', size: 7.5);
  if (st.teammates.isNotEmpty) {
    y -= 9;
    final names = st.teammates.join(', ');
    final shown = names.length > 78 ? '${names.substring(0, 75)}...' : names;
    doc.textAt(left + w * 0.52, y, 'with: $shown', size: 6);
    y += 9;
  }
  y -= 5;
  doc.lineAt(left, y, right, y, gray: 0.7);
  y -= 11;

  // Spread the rows over the rest of the sheet: a short session gets roomy rows
  // and bigger bubbles, a long one tightens up rather than spilling.
  final rows = slot.qs.isEmpty ? 1 : slot.qs.length;
  final bottomPad = 16.0;
  final rowH = ((y - (top - h + bottomPad)) / rows).clamp(12.0, 30.0);
  final bubbleR = (rowH * 0.24).clamp(2.6, 4.2);
  final bubbleStep = (bubbleR * 3.4).clamp(8.0, 13.0);
  final meX = left + 16;
  final teamX = left + 16 + 5 * bubbleStep + 34;
  doc.textAt(left, y, 'Q', size: 6.5, bold: true);
  doc.textAt(meX, y, 'My answer', size: 6, bold: true);
  doc.textAt(teamX, y, 'Team answer', size: 6, bold: true);
  y -= 3;
  doc.lineAt(left, y, right, y, gray: 0.85);
  y -= 10;

  for (var i = 0; i < slot.qs.length; i++) {
    final q = slot.qs[i];
    doc.textAt(left, y, '${slot.offset + i + 1}', size: 7);
    if (q.options <= 0) {
      doc.lineAt(left + 14, y - 1, left + w * 0.46, y - 1, gray: 0.8);
      doc.lineAt(left + w * 0.52, y - 1, right, y - 1, gray: 0.8);
    } else {
      final letters = q.label.isNotEmpty ? q.label : 'ABCDE';
      for (var o = 0; o < q.options; o++) {
        final cx = meX + o * bubbleStep + 3;
        doc.circleAt(cx, y + 2, bubbleR);
        doc.circleAt(teamX + o * bubbleStep + 3, y + 2, bubbleR);
        if (o < letters.length) {
          final letterSize = (bubbleR * 1.8).clamp(4.5, 7.0);
          doc.textAt(cx - letterSize * 0.3, y - bubbleR - letterSize - 0.6, letters[o], size: letterSize);
          doc.textAt(teamX + o * bubbleStep + 5 - letterSize * 0.3, y - bubbleR - letterSize - 0.6, letters[o], size: letterSize);
        }
      }
    }
    y -= rowH;
  }

  doc.textAt(left, top - h + 5, sessionTitle, size: 5.5);
}
