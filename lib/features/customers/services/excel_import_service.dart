import 'package:table_parser/table_parser.dart';

/// Reads a customer sheet in whatever layout the owner already uses.
///
/// Columns are recognised by common names (English, Marathi, Hindi) in any
/// order, case or spacing; the header row may sit below a title. Missing
/// columns never reject the file: each row is resolved on its own, with safe
/// defaults where the choice is unambiguous, and anything still missing makes
/// only that row invalid, with a reason shown before import.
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

  /// Exact header names per field, after [_key] normalisation.
  static const _exact = <String, List<String>>{
    'name': [
      'name',
      'customername',
      'customer',
      'fullname',
      'custname',
      'naam',
      'नाव',
      'नाम',
      'ग्राहक',
      'ग्राहकाचेनाव',
      'ग्राहककानाम',
    ],
    'phone': [
      'phone',
      'mobile',
      'mobileno',
      'mobilenumber',
      'phoneno',
      'phonenumber',
      'contact',
      'contactno',
      'contactnumber',
      'mob',
      'mobno',
      'whatsapp',
      'whatsappno',
      'मोबाईल',
      'मोबाइल',
      'फोन',
      'फ़ोन',
      'मोबाईलनंबर',
      'मोबाइलनंबर',
    ],
    'address': [
      'address',
      'addr',
      'fulladdress',
      'houseaddress',
      'पत्ता',
      'पता',
    ],
    'area': [
      'area',
      'locality',
      'location',
      'village',
      'gaon',
      'colony',
      'society',
      'route',
      'line',
      'विभाग',
      'परिसर',
      'गाव',
      'गांव',
      'क्षेत्र',
      'इलाका',
    ],
    'productId': [
      'productid',
      'product',
      'milk',
      'milktype',
      'milkproduct',
      'type',
      'item',
      'दूधप्रकार',
      'दूध',
      'प्रकार',
    ],
    'quantityLitres': [
      'quantitylitres',
      'quantity',
      'qty',
      'litres',
      'liters',
      'litre',
      'liter',
      'ltr',
      'dailyquantity',
      'dailyqty',
      'milkquantity',
      'प्रमाण',
      'लिटर',
      'मात्रा',
    ],
    'rateRupees': [
      'raterupees',
      'rate',
      'price',
      'rateperlitre',
      'priceperlitre',
      'दर',
      'भाव',
      'किंमत',
      'कीमत',
    ],
    'milkmanId': [
      'milkmanid',
      'milkman',
      'deliveryboy',
      'deliverystaff',
      'staff',
      'deliveryperson',
      'delivery',
      'दूधवाला',
      'दूधवाले',
    ],
    'deliveryStartDate': [
      'deliverystartdate',
      'startdate',
      'start',
      'from',
      'fromdate',
      'date',
      'joiningdate',
      'सुरुवात',
      'तारीख',
      'दिनांक',
    ],
    'language': ['language', 'lang', 'भाषा'],
  };

  /// Fallback: a header containing one of these words. Order matters
  /// ("milkman" before "milk", "rate per litre" before "litre").
  static const _contains = <MapEntry<String, List<String>>>[
    MapEntry('milkmanId', ['milkman', 'delivery', 'दूधवाल']),
    MapEntry('rateRupees', ['rate', 'price', 'दर', 'किंमत', 'कीमत']),
    MapEntry('phone', ['mobile', 'phone', 'contact', 'whatsapp', 'मोबा']),
    MapEntry('deliveryStartDate', ['date', 'start', 'तारीख', 'दिनांक']),
    MapEntry('language', ['language', 'भाषा']),
    MapEntry('quantityLitres', ['qty', 'quantity', 'litre', 'liter', 'लिटर']),
    MapEntry('productId', ['product', 'milk', 'दूध']),
    MapEntry('address', ['address', 'पत्ता', 'पता']),
    MapEntry('area', ['area', 'village', 'locality', 'route']),
    MapEntry('name', ['name', 'नाव', 'नाम']),
  ];

  static String _key(String header) => header.toLowerCase().replaceAll(
    RegExp(r'[\s_\-\.\/\\\(\)\[\]:#*,]+'),
    '',
  );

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
    return readRows(decodeRows(bytes));
  }

  /// Cells of the first sheet.
  List<List<dynamic>> decodeRows(List<int> bytes) =>
      decodeSheets(bytes).values.first;

  /// Cells of every sheet, in workbook order, by sheet name.
  Map<String, List<List<dynamic>>> decodeSheets(List<int> bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('Excel file is empty.');
    }

    final workbook = TableParser.decodeBytes(bytes);

    if (workbook.tables.isEmpty) {
      throw const FormatException('No sheets found.');
    }

    return {for (final e in workbook.tables.entries) e.key: e.value.rows};
  }

  /// Field -> column index for one candidate header row.
  Map<String, int> _mapColumns(List<dynamic> row) {
    final keys = row.map((c) => _key(cellText(c))).toList();
    final found = <String, int>{};

    for (int i = 0; i < keys.length; i++) {
      if (keys[i].isEmpty) continue;
      for (final field in headers) {
        if (found.containsKey(field)) continue;
        if (keys[i] == _key(field) || _exact[field]!.contains(keys[i])) {
          found[field] = i;
          break;
        }
      }
    }

    for (int i = 0; i < keys.length; i++) {
      if (keys[i].isEmpty || found.containsValue(i)) continue;
      for (final entry in _contains) {
        if (found.containsKey(entry.key)) continue;
        if (entry.value.any(keys[i].contains)) {
          found[entry.key] = i;
          break;
        }
      }
    }

    return found;
  }

  /// Pure: rows of cells -> records keyed by [headers], plus `rowNumber`.
  List<Map<String, String>> readRows(List<List<dynamic>> rows) {
    if (rows.isEmpty) {
      throw const FormatException('No rows found.');
    }

    // The header row is the one in the first 10 that names the most fields.
    int headerIndex = -1;
    Map<String, int> columns = {};

    for (int i = 0; i < rows.length && i < 10; i++) {
      final mapped = _mapColumns(rows[i]);
      if (mapped.containsKey('name') && mapped.length > columns.length) {
        headerIndex = i;
        columns = mapped;
      }
    }

    if (headerIndex < 0) {
      throw const FormatException(
        'Could not find a customer name column. Add a header such as '
        '"Name" or "Customer Name" above the names.',
      );
    }

    final records = <Map<String, String>>[];

    for (int i = headerIndex + 1; i < rows.length; i++) {
      final row = rows[i];

      if (row.every((cell) => cellText(cell).isEmpty)) {
        continue;
      }

      final record = <String, String>{'rowNumber': '${i + 1}'};

      for (final header in headers) {
        final index = columns[header];
        record[header] = index != null && index < row.length
            ? cellText(row[index])
            : '';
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

  // ==========================================
  // ROW RESOLUTION
  // ==========================================

  static const _productWords = <String, List<String>>{
    'cow': ['cow', 'गाय', 'गायीचे', 'gai'],
    'buffalo': [
      'buffalo',
      'buff',
      'म्हैस',
      'म्हशीचे',
      'भैंस',
      'bhains',
      'mhais',
    ],
  };

  static String? _number(String text) {
    final m = RegExp(r'\d+(\.\d+)?').firstMatch(text.replaceAll(',', ''));
    return m?.group(0);
  }

  static String _trimNumber(double v) {
    final s = v.toString();
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  static String? _date(String text, String today) {
    final t = text.trim();
    if (t.isEmpty) return today;

    String? iso(int y, int m, int d) {
      if (y < 100) y += 2000;
      final dt = DateTime.utc(y, m, d);
      if (dt.year != y || dt.month != m || dt.day != d) return null;
      return dt.toIso8601String().substring(0, 10);
    }

    // Excel serial number (days since 1899-12-30).
    final serial = int.tryParse(t);
    if (serial != null) {
      if (serial < 20000 || serial > 80000) return null;
      return DateTime.utc(
        1899,
        12,
        30,
      ).add(Duration(days: serial)).toIso8601String().substring(0, 10);
    }

    var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(t);
    if (m != null) {
      return iso(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    }

    // Day first, as written in India.
    m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})$').firstMatch(t);
    if (m != null) {
      return iso(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    }

    return null;
  }

  /// Picks the one item matching [value] by id or name; when [value] is
  /// blank, the only item if there is exactly one.
  static Map<String, dynamic>? _pick(
    String value,
    List<Map<String, dynamic>> items, {
    Map<String, List<String>> words = const {},
  }) {
    final v = _key(value);

    if (v.isEmpty) return items.length == 1 ? items.first : null;

    for (final pass in [
      (Map<String, dynamic> it) =>
          _key('${it['id']}') == v || _key('${it['name'] ?? ''}') == v,
      (Map<String, dynamic> it) {
        final id = _key('${it['id']}');
        final name = _key('${it['name'] ?? ''}');
        return (name.isNotEmpty && (name.contains(v) || v.contains(name))) ||
            v.contains(id) ||
            (words[id]?.any(v.contains) ?? false);
      },
    ]) {
      final hits = items.where(pass).toList();
      if (hits.length == 1) return hits.first;
      if (hits.length > 1) return null;
    }

    return null;
  }

  /// Normalises [row] in place and returns why it cannot be imported, or
  /// null when it is valid. [products] and [milkmen] are the dairy's own.
  static String? resolveRow(
    Map<String, String> row, {
    required List<Map<String, dynamic>> products,
    required List<Map<String, dynamic>> milkmen,
    required String today,
  }) {
    final name = (row['name'] ?? '').trim();
    row['name'] = name;
    if (name.length < 2 || name.length > 100) return 'Invalid name';

    var phone = (row['phone'] ?? '').replaceAll(RegExp(r'\D'), '');
    if (phone.length == 12 && phone.startsWith('91')) {
      phone = phone.substring(2);
    } else if (phone.length == 11 && phone.startsWith('0')) {
      phone = phone.substring(1);
    }
    row['phone'] = phone;
    if (!RegExp(r'^[6-9][0-9]{9}$').hasMatch(phone)) {
      return 'Invalid mobile number';
    }

    final area = (row['area'] ?? '').trim();
    var address = (row['address'] ?? '').trim();
    if (address.isEmpty) address = area;
    row['area'] = area;
    row['address'] = address;
    if (address.isEmpty || address.length > 500 || area.length > 100) {
      return 'Invalid address or area';
    }

    final product = _pick(
      row['productId'] ?? '',
      products,
      words: _productWords,
    );
    if (product == null) return 'Milk product missing or not found';
    row['productId'] = '${product['id']}';

    final milkman = _pick(row['milkmanId'] ?? '', milkmen);
    if (milkman == null) return 'Delivery staff missing or not found';
    row['milkmanId'] = '${milkman['id']}';

    final qtyText = (row['quantityLitres'] ?? '').toLowerCase();
    var quantity = double.tryParse(_number(qtyText) ?? '');
    if (quantity != null && RegExp(r'\d\s*ml|मिली').hasMatch(qtyText)) {
      quantity = quantity / 1000;
    }
    if (quantity == null ||
        !quantity.isFinite ||
        quantity <= 0 ||
        quantity > 100 ||
        (quantity * 1000).round() <= 0) {
      return 'Invalid milk quantity';
    }
    row['quantityLitres'] = _trimNumber(quantity);

    double? rate = double.tryParse(_number(row['rateRupees'] ?? '') ?? '');
    if ((row['rateRupees'] ?? '').trim().isEmpty &&
        product['ratePaise'] is num) {
      rate = (product['ratePaise'] as num) / 100;
    }
    if (rate == null ||
        !rate.isFinite ||
        rate <= 0 ||
        rate > 1000 ||
        (rate * 100).round() <= 0) {
      return 'Invalid rate';
    }
    row['rateRupees'] = _trimNumber(rate);

    final date = _date(row['deliveryStartDate'] ?? '', today);
    if (date == null) return 'Invalid start date';
    row['deliveryStartDate'] = date;

    final lang = _key(row['language'] ?? '');
    final language = lang.isEmpty
        ? 'en'
        : {
            'mr': 'mr',
            'marathi': 'mr',
            'मराठी': 'mr',
            'hi': 'hi',
            'hindi': 'hi',
            'हिंदी': 'hi',
            'हिन्दी': 'hi',
            'en': 'en',
            'english': 'en',
            'इंग्रजी': 'en',
            'अंग्रेजी': 'en',
          }[lang];
    if (language == null) return 'Invalid language';
    row['language'] = language;

    return null;
  }
}
