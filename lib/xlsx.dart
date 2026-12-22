/// A small, dependency-light reader and writer for Excel .xlsx workbooks.
///
/// MedQ only needs plain sheets of text and numbers, so this writes the
/// minimum a workbook needs (inline strings, no shared string table) and reads
/// whatever Excel, LibreOffice or Google Sheets produce: shared strings,
/// inline strings, formulas and numbers.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class XlsxSheet {
  final String name;
  final List<List<Object?>> rows;
  XlsxSheet(this.name, this.rows);
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// 0 -> A, 25 -> Z, 26 -> AA
String colName(int index) {
  var s = '';
  var n = index + 1;
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

int colIndex(String ref) {
  var n = 0;
  for (var i = 0; i < ref.length; i++) {
    final c = ref.codeUnitAt(i);
    if (c < 65 || c > 90) break;
    n = n * 26 + (c - 64);
  }
  return n - 1;
}

String _sheetXml(List<List<Object?>> rows) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    ..write('<sheetData>');
  for (var r = 0; r < rows.length; r++) {
    b.write('<row r="${r + 1}">');
    final row = rows[r];
    for (var c = 0; c < row.length; c++) {
      final v = row[c];
      if (v == null) continue;
      final ref = '${colName(c)}${r + 1}';
      if (v is num) {
        b.write('<c r="$ref"><v>$v</v></c>');
      } else {
        final text = v.toString();
        if (text.isEmpty) continue;
        b.write('<c r="$ref" t="inlineStr"><is><t xml:space="preserve">${_esc(text)}</t></is></c>');
      }
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

/// Builds an .xlsx file from one or more sheets.
Uint8List buildXlsx(List<XlsxSheet> sheets) {
  final files = <String, String>{};
  files['[Content_Types].xml'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '${[for (var i = 0; i < sheets.length; i++) '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
      '</Types>';
  files['_rels/.rels'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';
  files['xl/workbook.xml'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
      '${[for (var i = 0; i < sheets.length; i++) '<sheet name="${_esc(sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
      '</sheets></workbook>';
  files['xl/_rels/workbook.xml.rels'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${[for (var i = 0; i < sheets.length; i++) '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>'].join()}'
      '<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';
  files['xl/styles.xml'] = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border/></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>'
      '</styleSheet>';
  for (var i = 0; i < sheets.length; i++) {
    files['xl/worksheets/sheet${i + 1}.xml'] = _sheetXml(sheets[i].rows);
  }

  final archive = Archive();
  files.forEach((name, body) {
    final bytes = utf8.encode(body);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  final zipped = ZipEncoder().encode(archive);
  return Uint8List.fromList(zipped!);
}

/// Reads the first sheet of an .xlsx file as a grid of strings.
///
/// Every row keeps its column positions, so a blank cell stays blank rather
/// than shifting the columns after it.
List<List<String>> readXlsx(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  ArchiveFile? find(String name) {
    for (final f in archive.files) {
      if (f.name == name) return f;
    }
    return null;
  }

  String? textOf(ArchiveFile? f) => f == null ? null : utf8.decode(f.content as List<int>, allowMalformed: true);

  // Shared strings.
  final shared = <String>[];
  final sst = textOf(find('xl/sharedStrings.xml'));
  if (sst != null && sst.isNotEmpty) {
    final doc = XmlDocument.parse(sst);
    for (final si in doc.findAllElements('si')) {
      final buf = StringBuffer();
      for (final t in si.findAllElements('t')) {
        buf.write(t.innerText);
      }
      shared.add(buf.toString());
    }
  }

  // Find the first worksheet, following the workbook relationships when we can.
  String sheetPath = 'xl/worksheets/sheet1.xml';
  final wb = textOf(find('xl/workbook.xml'));
  final rels = textOf(find('xl/_rels/workbook.xml.rels'));
  if (wb != null && rels != null) {
    try {
      final sheet = XmlDocument.parse(wb).findAllElements('sheet').first;
      final rid = sheet.getAttribute('r:id') ?? sheet.getAttribute('id');
      if (rid != null) {
        final rel = XmlDocument.parse(rels).findAllElements('Relationship').firstWhere((r) => r.getAttribute('Id') == rid);
        final target = rel.getAttribute('Target');
        if (target != null) {
          sheetPath = target.startsWith('/') ? target.substring(1) : 'xl/$target';
        }
      }
    } catch (_) {}
  }

  final sheetXml = textOf(find(sheetPath)) ?? textOf(find('xl/worksheets/sheet1.xml'));
  if (sheetXml == null) return [];

  final rows = <List<String>>[];
  final doc = XmlDocument.parse(sheetXml);
  for (final row in doc.findAllElements('row')) {
    final cells = <String>[];
    for (final c in row.findElements('c')) {
      final ref = c.getAttribute('r') ?? '';
      final idx = ref.isEmpty ? cells.length : colIndex(ref);
      final type = c.getAttribute('t');
      String value;
      if (type == 's') {
        final v = c.findElements('v').isEmpty ? '' : c.findElements('v').first.innerText;
        final n = int.tryParse(v.trim()) ?? -1;
        value = (n >= 0 && n < shared.length) ? shared[n] : '';
      } else if (type == 'inlineStr') {
        value = c.findAllElements('t').map((e) => e.innerText).join();
      } else {
        final v = c.findElements('v').isEmpty ? '' : c.findElements('v').first.innerText;
        value = v;
      }
      while (cells.length < idx) {
        cells.add('');
      }
      if (cells.length == idx) {
        cells.add(value);
      } else {
        cells[idx] = value;
      }
    }
    rows.add(cells);
  }
  return rows;
}
