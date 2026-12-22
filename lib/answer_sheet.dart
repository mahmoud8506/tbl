import 'dart:typed_data';

import 'pdf.dart';

/// One student's place on the sheet.
class SheetStudent {
  final String name;
  final String number;
  final String team;
  const SheetStudent({required this.name, required this.number, required this.team});
}

/// One question as it appears on the sheet: the bubbles the student fills.
class SheetQuestion {
  final int options; // 0 means "written answer", no bubbles
  final String label; // A, B, C… or T/F
  const SheetQuestion({required this.options, this.label = ''});
}

/// Six answer sheets on an A4 page (two across, three down), each printed with
/// the student's name, number and team, a bubble row for their own answer and a
/// second bubble row for the team's answer.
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

  for (var i = 0; i < students.length; i++) {
    final slot = i % 6;
    if (slot == 0) doc.newPage();
    final col = slot % 2;
    final row = slot ~/ 2;
    final x = margin + col * (cellW + gap);
    final top = pageH - margin - row * (cellH + gap);
    _drawSheet(doc, students[i], questions, x, top, cellW, cellH, courseCode, sessionTitle, date);
  }
  return doc.build();
}

void _drawSheet(PdfDoc doc, SheetStudent st, List<SheetQuestion> questions, double x, double top, double w, double h,
    String courseCode, String sessionTitle, String date) {
  doc.rectAt(x, top - h, w, h);
  final left = x + 7;
  final right = x + w - 7;
  var y = top - 14;

  doc.textAt(left, y, '$courseCode · $date', size: 7, bold: true);
  y -= 13;
  doc.textAt(left, y, 'Name: ${st.name}', size: 8.5, bold: true);
  y -= 11;
  doc.textAt(left, y, 'ID: ${st.number.isEmpty ? '—' : st.number}', size: 7.5);
  doc.textAt(left + w * 0.52, y, 'Team: ${st.team.isEmpty ? '—' : st.team}', size: 7.5);
  y -= 6;
  doc.lineAt(left, y, right, y, gray: 0.7);
  y -= 12;

  // Column headers: the student's answer, then the team's answer.
  final bubbleR = 3.0;
  final bubbleStep = 9.5;
  final meX = left + 20;
  final teamX = left + 20 + 5 * bubbleStep + 18;
  doc.textAt(left, y, 'Q', size: 6.5, bold: true);
  doc.textAt(meX, y, 'My answer', size: 6, bold: true);
  doc.textAt(teamX, y, 'Team answer', size: 6, bold: true);
  y -= 4;
  doc.lineAt(left, y, right, y, gray: 0.85);
  y -= 11;

  final rowH = questions.length > 12 ? 9.0 : 11.5;
  for (var i = 0; i < questions.length; i++) {
    final q = questions[i];
    doc.textAt(left, y, '${i + 1}', size: 7);
    if (q.options <= 0) {
      // A written answer: one line for the student and one for the team.
      doc.lineAt(left + 16, y - 1, left + w * 0.47, y - 1, gray: 0.8);
      doc.lineAt(left + w * 0.52, y - 1, right, y - 1, gray: 0.8);
    } else {
      for (var o = 0; o < q.options; o++) {
        doc.circleAt(meX + o * bubbleStep + 3, y + 2, bubbleR);
        doc.circleAt(teamX + o * bubbleStep + 3, y + 2, bubbleR);
      }
    }
    y -= rowH;
    if (y < top - h + 16) break;
  }

  doc.textAt(left, top - h + 6, sessionTitle, size: 5.5);
}
