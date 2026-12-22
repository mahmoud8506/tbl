import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A question as it should appear on a slide.
class DeckQuestion {
  final String stem;
  final List<String> options; // empty for essay / written answer
  final String correct; // the correct option text, or the answer for a written question
  final String kind; // mcq | tf | essay
  final String explanation;
  const DeckQuestion({
    required this.stem,
    this.options = const [],
    this.correct = '',
    this.kind = 'mcq',
    this.explanation = '',
  });
}

const _nsA = 'http://schemas.openxmlformats.org/drawingml/2006/main';
const _nsR = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _nsP = 'http://schemas.openxmlformats.org/presentationml/2006/main';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// Builds a 16:9 deck: one question per slide, options as stacked rows with
/// lettered circles, and the answer key at the end of the same file.
Uint8List buildQuestionDeck({
  required String header,
  required List<DeckQuestion> questions,
  String coverTitle = '',
  String coverSubtitle = '',
  String coverDate = '',
  List<({String name, List<String> members})> teams = const [],
}) {
  final slides = <String>[];
  if (coverTitle.trim().isNotEmpty) slides.add(_coverSlide(coverTitle, coverSubtitle, coverDate));
  if (teams.isNotEmpty) slides.add(_teamsSlide(header, teams));
  if (questions.isNotEmpty) slides.add(_answerSheetSlide(header));
  for (var i = 0; i < questions.length; i++) {
    slides.add(_questionSlide(questions[i], header, i + 1, questions.length));
  }
  if (questions.isNotEmpty) slides.add(_answerKeySlide(questions, header));
  return _package(slides);
}

/// The opening slide: session name, then the course and module under it.
String _coverSlide(String title, String subtitle, String date) {
  final b = StringBuffer();
  var id = 2;
  b.write(_rect(id++, 1219200, 2286000, 9753600, 3100000, _bgPanel, radius: '6000'));
  b.write(_shapeText(id++, 'Title', 1463040, 2560320, 9265920, 1400000, [title], size: 4000, bold: true, color: 'FFFFFF'));
  if (subtitle.trim().isNotEmpty) {
    b.write(_shapeText(id++, 'Subtitle', 1463040, 4000000, 9265920, 700000, [subtitle], size: 2000, color: 'A5B4FC'));
  }
  if (date.trim().isNotEmpty) {
    b.write(_shapeText(id++, 'Date', 1463040, 4700000, 9265920, 500000, [date], size: 1600, color: 'C7D2FE'));
  }
  b.write(_shapeText(id++, 'Brand', 1219200, 5669280, 9753600, 400000, ['TBL · Team-based learning'], size: 1200, color: '6B7280'));
  return _slide(b.toString());
}

/// How to fill the printed answer sheet: the actual A4 page with its six
/// sheets, drawn to scale so it reads on a projector.
String _answerSheetSlide(String header) {
  final b = StringBuffer();
  var id = 2;
  b.write(_shapeText(id++, 'Header', 609600, 274320, 8000000, 400000, [header], size: 1200, color: 'A5B4FC'));
  b.write(_shapeText(id++, 'Progress', 10000000, 274320, 2000000, 400000, ['Answer sheet'],
      size: 1200, color: 'A5B4FC', align: 'r'));
  b.write(_shapeText(id++, 'Title', 609600, 640080, 10972800, 520000, ['How to fill the answer sheet'], size: 2600, bold: true, color: 'FFFFFF'));

  // The printed A4 page: light grey sheet with six white answer sheets on it.
  const ax = 640080;
  const ay = 1325880;
  const aw = 3657600;
  const ah = 5029200;
  b.write(_rect(id++, ax, ay, aw, ah, 'E5E7EB', radius: '2000'));
  const pad = 91440;
  final cellW = (aw - pad * 3) ~/ 2;
  final cellH = (ah - pad * 4) ~/ 3;
  for (var slot = 0; slot < 6; slot++) {
    final col = slot % 2;
    final row = slot ~/ 2;
    final cx = ax + pad + col * (cellW + pad);
    final cy = ay + pad + row * (cellH + pad);
    b.write(_rect(id++, cx, cy, cellW, cellH, 'FFFFFF'));
    b.write(_shapeText(id++, 'Sheet$slot', cx + 40000, cy + 40000, cellW - 80000, 160000, ['Name: …    Team: …'], size: 500, color: '4B5563'));
    for (var r = 0; r < 5; r++) {
      final ry = cy + 220000 + r * 190000;
      b.write(_shapeText(id++, 'N$slot$r', cx + 45000, ry, 120000, 120000, ['${r + 1}'], size: 500, color: '6B7280'));
      for (var i = 0; i < 5; i++) {
        b.write(_circle(id++, cx + 165000 + i * 105000, ry, 70000, 'ABCDE'[i], letterSize: 400));
        b.write(_circle(id++, cx + 790000 + i * 105000, ry, 70000, 'ABCDE'[i], letterSize: 400));
      }
    }
  }

  // the instructions beside the page
  const tx = 4754880;
  b.write(_shapeText(id++, 'Step1', tx, 1600200, 6500000, 380000, ['1. Fill one bubble in My answer for every question.'], size: 1600, bold: true, color: 'FFFFFF'));
  b.write(_shapeText(id++, 'Step2', tx, 2080000, 6500000, 380000, ['2. The team agrees on one answer and fills one bubble in Team answer.'], size: 1600, bold: true, color: 'FFFFFF'));
  b.write(_shapeText(id++, 'Step3', tx, 2560000, 6500000, 380000, ['3. Write your name, your ID and your team on the top line.'], size: 1600, bold: true, color: 'FFFFFF'));
  b.write(_shapeText(id++, 'Step4', tx, 3040000, 6500000, 800000, ['4. Hand the sheet in at the end of the readiness test. Your teacher enters the answers.'], size: 1400, color: 'C7D2FE'));
  b.write(_shapeText(id++, 'Print', tx, 4000000, 6500000, 600000, ['This is one A4 page: six students per page.'], size: 1300, color: '9CA3AF'));
  return _slide(b.toString());
}

/// Who is in which team, before the questions start.
String _teamsSlide(String header, List<({String name, List<String> members})> teams) {
  final b = StringBuffer();
  var id = 2;
  b.write(_shapeText(id++, 'Header', 609600, 274320, 8000000, 400000, [header], size: 1200, color: 'A5B4FC'));
  b.write(_shapeText(id++, 'Progress', 10000000, 274320, 2000000, 400000, ['Teams'],
      size: 1200, color: 'A5B4FC', align: 'r'));
  b.write(_shapeText(id++, 'Title', 609600, 731520, 10972800, 600000, ['Teams'], size: 3000, bold: true, color: 'FFFFFF'));
  final cols = teams.length <= 4 ? 2 : 3;
  final rows = (teams.length / cols).ceil();
  final colW = 10972800 ~/ cols;
  final rowH = (4800000 ~/ (rows == 0 ? 1 : rows)).clamp(600000, 2400000);
  for (var i = 0; i < teams.length; i++) {
    final c = i % cols;
    final r = i ~/ cols;
    final x = 609600 + c * colW;
    final y = 1600200 + r * rowH;
    b.write(_rect(id++, x, y - 60000, colW - 240000, rowH - 120000, 'FFFFFF', radius: '5000'));
    b.write(_shapeText(id++, 'Team $i', x + 90000, y, colW - 420000, 380000, [teams[i].name], size: 1500, bold: true, color: '4F46E5'));
    final lines = [for (final m in teams[i].members) '· $m'];
    if (lines.isNotEmpty) {
      b.write(_shapeText(id++, 'Members $i', x + 90000, y + 360000, colW - 420000, rowH - 460000, lines, size: 1100, color: '374151'));
    }
  }
  return _slide(b.toString());
}

const _slideW = 12192000;
const _slideH = 6858000;

String _shapeText(int id, String name, int x, int y, int w, int h, List<String> paragraphs,
    {int size = 2000, bool bold = false, String align = 'l', String color = '111827', String? font}) {
  final paras = paragraphs.map((t) => '<a:p><a:pPr algn="$align"/><a:r><a:rPr lang="en-US" sz="$size" b="${bold ? 1 : 0}" dirty="0">'
      '<a:solidFill><a:srgbClr val="$color"/></a:solidFill>${font == null ? '' : '<a:latin typeface="$font"/>'}</a:rPr><a:t>${_esc(t)}</a:t></a:r></a:p>').join();
  return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="$name"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="$x" y="$y"/><a:ext cx="$w" cy="$h"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
      '<p:txBody><a:bodyPr wrap="square" anchor="t"><a:normAutofit/></a:bodyPr><a:lstStyle/>$paras</p:txBody></p:sp>';
}

/// A filled rectangle, used for the branded background and the white cards.
String _rect(int id, int x, int y, int w, int h, String color, {String? radius, int lineAlpha = 0}) {
  final geom = radius == null
      ? '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>'
      : '<a:prstGeom prst="roundRect"><a:avLst><a:gd name="adj" fmla="val $radius"/></a:avLst></a:prstGeom>';
  return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="Shape $id"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="$x" y="$y"/><a:ext cx="$w" cy="$h"/></a:xfrm>$geom'
      '<a:solidFill><a:srgbClr val="$color"/></a:solidFill>'
      '${lineAlpha == 0 ? '<a:ln><a:noFill/></a:ln>' : ''}</p:spPr>'
      '<p:txBody><a:bodyPr/><a:lstStyle/><a:p/></p:txBody></p:sp>';
}

String _circle(int id, int x, int y, int d, String letter, {int letterSize = 1600}) {
  return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="Letter $letter"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="$x" y="$y"/><a:ext cx="$d" cy="$d"/></a:xfrm>'
      '<a:prstGeom prst="ellipse"><a:avLst/></a:prstGeom>'
      '<a:solidFill><a:srgbClr val="EEF0FE"/></a:solidFill>'
      '<a:ln w="12700"><a:solidFill><a:srgbClr val="C7CBF5"/></a:solidFill></a:ln></p:spPr>'
      '<p:txBody><a:bodyPr anchor="ctr"/><a:lstStyle/>'
      '<a:p><a:pPr algn="ctr"/><a:r><a:rPr lang="en-US" sz="$letterSize" b="1"><a:solidFill><a:srgbClr val="4F46E5"/></a:solidFill></a:rPr>'
      '<a:t>${_esc(letter)}</a:t></a:r></a:p></p:txBody></p:sp>';
}

/// The app's deep indigo behind every slide, with a teal band along the top.
const _bgDeep = '13112F';
const _bgPanel = '1B1846';
const _accentTeal = '0D9488';

String _slide(String body) => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<p:sld xmlns:a="$_nsA" xmlns:r="$_nsR" xmlns:p="$_nsP"><p:cSld><p:spTree>'
    '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
    '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
    '<p:sp><p:nvSpPr><p:cNvPr id="900" name="Background"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
    '<p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$_slideW" cy="$_slideH"/></a:xfrm>'
    '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val="$_bgDeep"/></a:solidFill>'
    '<a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p/></p:txBody></p:sp>'
    '<p:sp><p:nvSpPr><p:cNvPr id="901" name="Accent"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
    '<p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$_slideW" cy="82296"/></a:xfrm>'
    '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val="$_accentTeal"/></a:solidFill>'
    '<a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p/></p:txBody></p:sp>'
    '$body'
    '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>';

String _questionSlide(DeckQuestion q, String header, int n, int total) {
  final b = StringBuffer();
  var id = 2;
  // header line
  b.write(_shapeText(id++, 'Header', 609600, 274320, 8000000, 400000, [header], size: 1200, color: 'A5B4FC'));
  b.write(_shapeText(id++, 'Progress', 10000000, 274320, 2000000, 400000, ['Question $n of $total'],
      size: 1200, color: 'A5B4FC', align: 'r'));
  // white card behind the question, so the text keeps high contrast
  b.write(_rect(id++, 548640, 731520, 11094720, 1600200, 'FFFFFF', radius: '4000'));
  b.write(_shapeText(id++, 'Question', 731520, 868680, 10789920, 1400000, [q.stem], size: 3000, bold: true));
  var y = 2560320;
  b.write(_rect(id++, 548640, 2468880, 11094720, 4206240, 'FFFFFF', radius: '3000'));
  final rows = q.options.isEmpty ? <String>[] : q.options;
  final letters = q.kind == 'tf' ? 'TF' : 'ABCDE';
  for (var i = 0; i < rows.length; i++) {
    final letter = i < letters.length ? letters[i] : '${i + 1}';
    b.write(_circle(id++, 868680, y + 27432, 548640, letter, letterSize: 2000));
    b.write(_shapeText(id++, 'Option $letter', 1645920, y, 9600000, 640080, [rows[i]], size: 2400, color: '374151'));
    y += 777240;
  }
  if (rows.isEmpty) {
    b.write(_shapeText(id++, 'Written', 914400, y, 10363200, 800000, ['Written answer'], size: 1600, color: '6B7280'));
  }
  return _slide(b.toString());
}

String _answerKeySlide(List<DeckQuestion> questions, String header) {
  final b = StringBuffer();
  var id = 2;
  b.write(_shapeText(id++, 'Header', 609600, 274320, 8000000, 400000, [header], size: 1200, color: 'A5B4FC'));
  b.write(_shapeText(id++, 'Progress', 10000000, 274320, 2000000, 400000, ['Answer key'],
      size: 1200, color: 'A5B4FC', align: 'r'));
  b.write(_shapeText(id++, 'Title', 609600, 731520, 10972800, 600000, ['Answer key'], size: 3000, bold: true, color: 'FFFFFF'));
  b.write(_rect(id++, 548640, 1554480, 11094720, 4754880, 'FFFFFF', radius: '3000'));
  // two columns of answers
  final half = (questions.length / 2).ceil();
  final left = <String>[];
  final right = <String>[];
  for (var i = 0; i < questions.length; i++) {
    final q = questions[i];
    final answer = q.correct.isEmpty ? '—' : q.correct;
    final line = '${i + 1}. ${q.kind == 'tf' ? (answer.toUpperCase().startsWith('T') ? 'True' : 'False') : answer}';
    (i < half ? left : right).add(line);
  }
  b.write(_shapeText(id++, 'KeyLeft', 731520, 1737360, 5100000, 4400000, left, size: 1500, color: '111827'));
  b.write(_shapeText(id++, 'KeyRight', 6300000, 1737360, 5100000, 4400000, right, size: 1500, color: '111827'));
  return _slide(b.toString());
}

/// One table of the end-of-session report. `rows` are cells, already as text;
/// `right` marks the columns that hold numbers so they line up on the right.
class DeckTable {
  final String title;
  final String note;
  final List<String> head;
  final List<List<String>> rows;
  final List<bool> right;
  final List<int>? weights; // relative column widths, defaults to even
  const DeckTable({
    required this.title,
    this.note = '',
    required this.head,
    required this.rows,
    this.right = const [],
    this.weights,
  });
}

/// The end-of-session report: a cover and one clean table per slide.
Uint8List buildReportDeck({
  required String title,
  required String subtitle,
  required String date,
  required List<DeckTable> tables,
}) {
  final slides = <String>[_coverSlide(title, subtitle, date)];
  for (final t in tables) {
    slides.add(_tableSlide(t, subtitle));
  }
  return _package(slides);
}

String _tableSlide(DeckTable table, String header) {
  final b = StringBuffer();
  var id = 2;
  b.write(_shapeText(id++, 'Header', 609600, 274320, 8000000, 400000, [header], size: 1200, color: 'A5B4FC'));
  b.write(_shapeText(id++, 'Title', 609600, 731520, 10972800, 600000, [table.title], size: 2800, bold: true, color: 'FFFFFF'));
  if (table.note.isNotEmpty) {
    b.write(_shapeText(id++, 'Note', 609600, 1280160, 10972800, 400000, [table.note], size: 1300, color: 'C7D2FE'));
  }
  const top = 1737360;
  const height = 4389120;
  b.write(_rect(id++, 548640, top, 11094720, height, 'FFFFFF', radius: '3000'));

  // Column geometry: an even split unless the table asks for weights.
  final weights = table.weights ?? List<int>.filled(table.head.length, 1);
  final totalWeight = weights.fold<int>(0, (a, b) => a + b);
  const x0 = 731520;
  const usable = 10728960;
  final xs = <int>[];
  var acc = 0;
  for (final w in weights) {
    xs.add(x0 + (usable * acc ~/ totalWeight));
    acc += w;
  }
  xs.add(x0 + usable);

  final rows = table.rows;
  final size = rows.length > 14 ? 1000 : (rows.length > 9 ? 1150 : 1300);
  const headerY = top + 137160;
  for (var c = 0; c < table.head.length; c++) {
    final align = (c < table.right.length && table.right[c]) ? 'r' : 'l';
    b.write(_shapeText(id++, 'Head$c', xs[c] + 45720, headerY + 40000, xs[c + 1] - xs[c] - 91440, 260000,
        [table.head[c]], size: 1050, bold: true, color: '6B7280', align: align));
  }
  b.write(_rect(id++, 731520, headerY + 320000, usable, 9525, 'E5E7EB'));

  final rowTop = headerY + 360000;
  final avail = height - (rowTop - top) - 137160;
  final rowH = rows.isEmpty ? 0 : (avail ~/ rows.length).clamp(200000, 420000);
  for (var i = 0; i < rows.length; i++) {
    final y = rowTop + i * rowH;
    if (i.isOdd) b.write(_rect(id++, x0, y, usable, rowH, 'F8F9FC'));
    final cells = rows[i];
    for (var c = 0; c < cells.length && c < table.head.length; c++) {
      final align = (c < table.right.length && table.right[c]) ? 'r' : 'l';
      b.write(_shapeText(id++, 'C${i}_$c', xs[c] + 45720, y + (rowH - 220000) ~/ 2, xs[c + 1] - xs[c] - 91440, 220000,
          [cells[c]], size: size, color: '111827', align: align));
    }
  }
  return _slide(b.toString());
}

const _theme = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<a:theme xmlns:a="$_nsA" name="TBL"><a:themeElements>
<a:clrScheme name="TBL"><a:dk1><a:srgbClr val="111827"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>
<a:dk2><a:srgbClr val="1B1846"/></a:dk2><a:lt2><a:srgbClr val="F6F7FB"/></a:lt2>
<a:accent1><a:srgbClr val="4F46E5"/></a:accent1><a:accent2><a:srgbClr val="0D9488"/></a:accent2>
<a:accent3><a:srgbClr val="F59E0B"/></a:accent3><a:accent4><a:srgbClr val="DB2777"/></a:accent4>
<a:accent5><a:srgbClr val="2563EB"/></a:accent5><a:accent6><a:srgbClr val="7C3AED"/></a:accent6>
<a:hlink><a:srgbClr val="4F46E5"/></a:hlink><a:folHlink><a:srgbClr val="7C3AED"/></a:folHlink></a:clrScheme>
<a:fontScheme name="TBL"><a:majorFont><a:latin typeface="Calibri Light"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>
<a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme>
<a:fmtScheme name="TBL"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>
<a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst>
<a:lnStyleLst><a:ln><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>
<a:ln><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>
<a:ln><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst>
<a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle>
<a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>
<a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>
<a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst>
</a:fmtScheme></a:themeElements></a:theme>''';

Uint8List _package(List<String> slides) {
  final files = <String, String>{};
  files['[Content_Types].xml'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>'
      '<Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>'
      '<Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>'
      '<Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>'
      '${[for (var i = 0; i < slides.length; i++) '<Override PartName="/ppt/slides/slide${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>'].join()}'
      '</Types>';
  files['_rels/.rels'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>'
      '</Relationships>';
  final ids = [for (var i = 0; i < slides.length; i++) '<p:sldId id="${256 + i}" r:id="rId${i + 2}"/>'].join();
  files['ppt/presentation.xml'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<p:presentation xmlns:a="$_nsA" xmlns:r="$_nsR" xmlns:p="$_nsP" saveSubsetFonts="1">'
      '<p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>'
      '<p:sldIdLst>$ids</p:sldIdLst><p:sldSz cx="$_slideW" cy="$_slideH"/><p:notesSz cx="6858000" cy="9144000"/>'
      '</p:presentation>';
  files['ppt/_rels/presentation.xml.rels'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>'
      '${[for (var i = 0; i < slides.length; i++) '<Relationship Id="rId${i + 2}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide${i + 1}.xml"/>'].join()}'
      '</Relationships>';
  files['ppt/slideMasters/slideMaster1.xml'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<p:sldMaster xmlns:a="$_nsA" xmlns:r="$_nsR" xmlns:p="$_nsP"><p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg>'
      '<p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
      '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
      '</p:spTree></p:cSld>'
      '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
      '<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>';
  files['ppt/slideMasters/_rels/slideMaster1.xml.rels'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>'
      '</Relationships>';
  files['ppt/slideLayouts/slideLayout1.xml'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<p:sldLayout xmlns:a="$_nsA" xmlns:r="$_nsR" xmlns:p="$_nsP" type="blank" preserve="1">'
      '<p:cSld name="Blank"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
      '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
      '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>';
  files['ppt/slideLayouts/_rels/slideLayout1.xml.rels'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>'
      '</Relationships>';
  files['ppt/theme/theme1.xml'] = _theme;
  for (var i = 0; i < slides.length; i++) {
    files['ppt/slides/slide${i + 1}.xml'] = slides[i];
    files['ppt/slides/_rels/slide${i + 1}.xml.rels'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
        '</Relationships>';
  }
  final archive = Archive();
  for (final entry in files.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}
