import 'package:table_parser/table_parser.dart';

class ExcelImportService {
  static const headers = [
    'name',
    'phone',
    'address',
    'area',
    'productId',
    'quantityLitres',
    'rateRupees',
    'milkmanId',
    'deliveryStartDate',
    'language',
  ];

  String cellText(dynamic value) {
    if (value == null) return '';

    if (value is DateTime) {
      return value.toIso8601String().substring(0, 10);
    }

    if (value is double &&
        value.isFinite &&
        value == value.truncateToDouble()) {
      return value.toInt().toString();
    }

    return value.toString().trim();
  }

  List<Map<String, String>> readExcel(List<int> bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('Excel file is empty.');
    }

    final workbook = TableParser.decodeBytes(bytes);

    if (workbook.tables.isEmpty) {
      throw const FormatException('No sheets found.');
    }

    final sheet = workbook.tables.values.first;

    if (sheet.rows.isEmpty) {
      throw const FormatException('No rows found.');
    }

    final columns = sheet.rows.first.map(cellText).toList();

    for (final header in headers) {
      if (!columns.contains(header)) {
        throw FormatException('Missing column: $header');
      }

      if (columns.where((c) => c == header).length > 1) {
        throw FormatException('Duplicate column: $header');
      }
    }

    final records = <Map<String, String>>[];

    for (int i = 1; i < sheet.rows.length; i++) {
      final row = sheet.rows[i];

      if (row.every((cell) => cellText(cell).isEmpty)) {
        continue;
      }

      final record = <String, String>{'rowNumber': '${i + 1}'};

      for (final header in headers) {
        final index = columns.indexOf(header);

        record[header] = index < row.length ? cellText(row[index]) : '';
      }

      records.add(record);

      if (records.length > 500) {
        throw const FormatException('Maximum 500 customers per file.');
      }
    }

    if (records.isEmpty) {
      throw const FormatException('No customer records found.');
    }

    return records;
  }
}
