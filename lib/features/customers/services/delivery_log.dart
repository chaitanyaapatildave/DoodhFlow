import 'dart:convert';
import '../models/customer_model.dart';

/// One customer column of a delivery-log sheet.
class LogCustomer {
  LogCustomer({
    required this.name,
    required this.column,
    this.block = 0,
    String? source,
  }) : source = source ?? 'column ${DeliveryLog.columnLetters(column)}';

  final String name;

  /// Zero-based sheet column, for the preview.
  final int column;

  /// Which block of records (one row of names and its dates) it came from.
  final int block;

  /// Where it is in the workbook, e.g. "Sheet2 column C", for the preview.
  final String source;

  String phone = '';

  /// From a customer list's date column when it has no milk quantities:
  /// the earliest date given, used as the delivery start date.
  String startDate = '';
  String address = '';
  String area = '';

  /// yyyy-MM-dd -> delivered millilitres (only days with milk).
  final Map<String, int> deliveriesMl = {};

  /// Dates whose cell is an explicit 0: the sheet says "no milk".
  final Set<String> zeroDates = {};

  /// Dates whose cell is blank, "-" or ".": the sheet does not say.
  /// Never saved as "no milk" unless the owner chooses so on import.
  final Set<String> blankDates = {};

  /// Cells that could not be read; the customer is not imported until
  /// they are fixed (nothing is guessed).
  final List<String> problems = [];

  /// Notes that do not stop the import, e.g. a missing, invalid,
  /// conflicting or shared mobile number. Such a customer is saved
  /// incomplete, without a mobile, for the owner to correct.
  final List<String> warnings = [];

  /// Set once the sheet gave conflicting mobiles: none of them is used.
  bool phoneRejected = false;

  /// Drops the mobile (never guessed or invented) and notes why.
  void rejectPhone(String why) {
    phone = '';
    phoneRejected = true;
    warnings.add(why);
  }

  /// Uses [p] unless the sheet already gave another mobile.
  void offerPhone(String p, String where) {
    if (p.isEmpty || phoneRejected) return;
    if (phone.isEmpty) {
      phone = p;
    } else if (phone != p) {
      rejectPhone('Two mobile numbers ($phone$where and $p); '
          'saved without a mobile');
    }
  }
}

/// One worksheet of an uploaded file.
class LogSheet {
  LogSheet(this.name, this.status, {this.months = const []});

  final String name;

  /// 'delivery log', 'customer details', 'empty' or 'not recognised'.
  final String status;

  /// yyyy-MM of the records found in it.
  final List<String> months;
}

/// A row of a customer details table (name and mobile columns).
class _Detail {
  _Detail({
    required this.name,
    required this.phone,
    required this.address,
    required this.area,
    required this.source,
    this.column = 0,
    this.date,
    this.ml,
    this.problems = const [],
  });

  final String name;
  final String phone;
  final String address;
  final String area;
  final String source;

  /// Column of the name, for the preview.
  final int column;

  /// The row's date (yyyy-MM-dd) and milk, when the list has them.
  final String? date;
  final int? ml;
  final List<String> problems;
}

/// What one upload would change for one sheet customer.
class LogPlan {
  /// Existing customer this column matched, or null.
  String? customerId;

  /// Fields for a new incomplete customer (no createdAt/businessId yet).
  Map<String, dynamic>? newCustomer;

  /// Previously empty details to fill on the matched customer.
  final Map<String, String> fieldUpdates = {};

  /// yyyy-MM-dd -> ml, days not saved yet.
  final Map<String, int> deliveriesToCreate = {};

  /// Days already saved with the same quantity.
  int skippedDeliveries = 0;

  /// Reasons nothing is saved for this customer.
  final List<String> conflicts = [];

  /// Notes that do not stop the import (see [LogCustomer.warnings]).
  final List<String> warnings = [];

  /// Sheet days with an explicit 0, from the delivery start date on, not
  /// yet saved: saved as "missed" so billing can reconcile the month.
  final Set<String> noMilkToCreate = {};

  /// Blank or "." days, from the delivery start date on, not yet saved.
  /// Saved as "missed" only when the owner explicitly chooses so on the
  /// import screen; otherwise the month stays unreconciled (not billed)
  /// until the owner records those days.
  final Set<String> blankToCreate = {};

  /// Set by the import service: imported days already saved without a
  /// rate (not in an invoiced month), which a confirmed bulk rate prices.
  final List<String> unpricedSaved = [];

  /// Set by the import service: the bulk milk type, rate and delivery
  /// person may be set for this customer (new, or saved incomplete with
  /// none yet). Customers with their own settings keep them.
  bool canSetBilling = false;

  /// Set by the import service: a saved incomplete customer that already
  /// has its own milk type, delivery person and rate. With the owner's
  /// confirmed daily quantity it becomes active and keeps those settings.
  bool canActivateOwn = false;

  /// Set by the import service: today's delivery is already saved, so
  /// new settings take effect from tomorrow (as the rules require).
  bool deliveredToday = false;

  /// Stable identity of the sheet column ([DeliveryLog.importKey]).
  String importKey = '';

  /// The column is matched for the first time: the import link that
  /// keeps it on this customer is saved with it.
  bool linkToCreate = false;

  /// For a conflict the owner can resolve: the saved customers this
  /// column may be. The owner picks one, or a new customer.
  final List<CustomerModel> candidates = [];

  bool get hasChanges =>
      newCustomer != null ||
      linkToCreate ||
      fieldUpdates.isNotEmpty ||
      deliveriesToCreate.isNotEmpty ||
      noMilkToCreate.isNotEmpty;

  /// What an import changes with the confirmed bulk settings and/or the
  /// owner's choice to save blank cells as no-milk days.
  bool hasChangesWith({required bool pricing, bool blanks = false}) =>
      hasChanges ||
      (pricing && (canSetBilling || canActivateOwn)) ||
      (blanks && blankToCreate.isNotEmpty);
}

/// A sheet with dates down the first column, customer names as column
/// headers, daily milk quantities under each name, and optional rows
/// labelled phone / address / area.
class DeliveryLog {
  DeliveryLog(
    this.customers,
    this.headerRow, {
    this.sheets = const [],
    this.notes = const [],
    this.duplicateDays = 0,
  });

  final List<LogCustomer> customers;

  /// Zero-based index of the first customer-name row.
  final int headerRow;

  /// Every worksheet of the file and what it held.
  final List<LogSheet> sheets;

  /// Columns that were found but could not be used, with the reason.
  final List<String> notes;

  /// Same day and quantity given twice (e.g. in two sheets), counted once.
  final int duplicateDays;

  /// yyyy-MM of every delivery, sorted.
  List<String> get months => {
        for (final c in customers)
          for (final d in c.deliveriesMl.keys) d.substring(0, 7),
      }.toList()
        ..sort();

  int get deliveryCount =>
      customers.fold(0, (a, c) => a + c.deliveriesMl.length);

  int get totalMl => customers.fold(
        0,
        (a, c) => a + c.deliveriesMl.values.fold(0, (x, y) => x + y),
      );

  static String _key(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[\s_\-\.\/\\\(\)\[\]:#*,]+'), '');

  static String _norm(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Owner's choice for a conflict: the column is a new customer.
  static const newCustomerChoice = '__new__';

  /// Stable identity of a sheet column: its header name as written in
  /// the sheet (namesakes are already told apart there, e.g. "s.patil
  /// (2)"). Saved as an import link to the customer, so renaming the
  /// customer or changing its mobile in the app never breaks the match.
  /// A Firestore-safe document id: 'n_' + hex of the UTF-8 name.
  static String importKey(String sheetName) {
    final bytes = utf8.encode(_norm(sheetName));
    final hex = StringBuffer('n_');
    for (final b in bytes) {
      hex.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString();
  }

  static const _phoneKeys = [
    'phone', 'mobile', 'mobileno', 'mobilenumber', 'phoneno', 'phonenumber',
    'contact', 'contactno', 'contactnumber', 'mob', 'mobno', 'whatsapp',
    'whatsappno', 'cell', 'cellno', 'मोबाईल', 'मोबाइल', 'फोन', 'फ़ोन',
    'मोबाईलनंबर', 'मोबाइलनंबर', 'मोबाईलक्रमांक', 'मोबाइलनंबर',
    'संपर्क', 'संपर्कक्रमांक', 'संपर्कनंबर', 'फोननंबर',
  ];
  static const _addressKeys = ['address', 'addr', 'पत्ता', 'पता'];
  static const _areaKeys = [
    'area', 'locality', 'village', 'colony', 'route', 'विभाग', 'परिसर',
    'गाव', 'गांव', 'क्षेत्र', 'इलाका',
  ];
  static const _totalKeys = [
    'total', 'sum', 'grandtotal', 'एकूण', 'कुल', 'टोटल',
    'totals', 'toal', 'totl', 'totel', 'totle', 'subtotal',
    // Daily totals rows ("sell 54, 56, ...").
    'sell', 'sale', 'sales', 'totalsale', 'विक्री', 'बिक्री',
  ];
  static const _nameKeys = [
    'name', 'customername', 'customer', 'nameofcustomer', 'fullname',
    'नाव', 'नाम', 'ग्राहक', 'ग्राहकाचेनाव', 'ग्राहककानाम',
  ];
  static const _dateKeys = [
    'date', 'day', 'deliverydate', 'startdate', 'joiningdate', 'dt',
    'दिनांक', 'तारीख', 'तारीक',
  ];
  static const _qtyKeys = [
    'qty', 'quantity', 'milk', 'litre', 'liter', 'litres', 'liters', 'ltr',
    'quantitylitres', 'milkqty', 'दूध', 'लिटर', 'मात्रा',
  ];
  static const _rateKeys = [
    'rate', 'price', 'raterupees', 'rateperlitre', 'ratelitre', 'दर',
  ];

  static String _text(dynamic value) {
    if (value == null) return '';
    if (value is double &&
        value.isFinite &&
        value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toString().trim();
  }

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// A date cell, or null if the cell is not a date.
  static String? dateOf(dynamic value) {
    String? iso(int y, int m, int d) {
      if (y < 100) y += 2000;
      if (y < 2000 || y > 2100) return null;
      final dt = DateTime.utc(y, m, d);
      if (dt.year != y || dt.month != m || dt.day != d) return null;
      return dt.toIso8601String().substring(0, 10);
    }

    if (value is DateTime) return iso(value.year, value.month, value.day);

    if (value is num) {
      // Excel serial number (days since 1899-12-30).
      if (value != value.truncate() || value < 20000 || value > 80000) {
        return null;
      }
      final dt = DateTime.utc(1899, 12, 30).add(Duration(days: value.toInt()));
      return iso(dt.year, dt.month, dt.day);
    }

    final t = _text(value).toLowerCase();
    if (t.isEmpty) return null;

    final serial = int.tryParse(t);
    if (serial != null) return dateOf(serial);

    var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[ t].*)?$')
        .firstMatch(t);
    if (m != null) {
      return iso(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    }

    // Day first, as written in India.
    m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})$').firstMatch(t);
    if (m != null) {
      return iso(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
    }

    m = RegExp(r'^(\d{1,2})[-/ ]([a-z]{3})[a-z]*[-/ ,]+(\d{2,4})$')
        .firstMatch(t);
    if (m != null && _months.containsKey(m[2])) {
      return iso(int.parse(m[3]!), _months[m[2]]!, int.parse(m[1]!));
    }

    return null;
  }

  /// Millilitres in a quantity cell: null for no delivery (blank, 0, -);
  /// throws [FormatException] for a cell that cannot be read.
  /// Suggested daily quantity from the delivery history: the quantity
  /// delivered on most days (ties: the larger). Null with no milk days.
  /// Only a suggestion: the owner confirms or changes it on import.
  static int? suggestedDailyMl(Map<String, int> deliveriesMl) {
    final counts = <int, int>{};
    for (final ml in deliveriesMl.values) {
      if (ml > 0) counts[ml] = (counts[ml] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final best = counts.entries.reduce((a, b) =>
        b.value > a.value || (b.value == a.value && b.key > a.key) ? b : a);
    return best.key;
  }

  /// The cell is an explicit zero quantity (0, "0", "0 L"), not blank.
  static bool zeroCell(dynamic value) {
    if (value is num) return value == 0;
    final t = _text(value).toLowerCase();
    final m = RegExp(r'^(\d+(?:\.\d+)?)\s*[a-zमिलीटर]*$').firstMatch(t);
    return m != null && double.parse(m[1]!) == 0;
  }

  static int? quantityMl(dynamic value) {
    if (value == null) return null;

    double? litres;

    if (value is num) {
      litres = value.toDouble();
    } else {
      final t = _text(value).toLowerCase();
      if (t.isEmpty || t == '-' || t == '–' || t == '.') return null;

      final m = RegExp(
        r'^(\d+(?:\.\d+)?)\s*(ml|मिली|l|ltr|litre|liter|litres|liters|लिटर)?$',
      ).firstMatch(t);
      if (m == null) throw FormatException('"$t"');

      final n = double.parse(m[1]!);
      litres = (m[2] == 'ml' || m[2] == 'मिली') ? n / 1000 : n;
    }

    if (!litres.isFinite || litres < 0) throw FormatException('"$value"');
    if (litres == 0) return null;
    if (litres > 100) throw FormatException('"$value" litres');

    final ml = (litres * 1000).round();
    if (ml <= 0) throw FormatException('"$value"');
    return ml;
  }

  /// Ten-digit mobile, '' when blank; throws for an invalid number.
  static String phoneOf(dynamic value) {
    var raw = _text(value);
    if (raw.isEmpty || raw == '-') return '';
    // Excel may show a long number as 9.87654321E+09.
    if (RegExp(r'^\d(\.\d+)?e\+?\d+$', caseSensitive: false).hasMatch(raw)) {
      final n = double.tryParse(raw);
      if (n != null && n == n.truncateToDouble()) raw = n.toInt().toString();
    }
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 12 && digits.startsWith('91')) {
      digits = digits.substring(2);
    } else if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (!RegExp(r'^[6-9][0-9]{9}$').hasMatch(digits)) {
      throw FormatException(raw);
    }
    return digits;
  }

  /// Spreadsheet letters for a zero-based column (0 -> A, 26 -> AA).
  static String columnLetters(int column) {
    var n = column + 1;
    var s = '';
    while (n > 0) {
      final r = (n - 1) % 26;
      s = String.fromCharCode(65 + r) + s;
      n = (n - 1) ~/ 26;
    }
    return s;
  }

  /// Reads one sheet, or returns null if [rows] is not a delivery log (for
  /// example a customer list), so other formats are unaffected.
  static DeliveryLog? read(List<List<dynamic>> rows) =>
      readWorkbook({'Sheet1': rows});

  /// Reads every worksheet of a workbook. Sheet names are only labels: the
  /// month and year of each record come from its own date. A sheet may hold
  /// several months, each under its own row of customer names. Columns with
  /// the same customer in different sheets or months become one customer.
  ///
  /// Returns null when no sheet is a delivery log.
  static DeliveryLog? readWorkbook(Map<String, List<List<dynamic>>> workbook) {
    final multi = workbook.length > 1;
    final entries = <LogCustomer>[];
    final details = <_Detail>[];
    final sheets = <LogSheet>[];
    final notes = <String>[];
    var blocks = 0;
    var completeList = false;
    int? headerRow;

    for (final sheet in workbook.entries) {
      final r = _readSheet(
        sheet.key,
        sheet.value,
        multi: multi,
        firstBlock: blocks,
        notes: notes,
        details: details,
      );
      blocks += r.blocks;
      if (r.completeList) completeList = true;
      headerRow ??= r.headerRow;
      entries.addAll(r.customers);
      sheets.add(r.info);
    }

    if (entries.isEmpty) {
      // No dates-by-customer sheet. A customer list in any other layout
      // (name, date, address, mobile... in any order) is imported the same
      // way: what is valid is saved, what is missing stays empty. The full
      // customer template (with quantity and rate) keeps its own importer.
      if (details.isEmpty || completeList) return null;

      for (int i = 0; i < details.length; i++) {
        final d = details[i];
        final c = LogCustomer(
          name: d.name,
          column: d.column,
          block: -(i + 1), // each row on its own: same-name rows merge
          source: d.source,
        );
        c.problems.addAll(d.problems);
        try {
          c.phone = phoneOf(d.phone);
        } on FormatException {
          c.rejectPhone('Invalid mobile number "${d.phone}"; '
              'saved without a mobile');
        }
        c.address = d.address;
        c.area = d.area;
        if (d.date != null) {
          if (d.ml != null) {
            c.deliveriesMl[d.date!] = d.ml!;
          } else {
            c.startDate = d.date!;
          }
        }
        entries.add(c);
      }
      details.clear();
    }

    // ---- One customer per name (and mobile) across sheets and months ----
    final groups = <String, List<LogCustomer>>{};
    for (final e in entries) {
      groups.putIfAbsent(_norm(e.name), () => []).add(e);
    }

    final merged = <LogCustomer>[];
    var duplicateDays = 0;

    LogCustomer combine(List<LogCustomer> same) {
      if (same.length == 1) return same.single;
      final first = same.first;
      final c = LogCustomer(
        name: first.name,
        column: first.column,
        block: first.block,
        source: same.map((e) => e.source).join('; '),
      );
      for (final e in same) {
        c.problems.addAll(e.problems);
        for (final w in e.warnings) {
          if (!c.warnings.contains(w)) c.warnings.add(w);
        }
        if (e.phoneRejected) c.phoneRejected = true;
      }
      for (final e in same) {
        c.offerPhone(e.phone, ' in ${e.source}');
        if (e.startDate.isNotEmpty &&
            (c.startDate.isEmpty || e.startDate.compareTo(c.startDate) < 0)) {
          c.startDate = e.startDate;
        }
      }
      final addresses = {
        for (final e in same)
          if (e.address.trim().isNotEmpty) e.address.trim(),
      };
      final areas = {
        for (final e in same)
          if (e.area.trim().isNotEmpty) e.area.trim(),
      };
      if (addresses.length > 1) {
        c.problems.add('Different address in the sheets: ${addresses.join(' / ')}');
      } else if (addresses.length == 1) {
        c.address = addresses.single;
      }
      if (areas.length > 1) {
        c.problems.add('Different area in the sheets: ${areas.join(' / ')}');
      } else if (areas.length == 1) {
        c.area = areas.single;
      }
      for (final e in same) {
        c.zeroDates.addAll(e.zeroDates);
        c.blankDates.addAll(e.blankDates);
        for (final d in e.deliveriesMl.entries) {
          final saved = c.deliveriesMl[d.key];
          if (saved == null) {
            c.deliveriesMl[d.key] = d.value;
          } else if (saved == d.value) {
            duplicateDays++;
          } else {
            c.problems.add(
              '${d.key} has ${saved / 1000} L and ${d.value / 1000} L '
              'in different places',
            );
          }
        }
      }
      return c;
    }

    for (final group in groups.values) {
      if (group.length == 1) {
        merged.add(group.single);
        continue;
      }

      String others(LogCustomer a) =>
          group.where((b) => !identical(a, b)).map((b) => b.source).join(', ');

      bool sharesBlock(List<LogCustomer> list) => list.any(
            (a) => list.any((b) => !identical(a, b) && a.block == b.block),
          );

      final phones = {
        for (final e in group)
          if (e.phone.isNotEmpty) e.phone,
      };

      if (phones.length <= 1) {
        if (sharesBlock(group)) {
          // Two columns of one month with no way to tell them apart.
          for (final a in group) {
            a.warnings.add(
              'Same name as ${others(a)}, and no distinct mobile number: '
              'kept as a separate customer',
            );
          }
          merged.addAll(group);
        } else {
          merged.add(combine(group));
        }
        continue;
      }

      // Several mobiles: one customer per mobile number.
      for (final a in group.where((e) => e.phone.isEmpty)) {
        a.warnings.add(
          'Same name as ${others(a)}, and no mobile number to tell '
          'which customer this is: kept as a separate customer',
        );
        merged.add(a);
      }
      for (final p in phones) {
        final same = group.where((e) => e.phone == p).toList();
        if (sharesBlock(same)) {
          for (final a in same) {
            a.warnings.add(
              'Same name as ${others(a)}, and no distinct mobile number: '
              'kept as a separate customer',
            );
          }
          merged.addAll(same);
        } else {
          merged.add(combine(same));
        }
      }
    }

    // Keep the sheet order.
    int order(LogCustomer c) =>
        entries.indexWhere((e) => c.source.split('; ').first == e.source);
    merged.sort((a, b) => order(a).compareTo(order(b)));

    // ---- Customer details tables (name + mobile) fill in what is missing ----
    final byName = <String, List<_Detail>>{};
    for (final d in details) {
      byName.putIfAbsent(_norm(d.name), () => []).add(d);
    }

    for (final c in merged) {
      final list = byName[_norm(c.name)];
      if (list == null) continue;

      final namesakes =
          merged.where((m) => _norm(m.name) == _norm(c.name)).length;
      if (namesakes > 1) continue; // reported above, never guessed

      final phones = <String>{};
      for (final d in list) {
        try {
          final p = phoneOf(d.phone);
          if (p.isNotEmpty) phones.add(p);
        } on FormatException {
          c.warnings.add('Invalid mobile number "${d.phone}" in ${d.source}; '
              'not used');
        }
      }

      if (phones.length > 1) {
        c.rejectPhone(
          'Customer details have several mobile numbers for this name '
          '(${phones.join(', ')}); saved without a mobile',
        );
      } else if (phones.length == 1) {
        c.offerPhone(phones.single, '');
      }

      if (list.length == 1) {
        if (c.address.isEmpty) c.address = list.single.address;
        if (c.area.isEmpty) c.area = list.single.area;
      }
    }

    return DeliveryLog(
      merged,
      headerRow ?? 0,
      sheets: sheets,
      notes: notes,
      duplicateDays: duplicateDays,
    );
  }

  static ({
    List<LogCustomer> customers,
    LogSheet info,
    int blocks,
    int? headerRow,
    bool completeList,
  }) _readSheet(
    String sheetName,
    List<List<dynamic>> rows, {
    required bool multi,
    required int firstBlock,
    required List<String> notes,
    required List<_Detail> details,
  }) {
    String where(int column) => multi
        ? '$sheetName column ${columnLetters(column)}'
        : 'column ${columnLetters(column)}';
    bool blank(List<dynamic> row) => row.every((c) => _text(c).isEmpty);
    dynamic cell(List<dynamic> row, int c) => c < row.length ? row[c] : null;
    String firstKey(List<dynamic> row) =>
        row.isEmpty ? '' : _key(_text(row.first));
    String infoKind(String k) => _phoneKeys.contains(k)
        ? 'phone'
        : _addressKeys.contains(k)
            ? 'address'
            : _areaKeys.contains(k)
                ? 'area'
                : '';
    bool isNumber(dynamic v) =>
        v is num || double.tryParse(_text(v).replaceAll(',', '')) != null;

    if (rows.every(blank)) {
      return (
        customers: <LogCustomer>[],
        info: LogSheet(sheetName, 'empty'),
        blocks: 0,
        headerRow: null,
        completeList: false,
      );
    }

    // ---- Customer lists: a header row with a name column and at least one
    // detail column (mobile, address, area, date or quantity), columns in
    // any order. One row per customer, or one row per customer per day.
    final used = <int>{};
    var hasDetails = false;
    var completeList = false;
    for (int i = 0; i < rows.length; i++) {
      if (used.contains(i)) continue;
      final keys = rows[i].map((c) => _key(_text(c))).toList();
      final nameCol = keys.indexWhere(_nameKeys.contains);
      if (nameCol < 0) continue;
      // Labels under (or in) a row of dates belong to a dates-across log
      // ("DATE | 1-Nov | ... " then "Name | ... | Address | Phone No"), not
      // to a one-row-per-customer list: reading it as a list would drop
      // every day's milk.
      bool datesRow(List<dynamic> r) =>
          r.where((v) => dateOf(v) != null).length >= 3;
      var above = i - 1;
      while (above >= 0 && blank(rows[above])) {
        above--;
      }
      if (datesRow(rows[i]) || (above >= 0 && datesRow(rows[above]))) {
        continue;
      }
      final phoneCol = keys.indexWhere(_phoneKeys.contains);
      final addressCol = keys.indexWhere(_addressKeys.contains);
      final areaCol = keys.indexWhere(_areaKeys.contains);
      final dateCol = keys.indexWhere(_dateKeys.contains);
      final qtyCol = keys.indexWhere(_qtyKeys.contains);
      final rateCol = keys.indexWhere(_rateKeys.contains);
      if (phoneCol < 0 &&
          addressCol < 0 &&
          areaCol < 0 &&
          dateCol < 0 &&
          qtyCol < 0) {
        continue;
      }
      // The full customer template (quantity and rate per customer) keeps
      // its own importer.
      if (qtyCol >= 0 && rateCol >= 0) completeList = true;
      hasDetails = true;
      used.add(i);
      for (int j = i + 1; j < rows.length; j++) {
        final row = rows[j];
        if (blank(row)) break;
        used.add(j);
        final name = _text(cell(row, nameCol));
        if (name.isEmpty || _totalKeys.contains(_key(name))) continue;
        final problems = <String>[];
        final date = dateCol < 0 ? null : dateOf(cell(row, dateCol));
        if (dateCol >= 0 && date == null && _text(cell(row, dateCol)).isNotEmpty) {
          problems.add('Unreadable date "${_text(cell(row, dateCol))}"');
        }
        int? ml;
        if (qtyCol >= 0) {
          try {
            ml = quantityMl(cell(row, qtyCol));
          } on FormatException catch (e) {
            problems.add('Unreadable quantity ${e.message}');
          }
        }
        details.add(_Detail(
          name: name,
          phone: phoneCol < 0 ? '' : _text(cell(row, phoneCol)),
          address: addressCol < 0 ? '' : _text(cell(row, addressCol)),
          area: areaCol < 0 ? '' : _text(cell(row, areaCol)),
          source: multi ? '$sheetName row ${j + 1}' : 'Row ${j + 1}',
          column: nameCol,
          date: date,
          ml: ml,
          problems: problems,
        ));
      }
    }

    final dateCount =
        rows.where((r) => r.isNotEmpty && dateOf(r.first) != null).length;

    final customers = <LogCustomer>[];
    final months = <String>{};
    var blocks = 0;
    int? headerRow;

    if (dateCount >= 3) {
      List<LogCustomer>? current;
      var currentHasDates = false;
      var blockDates = <String>{};
      final infoColumns = <int, String>{};
      final datedInfo = <int>{};
      final appliedKinds = <String>{};
      final pending = <List<dynamic>>[];

      void applyInfo(List<dynamic> row, List<LogCustomer> to) {
        final kind = infoKind(firstKey(row));
        for (final cu in to) {
          final value = cell(row, cu.column);
          if (kind == 'phone') {
            try {
              cu.offerPhone(phoneOf(value), '');
            } on FormatException {
              cu.rejectPhone('Invalid mobile number "${_text(value)}"; '
                  'saved without a mobile');
            }
          } else if (kind == 'address') {
            if (_text(value).isNotEmpty) cu.address = _text(value);
          } else if (kind == 'area') {
            if (_text(value).isNotEmpty) cu.area = _text(value);
          }
        }
      }

      void closeBlock() {
        for (final c in datedInfo) {
          notes.add(
            '${where(c)} "${infoColumns[c]}" lists values by date, not '
            'under a customer name, so they were not used',
          );
        }
        datedInfo.clear();
        infoColumns.clear();
        final block = current;
        if (block != null && !currentHasDates) {
          // A title row, not a month of records.
          customers.removeWhere(block.contains);
          blocks--;
          if (blocks == 0) headerRow = null;
        }
      }

      for (int i = 0; i < rows.length; i++) {
        final row = rows[i];
        if (used.contains(i) || blank(row)) continue;

        final date = row.isEmpty ? null : dateOf(row.first);
        if (date != null) {
          final block = current;
          if (block == null) continue;
          currentHasDates = true;
          final repeated = !blockDates.add(date);

          for (final cu in block) {
            int? ml;
            try {
              ml = quantityMl(cell(row, cu.column));
            } on FormatException catch (e) {
              cu.problems.add('Unreadable quantity ${e.message} on $date');
              continue;
            }
            if (ml == null) {
              (zeroCell(cell(row, cu.column)) ? cu.zeroDates : cu.blankDates)
                  .add(date);
              continue;
            }
            if (repeated || cu.deliveriesMl.containsKey(date)) {
              cu.problems.add('Date $date appears more than once');
              continue;
            }
            cu.deliveriesMl[date] = ml;
            months.add(date.substring(0, 7));
          }
          for (final c in infoColumns.keys) {
            if (_text(cell(row, c)).isNotEmpty) datedInfo.add(c);
          }
          continue;
        }

        final kind = infoKind(firstKey(row));
        if (kind.isNotEmpty) {
          // Below its own block of records, or above the next one.
          final block = current;
          if (block != null && !appliedKinds.contains(kind)) {
            applyInfo(row, block);
            appliedKinds.add(kind);
          } else {
            pending.add(row);
          }
          continue;
        }

        if (_totalKeys.contains(firstKey(row))) continue;

        final headerCells = [
          for (int c = 1; c < row.length; c++)
            if (_text(row[c]).isNotEmpty &&
                !isNumber(row[c]) &&
                dateOf(row[c]) == null)
              c,
        ];
        if (headerCells.isEmpty) continue;

        if (row.any((c) => _nameKeys.contains(_key(_text(c))))) {
          closeBlock();
          current = null;
          continue;
        }

        // A row of customer names starts a new block of records.
        closeBlock();
        final block = <LogCustomer>[];
        current = block;
        currentHasDates = false;
        blockDates = <String>{};
        appliedKinds.clear();
        blocks++;
        headerRow ??= i;

        for (final c in headerCells) {
          final name = _text(row[c]);
          final k = _key(name);
          if (_totalKeys.contains(k)) continue;
          final info = infoKind(k);
          if (info.isNotEmpty) {
            infoColumns[c] = info;
            continue;
          }
          final cu = LogCustomer(
            name: name,
            column: c,
            block: firstBlock + blocks,
            source: where(c),
          );
          block.add(cu);
          customers.add(cu);
        }

        for (final p in pending) {
          if (appliedKinds.add(infoKind(firstKey(p)))) applyInfo(p, block);
        }
        pending.clear();
      }
      closeBlock();
    } else {
      // ---- Dates across the top: one row per customer, one column per day
      // (e.g. "DATE | 1-Nov | 2-Nov | ... | Address", then "Name" rows).
      List<LogCustomer>? current;
      var dateCols = <int, String>{};
      var infoCols = <int, String>{};
      var nameCol = 0;
      var seen = <String, int>{};
      final unused = <int>[];

      for (int i = 0; i < rows.length; i++) {
        final row = rows[i];
        if (used.contains(i)) continue;
        if (blank(row)) {
          // A blank row ends the customer table; anything below it that has
          // no dates of its own (bill notes, remarks) is not a customer.
          current = null;
          continue;
        }

        final dates = <int, String>{
          for (int c = 0; c < row.length; c++)
            if (dateOf(row[c]) != null) c: dateOf(row[c])!,
        };
        if (dates.length >= 3) {
          // A new header row of dates starts a new block.
          dateCols = dates;
          infoCols = {};
          nameCol = -1;
          seen = {};
          current = <LogCustomer>[];
          blocks++;
          headerRow ??= i;
          for (int c = 0; c < row.length; c++) {
            if (dates.containsKey(c)) continue;
            final k = _key(_text(row[c]));
            final kind = infoKind(k);
            if (kind.isNotEmpty) infoCols[c] = kind;
            if (_nameKeys.contains(k)) nameCol = c;
          }
          continue;
        }
        final block = current;
        if (block == null) {
          if (blocks > 0) unused.add(i);
          continue;
        }

        // Label rows under the dates ("Name", "Mobile", ...).
        final keys = [for (final c in row) _key(_text(c))];
        if (keys.any(_nameKeys.contains) ||
            keys.any((k) => infoKind(k).isNotEmpty) &&
                dateCols.keys.every((c) => _text(cell(row, c)).isEmpty)) {
          for (int c = 0; c < keys.length; c++) {
            if (dateCols.containsKey(c)) continue;
            final kind = infoKind(keys[c]);
            if (kind.isNotEmpty) infoCols[c] = kind;
            if (_nameKeys.contains(keys[c])) nameCol = c;
          }
          continue;
        }

        if (nameCol < 0) {
          // No "Name" label: the first column that is not a date or detail.
          nameCol = 0;
          while (dateCols.containsKey(nameCol) ||
              infoCols.containsKey(nameCol)) {
            nameCol++;
          }
        }
        var name = _text(cell(row, nameCol));
        if (name.isEmpty || _totalKeys.contains(_key(name))) continue;

        // Each row is its own customer: a name written twice in one month
        // is two people, so later ones are numbered ("m.patil (2)").
        final count = seen[_norm(name)] = (seen[_norm(name)] ?? 0) + 1;
        if (count > 1) {
          notes.add('Row ${i + 1}: "$name" is already on an earlier row, '
              'so it was saved as "$name ($count)"');
          name = '$name ($count)';
        }

        final cu = LogCustomer(
          name: name,
          column: nameCol,
          block: firstBlock + blocks,
          source: multi ? '$sheetName row ${i + 1}' : 'Row ${i + 1}',
        );
        for (final e in infoCols.entries) {
          final value = cell(row, e.key);
          if (_text(value).isEmpty) continue;
          if (e.value == 'phone') {
            try {
              cu.offerPhone(phoneOf(value), '');
            } on FormatException {
              cu.rejectPhone('Invalid mobile number "${_text(value)}"; '
                  'saved without a mobile');
            }
          } else if (e.value == 'address') {
            cu.address = _text(value);
          } else {
            cu.area = _text(value);
          }
        }
        for (final e in dateCols.entries) {
          int? ml;
          try {
            ml = quantityMl(cell(row, e.key));
          } on FormatException catch (err) {
            cu.problems.add('Unreadable quantity ${err.message} on ${e.value}');
            continue;
          }
          if (ml == null) {
            (zeroCell(cell(row, e.key)) ? cu.zeroDates : cu.blankDates)
                .add(e.value);
            continue;
          }
          cu.deliveriesMl[e.value] = ml;
          months.add(e.value.substring(0, 7));
        }
        block.add(cu);
        customers.add(cu);
      }
      if (unused.isNotEmpty) {
        final at = multi ? '$sheetName rows' : 'Rows';
        notes.add('$at ${unused.map((r) => r + 1).join(', ')} are below the '
            'customer table (after a blank row), so they were not imported');
      }
    }

    final status = blocks > 0
        ? 'delivery log'
        : hasDetails
            ? 'customer details'
            : 'not recognised';

    return (
      customers: customers,
      info: LogSheet(sheetName, status, months: months.toList()..sort()),
      blocks: blocks,
      headerRow: headerRow,
      completeList: completeList,
    );
  }

  /// Dates of imported deliveries still without a rate, between [from] and
  /// [to] (inclusive, yyyy-MM-dd), skipping months in [invoicedMonths]
  /// ('yyyy-MM'). [deliveries] are raw delivery documents with 'date'.
  static List<String> unpricedDates(
    List<Map<String, dynamic>> deliveries, {
    required String from,
    required String to,
    Set<String> invoicedMonths = const {},
  }) {
    final dates = <String>[
      for (final d in deliveries)
        if (d['source'] == 'excel_import' &&
            (d['ratePaise'] as num? ?? 0) == 0 &&
            d['status'] == 'delivered' &&
            '${d['date']}'.compareTo(from) >= 0 &&
            '${d['date']}'.compareTo(to) <= 0 &&
            !invoicedMonths.contains('${d['date']}'.substring(0, 7)))
          '${d['date']}',
    ]..sort();
    return dates;
  }

  /// A mobile number that two or more sheet customers would save (as a
  /// new customer or as a filled-in detail) is kept by none of them:
  /// each is still imported, incomplete and without a mobile, with a
  /// warning. Different names are never merged because of a mobile.
  static void dropSharedPhones(List<LogPlan> plans) {
    String phoneOf(LogPlan p) =>
        (p.newCustomer?['phone'] as String?) ?? p.fieldUpdates['phone'] ?? '';

    final count = <String, int>{};
    for (final p in plans) {
      final phone = phoneOf(p);
      if (phone.isNotEmpty) count[phone] = (count[phone] ?? 0) + 1;
    }

    for (final p in plans) {
      final phone = phoneOf(p);
      if ((count[phone] ?? 0) < 2) continue;
      p.newCustomer?['phone'] = '';
      p.fieldUpdates.remove('phone');
      p.warnings.add(
        'Mobile $phone is used by ${count[phone]} customers in this file; '
        'saved without a mobile. Add the correct number in Edit Customer.',
      );
    }
  }

  /// Works out what an upload changes for [c], comparing with what is
  /// already saved. Pure: nothing is written here.
  ///
  /// [savedDeliveries]: customerId -> date -> delivered ml.
  /// [invoicedMonths]: 'customerId_yyyy-MM' with an invoice.
  static LogPlan plan(
    LogCustomer c, {
    required List<CustomerModel> existing,
    required Map<String, Map<String, int>> savedDeliveries,
    required Set<String> invoicedMonths,
    required String today,
    Map<String, String> links = const {},
    String? resolvedTo,
  }) {
    final plan = LogPlan();
    plan.importKey = importKey(c.name);

    if (c.name.trim().length < 2 || c.name.trim().length > 100) {
      plan.conflicts.add('Invalid customer name');
    }
    plan.conflicts.addAll(c.problems);
    plan.warnings.addAll(c.warnings);
    if (plan.conflicts.isNotEmpty) return plan;

    // ---- Which customer is this? ----
    // A shared mobile never makes two different names one customer: the
    // mobile only confirms a customer whose name also matches.
    CustomerModel? match;
    var phone = c.phone;

    // 1. A column imported before stays on its customer (import link),
    //    whatever the owner renamed it to or whichever mobile it has now.
    // 2. Otherwise the owner's resolution of a conflict.
    // 3. Otherwise name (and mobile). Archived duplicates and customers
    //    linked to another column are never matched by name.
    final linkedId = links[plan.importKey];
    final linkedIds = links.values.toSet();
    final pool = [
      for (final e in existing)
        if (e.status != 'archived' &&
            (!linkedIds.contains(e.id) || e.id == linkedId))
          e,
    ];

    final byName =
        pool.where((e) => _norm(e.name) == _norm(c.name)).toList();
    final byPhone = phone.isEmpty
        ? const <CustomerModel>[]
        : existing.where((e) => e.phone.trim() == phone).toList();
    final byPhoneAndName =
        byPhone.where((e) => byName.contains(e)).toList();

    void dropTakenPhone() {
      final others = byPhone.where((e) => e.id != match?.id).toList();
      if (phone.isNotEmpty && others.isNotEmpty) {
        plan.warnings.add(
          'Mobile $phone is already saved for '
          '${others.map((e) => '"${e.name}"').join(', ')}; '
          'saved without a mobile',
        );
        phone = '';
      }
    }

    void needsChoice(String why) {
      plan.conflicts.add('$why Choose the saved customer, or add a new '
          'customer if this is a different person.');
      plan.candidates.addAll(byName);
    }

    if (resolvedTo != null && resolvedTo != newCustomerChoice) {
      // The owner's choice wins (also over a link it questioned).
      final chosen = existing
          .where((e) => e.id == resolvedTo && e.status != 'archived')
          .toList();
      if (chosen.isEmpty) {
        plan.conflicts.add('The chosen customer is no longer available');
      } else {
        match = chosen.single;
      }
    } else if (linkedId != null && resolvedTo == null) {
      final linked = existing.where((e) => e.id == linkedId).toList();
      if (linked.isEmpty) {
        plan.conflicts.add('The customer this column was imported as '
            'is missing');
      } else {
        match = linked.single;
        // A linked column is trusted, but never blindly: if the sheet's
        // mobile differs from the saved one, the owner is told. For
        // namesakes (columns may have been reordered, swapping "x" and
        // "x (2)") the owner must confirm; differing saved milk on a
        // day is a conflict anyway (checked below).
        final saved = match.phone.trim();
        if (phone.isNotEmpty && saved.isNotEmpty && saved != phone) {
          String base(String n) =>
              _norm(n).replaceFirst(RegExp(r' \(\d+\)$'), '');
          final namesake = existing.any((e) =>
              e.id != match!.id &&
              e.status != 'archived' &&
              base(e.name) == base(c.name));
          if (namesake) {
            plan.conflicts.add('"${c.name}" was imported as "${match.name}" '
                '(mobile $saved), but the sheet has $phone. The columns may '
                'have been reordered: check and choose.');
            plan.candidates.addAll([
              for (final e in existing)
                if (e.status != 'archived' && base(e.name) == base(c.name)) e,
            ]);
          }
          // Otherwise the saved mobile is kept, with a warning (below).
        }
      }
    } else if (resolvedTo == newCustomerChoice) {
      dropTakenPhone();
    } else {
      if (byPhone.isNotEmpty && byPhoneAndName.isEmpty) {
        dropTakenPhone();
      }

      if (byPhoneAndName.length > 1) {
        needsChoice('Several customers named "${c.name}" have mobile '
            '${c.phone}.');
      } else if (byPhoneAndName.length == 1) {
        match = byPhoneAndName.single;
      } else if (byName.length > 1) {
        needsChoice('Several customers are named "${c.name}".');
      } else if (byName.length == 1) {
        final saved = byName.single.phone.trim();
        if (phone.isNotEmpty && saved.isNotEmpty && saved != phone) {
          // Never a silent second customer: the owner decides.
          needsChoice('"${c.name}" is saved with mobile $saved, the '
              'sheet has $phone.');
        } else {
          match = byName.single;
        }
      }
    }
    if (plan.conflicts.isNotEmpty) return plan;

    // Saved with the customer, so the next upload finds it again.
    plan.linkToCreate = linkedId == null;

    String start;

    if (match == null) {
      final dates = c.deliveriesMl.keys.toList()..sort();
      // The earliest milk day, or the date the list gives, else today.
      start = [
        if (dates.isNotEmpty) dates.first,
        if (c.startDate.isNotEmpty) c.startDate,
      ].fold<String>(today, (a, b) => b.compareTo(a) < 0 ? b : a);
      plan.newCustomer = {
        'name': c.name.trim(),
        'phone': phone,
        'address': c.address,
        'area': c.area,
        'productId': '',
        'milkmanId': '',
        'status': 'incomplete',
        'language': '',
        'deliveryStartDate': start,
        'dailyQuantityMl': 0,
        'ratePaise': 0,
      };
    } else {
      plan.customerId = match.id;
      start = match.deliveryStartDate;

      // Fill only what is missing; never blank or overwrite a saved value.
      final saved = {
        'phone': match.phone.trim(),
        'address': match.address.trim(),
        'area': match.area.trim(),
      };
      final sheet = {'phone': phone, 'address': c.address, 'area': c.area};

      for (final field in saved.keys) {
        final old = saved[field]!;
        final now = sheet[field]!.trim();
        if (now.isEmpty || now == old) continue;
        if (old.isEmpty && match.status == 'incomplete') {
          plan.fieldUpdates[field] = now;
        } else if (old.isNotEmpty && field == 'phone') {
          // The saved mobile stays; the sheet's is only reported.
          plan.warnings.add('Saved mobile "$old" kept; sheet has "$now"');
        } else if (old.isNotEmpty) {
          plan.conflicts.add('Saved $field "$old" differs from sheet "$now"');
        }
      }
    }

    // ---- Deliveries ----
    final saved = plan.customerId == null
        ? const <String, int>{}
        : (savedDeliveries[plan.customerId] ?? const <String, int>{});
    final billed = <String>{};

    final dates = c.deliveriesMl.keys.toList()..sort();
    for (final date in dates) {
      final ml = c.deliveriesMl[date]!;
      final savedMl = saved[date];

      if (savedMl != null) {
        if (savedMl == ml) {
          plan.skippedDeliveries++;
        } else {
          plan.conflicts.add(
            '$date: saved ${savedMl / 1000} L, sheet ${ml / 1000} L',
          );
        }
        continue;
      }

      if (date.compareTo(today) > 0) {
        plan.conflicts.add('$date is a future date');
      } else if (date.compareTo(start) < 0) {
        plan.conflicts.add('$date is before the delivery start date $start');
      } else if (plan.customerId != null &&
          invoicedMonths
              .contains('${plan.customerId}_${date.substring(0, 7)}')) {
        billed.add(date.substring(0, 7));
      } else {
        plan.deliveriesToCreate[date] = ml;
      }
    }

    // Blank / "." days: kept apart; saved only on the owner's choice.
    for (final date in c.blankDates.difference(c.deliveriesMl.keys.toSet())) {
      if (saved.containsKey(date)) continue; // recorded already
      if (date.compareTo(start) < 0 || date.compareTo(today) > 0) continue;
      if (plan.customerId != null &&
          invoicedMonths
              .contains('${plan.customerId}_${date.substring(0, 7)}')) {
        continue;
      }
      plan.blankToCreate.add(date);
    }

    // Days the sheet gives as an explicit 0.
    final noMilk = c.zeroDates.difference(c.deliveriesMl.keys.toSet()).toList()
      ..sort();
    for (final date in noMilk) {
      final savedMl = saved[date];
      if (savedMl != null) {
        if (savedMl == 0) {
          plan.skippedDeliveries++;
        } else {
          plan.conflicts.add(
            '$date: saved ${savedMl / 1000} L, sheet 0 L',
          );
        }
        continue;
      }
      // Before the first milk day or in the future: not a delivery day.
      if (date.compareTo(start) < 0 || date.compareTo(today) > 0) continue;
      if (plan.customerId != null &&
          invoicedMonths
              .contains('${plan.customerId}_${date.substring(0, 7)}')) {
        billed.add(date.substring(0, 7));
        continue;
      }
      plan.noMilkToCreate.add(date);
    }

    for (final month in billed) {
      plan.conflicts.add('$month is already billed');
    }

    if (plan.conflicts.isNotEmpty) {
      // Save nothing for this customer until the sheet or app is fixed.
      plan.newCustomer = null;
      plan.fieldUpdates.clear();
      plan.deliveriesToCreate.clear();
      plan.noMilkToCreate.clear();
      plan.blankToCreate.clear();
    }

    return plan;
  }
}
