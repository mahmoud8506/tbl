import 'dart:convert';
import 'dart:typed_data';

/// A very small PDF writer: A4 pages, Helvetica text, headings and lines.
///
/// It is deliberately hand-rolled instead of pulling a rendering engine in, so
/// the export works the same on the web build, the phone and the desktop
/// launcher without shipping fonts or native code.
class PdfDoc {
  final String title;
  final List<List<String>> _pages = [];
  List<String> _current = [];
  double _y = 786;

  static const double _left = 56;
  static const double _bottom = 64;
  static const double _width = 483; // 595 - 56 - 56

  /// Where the flowing text will write next, so a caller that draws at
  /// absolute positions (a table) can start where the text stopped and hand
  /// the cursor back afterwards.
  double get cursorY => _y;
  set cursorY(double v) => _y = v;

  PdfDoc({this.title = 'TBL'}) {
    _pages.add(_current);
  }

  /// PDF text is written in a single-byte encoding here, so anything outside
  /// ASCII is folded to a plain substitute rather than corrupting the file.
  static String _ascii(String s) {
    const map = {'—': '-', '–': '-', '·': '-', '’': "'", '‘': "'", '“': '"', '”': '"', '…': '...', '×': 'x'};
    final buf = StringBuffer();
    for (final rune in s.runes) {
      final ch = String.fromCharCode(rune);
      if (rune >= 32 && rune < 127) {
        buf.write(ch);
      } else if (map.containsKey(ch)) {
        buf.write(map[ch]);
      } else {
        buf.write('?');
      }
    }
    return buf.toString();
  }

  static String _escape(String s) => s.replaceAll('\\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');

  void _breakIfNeeded(double needed) {
    if (_y - needed < _bottom) {
      _current = [];
      _pages.add(_current);
      _y = 786;
    }
  }

  void _line(String text, {double size = 11, bool bold = false, double indent = 0, double gapAfter = 4}) {
    _breakIfNeeded(size + gapAfter);
    final font = bold ? '/F2' : '/F1';
    _current.add('BT $font ${size.toStringAsFixed(1)} Tf ${(_left + indent).toStringAsFixed(1)} ${_y.toStringAsFixed(1)} Td (${_escape(_ascii(text))}) Tj ET');
    _y -= size + gapAfter;
  }

  void heading(String text) => _line(text, size: 19, bold: true, gapAfter: 10);

  void subheading(String text) => _line(text, size: 13, bold: true, gapAfter: 6);

  void text(String text, {double indent = 0}) => _line(text, size: 11, indent: indent);

  void muted(String text, {double indent = 0}) => _line(text, size: 9.5, indent: indent, gapAfter: 3);

  /// Starts a fresh page and puts the flow back at the top.
  void newPage() {
    // A page that was never written to is not worth a blank sheet.
    if (_current.isEmpty) {
      _y = 786;
      return;
    }
    _current = [];
    _pages.add(_current);
    _y = 786;
  }

  /// Absolute text, for layouts the flow writer cannot express (a bubble sheet
  /// placed in a grid, for example).
  void textAt(double x, double y, String text, {double size = 9, bool bold = false}) {
    final font = bold ? '/F2' : '/F1';
    _current.add('BT $font ${size.toStringAsFixed(1)} Tf ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} Td (${_escape(_ascii(text))}) Tj ET');
  }

  void lineAt(double x1, double y1, double x2, double y2, {double width = 0.6, double gray = 0.55}) {
    _current.add(
        '${gray.toStringAsFixed(2)} G ${width.toStringAsFixed(2)} w ${x1.toStringAsFixed(2)} ${y1.toStringAsFixed(2)} m ${x2.toStringAsFixed(2)} ${y2.toStringAsFixed(2)} l S');
  }

  void rectAt(double x, double y, double w, double h, {double width = 0.7, double gray = 0.75}) {
    _current.add(
        '${gray.toStringAsFixed(2)} G ${width.toStringAsFixed(2)} w ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)} re S');
  }

  /// A small circle, drawn as four bezier arcs. Used for answer bubbles.
  void circleAt(double x, double y, double r, {double width = 0.7, double gray = 0.35}) {
    final k = r * 0.5523;
    final b = StringBuffer('${gray.toStringAsFixed(2)} G ${width.toStringAsFixed(2)} w ');
    b.write('${(x + r).toStringAsFixed(2)} ${y.toStringAsFixed(2)} m ');
    b.write('${(x + r).toStringAsFixed(2)} ${(y + k).toStringAsFixed(2)} ${(x + k).toStringAsFixed(2)} ${(y + r).toStringAsFixed(2)} ${x.toStringAsFixed(2)} ${(y + r).toStringAsFixed(2)} c ');
    b.write('${(x - k).toStringAsFixed(2)} ${(y + r).toStringAsFixed(2)} ${(x - r).toStringAsFixed(2)} ${(y + k).toStringAsFixed(2)} ${(x - r).toStringAsFixed(2)} ${y.toStringAsFixed(2)} c ');
    b.write('${(x - r).toStringAsFixed(2)} ${(y - k).toStringAsFixed(2)} ${(x - k).toStringAsFixed(2)} ${(y - r).toStringAsFixed(2)} ${x.toStringAsFixed(2)} ${(y - r).toStringAsFixed(2)} c ');
    b.write('${(x + k).toStringAsFixed(2)} ${(y - r).toStringAsFixed(2)} ${(x + r).toStringAsFixed(2)} ${(y - k).toStringAsFixed(2)} ${(x + r).toStringAsFixed(2)} ${y.toStringAsFixed(2)} c S');
    _current.add(b.toString());
  }

  void gap([double h = 8]) {
    _breakIfNeeded(h);
    _y -= h;
  }

  void rule() {
    _breakIfNeeded(6);
    _current.add('0.85 0.87 0.92 RG 0.7 w ${_left.toStringAsFixed(1)} ${_y.toStringAsFixed(1)} m ${(_left + _width).toStringAsFixed(1)} ${_y.toStringAsFixed(1)} l S');
    _y -= 6;
  }

  Uint8List build() {
    final objects = <String>[];
    final pageCount = _pages.length;
    final firstPageObj = 5;
    final kids = <String>[];
    for (var i = 0; i < pageCount; i++) {
      kids.add('${firstPageObj + i * 2} 0 R');
    }
    objects.add('<< /Type /Catalog /Pages 2 0 R >>');
    objects.add('<< /Type /Pages /Kids [${kids.join(' ')}] /Count $pageCount >>');
    objects.add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
    objects.add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');
    for (var i = 0; i < pageCount; i++) {
      final contentObj = firstPageObj + i * 2 + 1;
      objects.add(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents $contentObj 0 R >>',
      );
      final body = _pages[i].join('\n');
      objects.add('<< /Length ${body.length} >>\nstream\n$body\nendstream');
    }

    final out = StringBuffer('%PDF-1.4\n');
    final offsets = <int>[];
    var size = out.length;
    for (var i = 0; i < objects.length; i++) {
      offsets.add(size);
      final chunk = '${i + 1} 0 obj\n${objects[i]}\nendobj\n';
      out.write(chunk);
      size += chunk.length;
    }
    final xrefAt = size;
    final xref = StringBuffer('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
    for (final o in offsets) {
      xref.write('${o.toString().padLeft(10, '0')} 00000 n \n');
    }
    out.write(xref);
    out.write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R /Info << /Title (${_escape(_ascii(title))}) /Producer (TBL) >> >>\nstartxref\n$xrefAt\n%%EOF\n');
    return Uint8List.fromList(latin1.encode(out.toString()));
  }
}
