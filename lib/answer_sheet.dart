import 'dart:math';
import 'dart:typed_data';

import 'pdf.dart';

/// One student's place on the sheet.
class SheetStudent {
  final String name;
  final String number;
  final String team;
  const SheetStudent({required this.name, required this.number, required this.team});
}

/// One question as it appears on the sheet: how many bubbles and what they are
/// labelled (A-E for a multiple choice, T/F for a true-or-false). Zero bubbles
/// means the student writes the answer on a line.
class SheetQuestion {
  final int options;
  final String label;
  const SheetQuestion({required this.options, this.label = ''});
}

/// One full A4 sheet per student, printed large enough to fill in with a pen:
/// the name, ID and team at the top, then a numbered row per question with a
/// bubble group for the student's own answer and a second group for the team's.
/// A session with more questions than fit continues on a second sheet.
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
  const margin = 34.0;

  const headerSpace = 190.0;
  const rowH = 26.0;
  final perSheet = max(1, ((pageH - margin * 2 - headerSpace) / rowH).floor());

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
    doc.newPage();
    _drawSheet(doc, slots[i], pageW, pageH, margin, courseCode, sessionTitle, date, rowH);
  }
  return doc.build();
}

void _drawSheet(
  PdfDoc doc,
  ({SheetStudent st, List<SheetQuestion> qs, int part, int parts, int offset}) slot,
  double pageW,
  double pageH,
  double margin,
  String courseCode,
  String sessionTitle,
  String date,
  double rowH,
) {
  final st = slot.st;
  final left = margin;
  final right = pageW - margin;
  final w = right - left;

  doc.rectAt(left, margin, w, pageH - margin * 2, gray: 0.6);
  var y = pageH - margin - 26;

  doc.textAt(left + 16, y, '$courseCode · $date', size: 11, bold: true);
  if (slot.parts > 1) doc.textAt(right - 110, y, 'Sheet ${slot.part} of ${slot.parts}', size: 9);
  y -= 30;
  doc.textAt(left + 16, y, 'Name: ${st.name}', size: 17, bold: true);
  y -= 24;
  doc.textAt(left + 16, y, 'ID: ${st.number.isEmpty ? '—' : st.number}', size: 13);
  doc.textAt(left + w * 0.52, y, 'Team: ${st.team.isEmpty ? '—' : st.team}', size: 13);
  y -= 12;
  doc.lineAt(left + 16, y, right - 16, y, gray: 0.6);
  y -= 8;
  doc.textAt(left + 16, y, sessionTitle, size: 9);
  y -= 24;

  // Column headings.
  const bubbleR = 6.0;
  const bubbleStep = 19.0;
  final meX = left + 74;
  final teamX = left + 74 + 5 * bubbleStep + 34;
  doc.textAt(left + 16, y, 'Q', size: 11, bold: true);
  doc.textAt(meX, y, 'My answer', size: 11, bold: true);
  doc.textAt(teamX, y, 'Team answer', size: 11, bold: true);
  y -= 6;
  doc.lineAt(left + 16, y, right - 16, y, gray: 0.8);
  y -= 20;

  for (var i = 0; i < slot.qs.length; i++) {
    final q = slot.qs[i];
    doc.textAt(left + 20, y - 2, '${slot.offset + i + 1}', size: 12, bold: true);
    if (q.options <= 0) {
      doc.lineAt(left + 74, y - 4, left + w * 0.46, y - 4, gray: 0.75);
      doc.lineAt(left + w * 0.52, y - 4, right - 16, y - 4, gray: 0.75);
    } else {
      final letters = q.label.isNotEmpty ? q.label : 'ABCDE';
      for (var o = 0; o < q.options; o++) {
        final cx = meX + o * bubbleStep + 5;
        doc.circleAt(cx, y, bubbleR);
        doc.circleAt(teamX + o * bubbleStep + 5, y, bubbleR);
        if (o < letters.length) {
          doc.textAt(cx - 2.4, y - 12.5, letters[o], size: 9);
          doc.textAt(teamX + o * bubbleStep + 2.6, y - 12.5, letters[o], size: 9);
        }
      }
    }
    y -= rowH;
  }

  doc.textAt(left + 16, margin + 14, 'Fill one bubble under My answer, and one under Team answer for the team\'s choice.', size: 8);
}
