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
  b.write(_shapeText(id++, 'Title', 1219200, 2400000, 9753600, 1400000, [title], size: 4000, bold: true));
  if (subtitle.trim().isNotEmpty) {
    b.write(_shapeText(id++, 'Subtitle', 1219200, 3900000, 9753600, 700000, [subtitle], size: 2000, color: '4F46E5'));
  }
  if (date.trim().isNotEmpty) {
    b.write(_shapeText(id++, 'Date', 1219200, 4600000, 9753600, 500000, [date], size: 1600, color: '6B7280'));
  }
  b.write(_shapeText(id++, 'Brand', 1219200, 5486400, 9753600, 400000, ['TBL · Team-based learning'], size: 1200, color: '9CA3AF'));
  return _slide(b.toString());
}

/// Who is in which team, before the questions start.
String _teamsSlide(String header, List<({String name, List<String> members})> teams) {
  final b = StringBuffer();
  var id = 2;
  b.write(_shapeText(id++, 'Header', 609600, 274320, 8000000, 400000, [header], size: 1200, color: '6B7280'));
  b.write(_shapeText(id++, 'Progress', 10000000, 274320, 2000000, 400000, ['Teams'],
      size: 1200, color: '6B7280', align: 'r'));
  b.write(_shapeText(id++, 'Title', 609600, 822960, 10972800, 600000, ['Teams'], size: 3000, bold: true));
  final cols = teams.length <= 4 ? 2 : 3;
  final rows = (teams.length / cols).ceil();
  final colW = 10972800 ~/ cols;
  final rowH = (4800000 ~/ (rows == 0 ? 1 : rows)).clamp(600000, 2400000);
  for (var i = 0; i < teams.length; i++) {
    final c = i % cols;
    final r = i ~/ cols;
    final x = 609600 + c * colW;
    final y = 1600200 + r * rowH;
    b.write(_shapeText(id++, 'Team $i', x, y, colW - 200000, 400000, [teams[i].name], size: 1600, bold: true, color: '4F46E5'));
    final lines = [for (final m in teams[i].members) '· $m'];
    if (lines.isNotEmpty) {
      b.write(_shapeText(id++, 'Members $i', x, y + 420000, colW - 200000, rowH - 460000, lines, size: 1200, color: '374151'));
    }
  }
  return _slide(b.toString());
}

const _slideW = 12192000;
const _slideH = 6858000;

String _shapeText(int id, String name, int x, int y, int w, int h, List<String> paragraphs,
    {int size = 2000, bool bold = false, String align = 'l', String color = '111827'}) {
  final paras = paragraphs.map((t) => '<a:p><a:pPr algn="$align"/><a:r><a:rPr lang="en-US" sz="$size" b="${bold ? 1 : 0}" dirty="0">'
      '<a:solidFill><a:srgbClr val="$color"/></a:solidFill></a:rPr><a:t>${_esc(t)}</a:t></a:r></a:p>').join();
  return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="$name"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="$x" y="$y"/><a:ext cx="$w" cy="$h"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
      '<p:txBody><a:bodyPr wrap="square" anchor="t"><a:normAutofit/></a:bodyPr><a:lstStyle/>$paras</p:txBody></p:sp>';
}

String _circle(int id, int x, int y, int d, String letter) {
  return '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="Letter $letter"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="$x" y="$y"/><a:ext cx="$d" cy="$d"/></a:xfrm>'
      '<a:prstGeom prst="ellipse"><a:avLst/></a:prstGeom>'
      '<a:solidFill><a:srgbClr val="EEF0FE"/></a:solidFill>'
      '<a:ln w="12700"><a:solidFill><a:srgbClr val="C7CBF5"/></a:solidFill></a:ln></p:spPr>'
      '<p:txBody><a:bodyPr anchor="ctr"/><a:lstStyle/>'
      '<a:p><a:pPr algn="ctr"/><a:r><a:rPr lang="en-US" sz="1600" b="1"><a:solidFill><a:srgbClr val="4F46E5"/></a:solidFill></a:rPr>'
      '<a:t>${_esc(letter)}</a:t></a:r></a:p></p:txBody></p:sp>';
}

String _slide(String body) => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<p:sld xmlns:a="$_nsA" xmlns:r="$_nsR" xmlns:p="$_nsP"><p:cSld><p:spTree>'
    '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
    '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
    '$body'
    '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>';

String _questionSlide(DeckQuestion q, String header, int n, int total) {
  final b = StringBuffer();
  var id = 2;
  // header line
  b.write(_shapeText(id++, 'Header', 609600, 274320, 8000000, 400000, [header], size: 1200, color: '6B7280'));
  b.write(_shapeText(id++, 'Progress', 10000000, 274320, 2000000, 400000, ['Question $n of $total'],
      size: 1200, color: '6B7280', align: 'r'));
  // question text
  b.write(_shapeText(id++, 'Question', 609600, 822960, 10972800, 1900000, [q.stem], size: 2600, bold: true));
  var y = 2926080;
  final rows = q.options.isEmpty ? <String>[] : q.options;
  final letters = q.kind == 'tf' ? 'TF' : 'ABCDE';
  for (var i = 0; i < rows.length; i++) {
    final letter = i < letters.length ? letters[i] : '${i + 1}';
    b.write(_circle(id++, 914400, y + 45720, 457200, letter));
    b.write(_shapeText(id++, 'Option $letter', 1600200, y, 9600000, 640080, [rows[i]], size: 1900, color: '374151'));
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
  b.write(_shapeText(id++, 'Header', 609600, 274320, 8000000, 400000, [header], size: 1200, color: '6B7280'));
  b.write(_shapeText(id++, 'Progress', 10000000, 274320, 2000000, 400000, ['Answer key'],
      size: 1200, color: '6B7280', align: 'r'));
  b.write(_shapeText(id++, 'Title', 609600, 822960, 10972800, 700000, ['Answer key'], size: 3000, bold: true));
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
  b.write(_shapeText(id++, 'KeyLeft', 609600, 1737360, 5300000, 4800000, left, size: 1500, color: '374151'));
  b.write(_shapeText(id++, 'KeyRight', 6300000, 1737360, 5300000, 4800000, right, size: 1500, color: '374151'));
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
