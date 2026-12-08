import 'dart:convert';
import 'dart:typed_data';

/// How a row is formatted.
enum XlsxRowStyle { normal, title, header, total }

/// One worksheet: rows of cells (String, num or null) and column widths.
class XlsxSheet {
  XlsxSheet(this.name, {this.widths = const []});

  final String name;

  /// Width of each column, in characters.
  final List<double> widths;

  final List<List<Object?>> rows = [];
  final List<XlsxRowStyle> styles = [];

  void add(List<Object?> cells, [XlsxRowStyle style = XlsxRowStyle.normal]) {
    rows.add(cells);
    styles.add(style);
  }
}

/// Writes a small, valid .xlsx workbook (Office Open XML in a ZIP file).
/// Numbers stay numbers so the owner can add them up in Excel.
class XlsxWriter {
  static const mimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  static Uint8List build(List<XlsxSheet> sheets) {
    final files = <String, String>{
      '[Content_Types].xml': _contentTypes(sheets.length),
      '_rels/.rels': _rootRels,
      'xl/workbook.xml': _workbook(sheets),
      'xl/_rels/workbook.xml.rels': _workbookRels(sheets.length),
      'xl/styles.xml': _styles,
      for (int i = 0; i < sheets.length; i++)
        'xl/worksheets/sheet${i + 1}.xml': _sheet(sheets[i]),
    };
    return _zip({
      for (final e in files.entries) e.key: utf8.encode(e.value),
    });
  }

  /// Spreadsheet letters for a zero-based column (0 -> A, 26 -> AA).
  static String column(int index) {
    var n = index + 1;
    var s = '';
    while (n > 0) {
      s = String.fromCharCode(65 + (n - 1) % 26) + s;
      n = (n - 1) ~/ 26;
    }
    return s;
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      // Characters XML 1.0 does not allow.
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

  /// Sheet names: at most 31 characters, none of : \ / ? * [ ].
  static String _sheetName(String name, int i) {
    final clean = name.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
    final n = clean.isEmpty ? 'Sheet${i + 1}' : clean;
    return n.length > 31 ? n.substring(0, 31) : n;
  }

  // Style ids, see [_styles].
  static int _style(XlsxRowStyle row, Object? value) {
    switch (row) {
      case XlsxRowStyle.title:
        return 3;
      case XlsxRowStyle.header:
        return 4;
      case XlsxRowStyle.total:
        return value is num ? 6 : 5;
      case XlsxRowStyle.normal:
        if (value is double) return 1;
        if (value is int) return 7;
        return 0;
    }
  }

  static String _sheet(XlsxSheet sheet) {
    final b = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
    );

    final header = sheet.styles.indexOf(XlsxRowStyle.header);
    if (header >= 0) {
      // Keep the column headings visible while scrolling.
      b.write(
        '<sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="${header + 1}" topLeftCell="A${header + 2}" '
        'activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews>',
      );
    }

    if (sheet.widths.isNotEmpty) {
      b.write('<cols>');
      for (int i = 0; i < sheet.widths.length; i++) {
        b.write(
          '<col min="${i + 1}" max="${i + 1}" width="${sheet.widths[i]}" '
          'customWidth="1"/>',
        );
      }
      b.write('</cols>');
    }

    b.write('<sheetData>');
    for (int r = 0; r < sheet.rows.length; r++) {
      final style = sheet.styles[r];
      b.write('<row r="${r + 1}">');
      final cells = sheet.rows[r];
      for (int c = 0; c < cells.length; c++) {
        final v = cells[c];
        final ref = '${column(c)}${r + 1}';
        final s = _style(style, v);
        if (v == null || (v is String && v.isEmpty)) {
          if (style != XlsxRowStyle.normal) b.write('<c r="$ref" s="$s"/>');
        } else if (v is num) {
          if (!v.isFinite) continue;
          b.write('<c r="$ref" s="$s"><v>$v</v></c>');
        } else {
          b.write(
            '<c r="$ref" s="$s" t="inlineStr"><is><t xml:space="preserve">'
            '${_esc(v.toString())}</t></is></c>',
          );
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData>');
    b.write(
      '<pageMargins left="0.5" right="0.5" top="0.75" bottom="0.75" '
      'header="0.3" footer="0.3"/>',
    );
    b.write('</worksheet>');
    return b.toString();
  }

  static String _contentTypes(int sheets) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '${[for (int i = 1; i <= sheets; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
      '</Types>';

  static const _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  static String _workbook(List<XlsxSheet> sheets) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets>'
      '${[for (int i = 0; i < sheets.length; i++) '<sheet name="${_esc(_sheetName(sheets[i].name, i))}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
      '</sheets></workbook>';

  static String _workbookRels(int sheets) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${[for (int i = 1; i <= sheets; i++) '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
      '<Relationship Id="rId${sheets + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  /// 0 text, 1 number 0.00, 2 bold, 3 title, 4 column header,
  /// 5 total text, 6 total number 0.00, 7 whole number.
  static const _styles =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="4">'
      '<font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="14"/><color rgb="FF1E3A8A"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="4">'
      '<fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FF1565C0"/><bgColor indexed="64"/></patternFill></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFE3F2FD"/><bgColor indexed="64"/></patternFill></fill>'
      '</fills>'
      '<borders count="2">'
      '<border><left/><right/><top/><bottom/><diagonal/></border>'
      '<border><left style="thin"><color rgb="FF90A4AE"/></left><right style="thin"><color rgb="FF90A4AE"/></right>'
      '<top style="thin"><color rgb="FF90A4AE"/></top><bottom style="thin"><color rgb="FF90A4AE"/></bottom><diagonal/></border>'
      '</borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="8">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="2" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '<xf numFmtId="0" fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
      '<alignment horizontal="center" vertical="center" wrapText="1"/></xf>'
      '<xf numFmtId="0" fontId="1" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>'
      '<xf numFmtId="2" fontId="1" fillId="3" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>'
      '<xf numFmtId="1" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  // ---- ZIP (stored, no compression): enough for a monthly report ----

  static final List<int> _crcTable = List<int>.generate(256, (n) {
    var c = n;
    for (int k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });

  static int crc32(List<int> data) {
    var crc = 0xFFFFFFFF;
    for (final b in data) {
      crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  static Uint8List _zip(Map<String, List<int>> files) {
    final out = BytesBuilder();
    final central = BytesBuilder();

    void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
    void u32(BytesBuilder b, int v) => b.add([
          v & 0xFF,
          (v >> 8) & 0xFF,
          (v >> 16) & 0xFF,
          (v >> 24) & 0xFF,
        ]);

    for (final e in files.entries) {
      final name = utf8.encode(e.key);
      final data = e.value;
      final crc = crc32(data);
      final offset = out.length;

      // Local file header.
      u32(out, 0x04034b50);
      u16(out, 20); // version needed
      u16(out, 0x0800); // UTF-8 names
      u16(out, 0); // stored
      u16(out, 0); // time
      u16(out, 0x21); // date: 1980-01-01
      u32(out, crc);
      u32(out, data.length);
      u32(out, data.length);
      u16(out, name.length);
      u16(out, 0);
      out.add(name);
      out.add(data);

      // Central directory entry.
      u32(central, 0x02014b50);
      u16(central, 20);
      u16(central, 20);
      u16(central, 0x0800);
      u16(central, 0);
      u16(central, 0);
      u16(central, 0x21);
      u32(central, crc);
      u32(central, data.length);
      u32(central, data.length);
      u16(central, name.length);
      u16(central, 0); // extra
      u16(central, 0); // comment
      u16(central, 0); // disk
      u16(central, 0); // internal attributes
      u32(central, 0); // external attributes
      u32(central, offset);
      central.add(name);
    }

    final centralStart = out.length;
    final centralBytes = central.takeBytes();
    out.add(centralBytes);

    // End of central directory.
    u32(out, 0x06054b50);
    u16(out, 0);
    u16(out, 0);
    u16(out, files.length);
    u16(out, files.length);
    u32(out, centralBytes.length);
    u32(out, centralStart);
    u16(out, 0);

    return out.takeBytes();
  }
}
