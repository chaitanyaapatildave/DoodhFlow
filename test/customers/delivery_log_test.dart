import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:doodhdiary/features/customers/services/delivery_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A month-style sheet: dates down column A, customer names across the
  // header, a "phone" row, daily litres under each name.
  List<List<dynamic>> sheet() => [
        ['Date', 'Ram', 'Sita Patil', 'Total'],
        ['phone', '9876500001', '', ''],
        [DateTime.utc(2026, 11, 1), 1.0, 0.5, 1.5],
        [DateTime.utc(2026, 11, 2), 1.5, '', 1.5],
        ['03/11/2026', '500 ml', 0.5, 1.0],
        [46330.0, 1, 0, 1], // Excel serial for 2026-11-04
        ['Total', 4, 1, 5],
      ];

  group('DeliveryLog.read', () {
    test('detects dates, names, phones and daily quantities', () {
      final log = DeliveryLog.read(sheet())!;

      expect(log.customers.map((c) => c.name), ['Ram', 'Sita Patil']);

      final ram = log.customers[0];
      expect(ram.phone, '9876500001');
      expect(ram.problems, isEmpty);
      expect(ram.deliveriesMl, {
        '2026-11-01': 1000,
        '2026-11-02': 1500,
        '2026-11-03': 500,
        '2026-11-04': 1000,
      });

      final sita = log.customers[1];
      expect(sita.phone, '');
      // Blank and zero cells are not deliveries.
      expect(sita.deliveriesMl, {'2026-11-01': 500, '2026-11-03': 500});
    });

    test('the full customer template keeps its own importer', () {
      expect(
        DeliveryLog.read([
          ['Name', 'Phone', 'Start date', 'Quantity', 'Rate'],
          ['Ram', '9876500001', '2026-11-01', 1, 60],
          ['Sita', '9876500002', '2026-11-02', 1, 60],
          ['Gita', '9876500003', '2026-11-03', 1, 60],
        ]),
        isNull,
      );
    });

    // Regression: a Name | Date | Address | Phone No list failed every row
    // with "Invalid mobile number" / "Duplicate mobile number", because it
    // went to the full-template importer (which also needs product,
    // milkman, quantity and rate).
    test('any other customer list is accepted as it is', () {
      final log = DeliveryLog.read([
        ['Name', 'Date', 'Address', 'Phone No'],
        ['Ram Patil', '01/11/2026', 'Shivaji Nagar', '+91 98765 00001'],
        ['Ram Patil', '02/11/2026', 'Shivaji Nagar', '9876500001'],
        ['Sita', '03/11/2026', 'Station Road', ''],
        ['Gita', '05/11/2026', '', '9.876500003E+09'],
        ['Mohan', '05/11/2026', 'Market', 9876500004.0],
        ['Hari', '06/11/2026', '', '12345'],
      ])!;
      expect(
        log.customers.map((c) => c.name),
        ['Ram Patil', 'Sita', 'Gita', 'Mohan', 'Hari'],
      );
      final ram = log.customers[0];
      expect(ram.phone, '9876500001');
      expect(ram.address, 'Shivaji Nagar');
      expect(ram.startDate, '2026-11-01'); // earliest of its rows
      expect(ram.problems, isEmpty); // repeated rows are one customer
      expect(log.customers[1].phone, ''); // missing: saved as incomplete
      expect(log.customers[1].problems, isEmpty);
      expect(log.customers[2].phone, '9876500003');
      expect(log.customers[3].phone, '9876500004');
      // A wrong number is a warning: the customer is still imported,
      // without a mobile.
      expect(log.customers[4].problems, isEmpty);
      expect(log.customers[4].phone, '');
      expect(log.customers[4].warnings.single, contains('12345'));

      final plan = DeliveryLog.plan(
        log.customers[1],
        existing: const [],
        savedDeliveries: const {},
        invoicedMonths: const {},
        today: '2026-12-08',
      );
      expect(plan.conflicts, isEmpty);
      expect(plan.newCustomer!['status'], 'incomplete');
      expect(plan.newCustomer!['phone'], '');
      expect(plan.newCustomer!['address'], 'Station Road');
      expect(plan.newCustomer!['deliveryStartDate'], '2026-11-03');
    });

    test('a list with a quantity column saves those days', () {
      final log = DeliveryLog.read([
        ['Customer Name', 'Mobile', 'Date', 'Milk'],
        ['Ram', '9876500001', '2026-11-01', 1],
        ['Ram', '9876500001', '2026-11-02', '500 ml'],
        ['Sita', '9876500002', '2026-11-01', 2],
      ])!;
      expect(log.customers[0].deliveriesMl, {
        '2026-11-01': 1000,
        '2026-11-02': 500,
      });
      expect(log.customers[1].deliveriesMl, {'2026-11-01': 2000});
    });

    test('unreadable cells and invalid phones are reported, not guessed', () {
      final log = DeliveryLog.read([
        ['Date', 'Ram', 'Sita'],
        ['Mobile', '12345', '9876500002'],
        ['2026-11-01', 'abc', 1],
        ['2026-11-02', 1, 1],
        ['2026-11-03', 1, 1],
      ])!;
      // The unreadable quantity blocks; the invalid mobile only warns.
      expect(log.customers[0].problems, hasLength(1));
      expect(log.customers[0].warnings.single, contains('12345'));
      expect(log.customers[0].phone, '');
      expect(log.customers[1].problems, isEmpty);
      expect(log.customers[1].phone, '9876500002');
    });

    test('same name with different valid mobiles: separate customers', () {
      final log = DeliveryLog.read([
        ['Date', 'S.PATIL', 'Ram', 'S.patil'],
        ['phone', '9876500005', '9876500002', '9876500020'],
        ['2026-11-01', 1, 1, 2],
        ['2026-11-02', 1, 1, 2],
        ['2026-11-03', 1, 1, 2],
      ])!;
      expect(log.customers[0].problems, isEmpty);
      expect(log.customers[2].problems, isEmpty);
      expect(log.customers[2].deliveriesMl['2026-11-01'], 2000);

      final first = DeliveryLog.plan(
        log.customers[2],
        existing: const [],
        savedDeliveries: const {},
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      expect(first.newCustomer!['phone'], '9876500020');
      expect(first.conflicts, isEmpty);

      final saved = [
        CustomerModel.fromMap('a', {
          'name': 'S.PATIL', 'phone': '9876500005', 'status': 'incomplete',
          'deliveryStartDate': '2026-11-01',
        }),
        CustomerModel.fromMap('b', {
          'name': 'S.patil', 'phone': '9876500020', 'status': 'incomplete',
          'deliveryStartDate': '2026-11-01',
        }),
      ];
      final again = DeliveryLog.plan(
        log.customers[2],
        existing: saved,
        savedDeliveries: {'b': Map.of(log.customers[2].deliveriesMl)},
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      expect(again.customerId, 'b');
      // Only the column's import link is saved (first upload after links).
      expect(again.linkToCreate, isTrue);
      expect(again.deliveriesToCreate, isEmpty);
      expect(again.newCustomer, isNull);
      expect(again.conflicts, isEmpty);
    });

    test('same name with a missing or identical mobile is flagged, not merged',
        () {
      final log = DeliveryLog.read([
        ['Date', 'doshi', 'yadav', 'doshi', 'yadav'],
        ['phone', '9876500001', '9876500007', '', '9876500007'],
        ['2026-11-01', 1, 1, 1, 1],
        ['2026-11-02', 1, 1, 1, 1],
        ['2026-11-03', 1, 1, 1, 1],
      ])!;
      // Kept as four separate customers (never merged), with a warning.
      expect(log.customers, hasLength(4));
      for (final c in log.customers) {
        expect(c.problems, isEmpty);
        expect(c.warnings.single, contains('Same name as column'));
      }
      expect(log.customers[0].warnings.single, contains('column D'));
      expect(log.customers[1].warnings.single, contains('column E'));
      expect(log.customers[2].deliveriesMl, hasLength(3));
    });

    test('a same-named new column does not attach to a saved namesake', () {
      final log = DeliveryLog.read([
        ['Date', 'patel'],
        ['phone', '9876500044'],
        ['2026-11-01', 1],
        ['2026-11-02', 1],
        ['2026-11-03', 1],
      ])!;
      final plan = DeliveryLog.plan(
        log.customers.single,
        existing: [
          CustomerModel.fromMap('p1', {
            'name': 'Patel', 'phone': '9876500037', 'status': 'active',
            'deliveryStartDate': '2026-11-01',
          }),
        ],
        savedDeliveries: const {},
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      // Same name, other mobile: never a silent second customer - the
      // owner chooses (here: a different person).
      expect(plan.customerId, isNull);
      expect(plan.newCustomer, isNull);
      expect(plan.candidates.map((c) => c.id), ['p1']);
      final chosen = DeliveryLog.plan(
        log.customers.single,
        existing: [
          CustomerModel.fromMap('p1', {
            'name': 'Patel', 'phone': '9876500037', 'status': 'active',
            'deliveryStartDate': '2026-11-01',
          }),
        ],
        savedDeliveries: const {},
        invoicedMonths: const {},
        today: '2026-12-07',
        resolvedTo: DeliveryLog.newCustomerChoice,
      );
      expect(chosen.conflicts, isEmpty);
      expect(chosen.newCustomer!['phone'], '9876500044');
    });

    test('the same date twice is reported', () {
      final log = DeliveryLog.read([
        ['Date', 'Ram'],
        ['2026-11-01', 1],
        ['2026-11-01', 2],
        ['2026-11-02', 1],
      ])!;
      expect(log.customers.single.problems.single, contains('2026-11-01'));
    });
  });

  group('DeliveryLog.readWorkbook (all sheets, any months)', () {
    List<List<dynamic>> month(
      int year,
      int month,
      List<String> names, {
      List<dynamic>? phones,
      int days = 3,
      num ml = 1,
    }) =>
        [
          ['Date', ...names],
          if (phones != null) ['Mobile', ...phones],
          for (int d = 1; d <= days; d++)
            [
              '$year-${month.toString().padLeft(2, '0')}-'
                  '${d.toString().padLeft(2, '0')}',
              for (final _ in names) ml,
            ],
        ];

    test('1. a single sheet with one month', () {
      final log = DeliveryLog.readWorkbook({
        'Sheet1': month(2026, 10, ['Ram', 'Sita']),
      })!;
      expect(log.customers, hasLength(2));
      expect(log.months, ['2026-10']);
      expect(log.deliveryCount, 6);
      expect(log.sheets.single.status, 'delivery log');
    });

    test('2 & 6. months in separate sheets with any names are all read', () {
      final log = DeliveryLog.readWorkbook({
        'Sheet1': month(2026, 10, ['Ram', 'Sita']),
        'xyz': month(2026, 11, ['Sita', 'Ram'], ml: 2),
      })!;
      // Same customers in both sheets: one customer each, both months.
      expect(log.customers.map((c) => c.name), ['Ram', 'Sita']);
      final ram = log.customers.first;
      expect(ram.problems, isEmpty);
      expect(ram.deliveriesMl['2026-10-01'], 1000);
      expect(ram.deliveriesMl['2026-11-01'], 2000);
      expect(log.months, ['2026-10', '2026-11']);
      expect(ram.source, 'Sheet1 column B; xyz column C');
    });

    test('3. one sheet with several months, columns in a new order', () {
      final log = DeliveryLog.readWorkbook({
        'Sheet1': [
          ...month(2026, 10, ['Ram', 'Sita']),
          ['Total', 3, 3],
          [],
          ['November 2026'],
          ...month(2026, 11, ['Sita', 'Ram'], ml: 2),
        ],
      })!;
      expect(log.customers, hasLength(2));
      final sita = log.customers.firstWhere((c) => c.name == 'Sita');
      expect(sita.deliveriesMl['2026-10-02'], 1000);
      expect(sita.deliveriesMl['2026-11-02'], 2000);
      expect(sita.problems, isEmpty);
    });

    test('4. a full year of records', () {
      final log = DeliveryLog.readWorkbook({
        for (int m = 1; m <= 12; m++)
          'Sheet$m': month(2026, m, ['Ram', 'Sita'], days: 28),
      })!;
      expect(log.months, hasLength(12));
      expect(log.customers, hasLength(2));
      expect(log.deliveryCount, 12 * 28 * 2);
      expect(log.customers.every((c) => c.problems.isEmpty), isTrue);
    });

    test('5. the same month of two years stays apart', () {
      final log = DeliveryLog.readWorkbook({
        'A': month(2025, 11, ['Ram']),
        'B': month(2026, 11, ['Ram']),
      })!;
      expect(log.months, ['2025-11', '2026-11']);
      expect(log.customers.single.deliveriesMl, hasLength(6));
    });

    test('7. empty and unrelated sheets are listed and not imported', () {
      final log = DeliveryLog.readWorkbook({
        'Sheet1': month(2026, 11, ['Ram']),
        'Sheet2': [[], ['', '']],
        'Notes': [
          ['Rate list'],
          ['Cow', 60],
          ['Buffalo', 70],
        ],
      })!;
      expect(log.customers.single.name, 'Ram');
      expect(
        {for (final s in log.sheets) s.name: s.status},
        {
          'Sheet1': 'delivery log',
          'Sheet2': 'empty',
          'Notes': 'not recognised',
        },
      );
    });

    test('a workbook with only a customer list imports that list', () {
      final log = DeliveryLog.readWorkbook({
        'Customers': [
          ['Name', 'Mobile Number'],
          ['Ram', '9876500001'],
        ],
        'Blank': [<dynamic>[]],
      })!;
      expect(log.customers.single.phone, '9876500001');
    });

    // Regression: the owner's own sheet (customers down, dates across as
    // Excel day numbers, Address at the end, "Name" label row, a "toal"
    // row, a "sell" row, "." cells and a bill-notes table under a blank
    // row) failed every row with "Invalid mobile number".
    test('customers down and dates across the top', () {
      final log = DeliveryLog.read([
        ['DATE', 46327, 46328, 46329, 'Address'],
        ['Name', null, null, null, null],
        ['m.dere', 0, 0, 0, 'Kolhapur'],
        ['anil sir', 0.5, 0.5, 0, 'Kolhapur'],
        ['m.patil', 1, '.', 1, 'Kolhapur'],
        ['m.patil', 2, 2, null, 'Kolhapur'],
        ['toal', 3.5, 2.5, 1, null],
        ['sell', 54, 56, 53, null],
        [null, null, null, null, null],
        ['Baramrikr', 'ranjeet', null, null, null],
        [3100, 1500, null, null, null],
      ])!;

      expect(log.customers.map((c) => c.name),
          ['m.dere', 'anil sir', 'm.patil', 'm.patil (2)']);
      expect(log.customers.every((c) => c.problems.isEmpty), isTrue);
      expect(log.customers.every((c) => c.address == 'Kolhapur'), isTrue);
      expect(log.customers[0].deliveriesMl, isEmpty); // kept, no milk
      expect(log.customers[1].deliveriesMl,
          {'2026-11-01': 500, '2026-11-02': 500});
      expect(log.customers[2].deliveriesMl,
          {'2026-11-01': 1000, '2026-11-03': 1000});
      expect(log.months, ['2026-11']);
      expect(log.totalMl, 1000 + 2000 + 4000); // toal and sell not counted
      expect(log.notes.join(' '), contains('Rows 10, 11'));
    });

    // Regression: with a "Phone No" column added to the "Name" label row,
    // that row was read as a one-row-per-customer list, so all 73
    // customers came in with 0 days and 0 L.
    test('dates across the top with Address and Phone No labels', () {
      final log = DeliveryLog.read([
        ['DATE', 46327, 46328, 46329, null, null],
        ['Name', null, null, null, 'Address', 'Phone No'],
        ['m.dere', 0, 0, 0, 'Kolhapur', 6000000001],
        ['Baramatikr', 1, 1, 2, 'Kolhapur', 6000000002],
        ['anil sir', 0.5, 0.5, 0, 'Kolhapur', '6000000003'],
      ])!;

      expect(log.customers.map((c) => c.name),
          ['m.dere', 'Baramatikr', 'anil sir']);
      expect(log.customers.map((c) => c.phone),
          ['6000000001', '6000000002', '6000000003']);
      expect(log.customers[1].deliveriesMl, {
        '2026-11-01': 1000,
        '2026-11-02': 1000,
        '2026-11-03': 2000,
      });
      expect(log.customers[2].deliveriesMl,
          {'2026-11-01': 500, '2026-11-02': 500});
      expect(log.totalMl, 4000 + 1000);
    });

    test('a title row above the names is not a customer', () {
      final log = DeliveryLog.readWorkbook({
        'Sheet1': [
          ['', 'Shree Dairy milk record'],
          ...month(2026, 11, ['Ram']),
        ],
      })!;
      expect(log.customers.map((c) => c.name), ['Ram']);
    });

    group('8. mobile numbers in different places and formats', () {
      test('a row above the names, as text or number, +91 and spaces', () {
        final log = DeliveryLog.readWorkbook({
          'Sheet1': [
            ['Mobile Number', '+91 98765-00001', 9876500002.0, '09876500003'],
            ...month(2026, 11, ['Ram', 'Sita', 'Gita']),
          ],
        })!;
        expect(
          log.customers.map((c) => c.phone),
          ['9876500001', '9876500002', '9876500003'],
        );
      });

      test('a row below the records, Marathi heading', () {
        final log = DeliveryLog.readWorkbook({
          'Sheet1': [
            ...month(2026, 11, ['Ram', 'Sita']),
            ['संपर्क क्रमांक', '9876500001', '9876500002'],
          ],
        })!;
        expect(log.customers.map((c) => c.phone), ['9876500001', '9876500002']);
        // Mobile numbers never become milk quantities.
        expect(log.customers.first.deliveriesMl.values, everyElement(1000));
      });

      test('a customer details sheet fills mobiles by unique name', () {
        final log = DeliveryLog.readWorkbook({
          'Sheet1': month(2026, 11, ['Ram', 'Sita']),
          'Sheet3': [
            ['Name', 'Contact Number', 'Area'],
            ['ram', '98765 00001', 'Baramati'],
            ['Gita', '9876500009', ''],
          ],
        })!;
        final ram = log.customers.first;
        expect(ram.phone, '9876500001');
        expect(ram.area, 'Baramati');
        expect(log.customers[1].phone, ''); // Sita: missing, not guessed
        expect(
          log.sheets.map((s) => s.status),
          ['delivery log', 'customer details'],
        );
      });

      test('a phone column listed by date is reported, never a customer', () {
        final log = DeliveryLog.readWorkbook({
          'Sheet1': [
            ['Date', 'Ram', 'Sita', 'phone'],
            ['2026-11-01', 1, 1, '6000000001'],
            ['2026-11-02', 1, 1, '6000000002'],
            ['2026-11-03', 1, 1, '6000000003'],
          ],
        })!;
        expect(log.customers.map((c) => c.name), ['Ram', 'Sita']);
        expect(log.customers.every((c) => c.phone.isEmpty), isTrue);
        expect(log.notes.single, contains('column D'));
      });

      test('an invalid mobile is reported, not saved', () {
        final log = DeliveryLog.readWorkbook({
          'Sheet1': [
            ['Mob No', '12345'],
            ...month(2026, 11, ['Ram']),
          ],
        })!;
        expect(log.customers.single.problems, isEmpty);
        expect(log.customers.single.phone, '');
        expect(log.customers.single.warnings.single, contains('12345'));
      });

      test('a details list with two mobiles for one name is not guessed', () {
        final log = DeliveryLog.readWorkbook({
          'Sheet1': month(2026, 11, ['Ram']),
          'Sheet2': [
            ['Name', 'Phone'],
            ['Ram', '9876500001'],
            ['Ram', '9876500002'],
          ],
        })!;
        expect(log.customers.single.phone, '');
        expect(log.customers.single.problems, isEmpty);
        expect(log.customers.single.warnings.single, contains('several'));
      });
    });

    test('9. same name, different mobiles in different sheets: separate', () {
      final log = DeliveryLog.readWorkbook({
        'Oct': month(2026, 10, ['patil'], phones: ['9876500001']),
        'Nov': month(2026, 11, ['patil'], phones: ['9876500002']),
      })!;
      expect(log.customers, hasLength(2));
      expect(log.customers.every((c) => c.problems.isEmpty), isTrue);
    });

    test('same name across sheets, one mobile given once: one customer', () {
      final log = DeliveryLog.readWorkbook({
        'Oct': month(2026, 10, ['patil'], phones: ['9876500001']),
        'Nov': month(2026, 11, ['patil']),
      })!;
      expect(log.customers.single.phone, '9876500001');
      expect(log.customers.single.deliveriesMl, hasLength(6));
    });

    test('same name, mobiles A and B and one without: that one is flagged',
        () {
      final log = DeliveryLog.readWorkbook({
        'A': month(2026, 9, ['patil'], phones: ['9876500001']),
        'B': month(2026, 10, ['patil'], phones: ['9876500002']),
        'C': month(2026, 11, ['patil']),
      })!;
      // Never guessed: the one without a mobile is its own customer.
      expect(log.customers, hasLength(3));
      expect(log.customers.every((c) => c.problems.isEmpty), isTrue);
      final flagged = log.customers.where((c) => c.warnings.isNotEmpty);
      expect(flagged.single.source, 'C column B');
      expect(flagged.single.phone, '');
    });

    test('13. the same day twice across sheets: identical once, else conflict',
        () {
      final same = DeliveryLog.readWorkbook({
        'A': month(2026, 11, ['Ram']),
        'B': month(2026, 11, ['Ram']),
      })!;
      expect(same.customers.single.deliveriesMl, hasLength(3));
      expect(same.customers.single.problems, isEmpty);
      expect(same.duplicateDays, 3);

      final differ = DeliveryLog.readWorkbook({
        'A': month(2026, 11, ['Ram']),
        'B': month(2026, 11, ['Ram'], ml: 2),
      })!;
      expect(differ.customers.single.problems, hasLength(3));
    });

    test('19. a large workbook (300 customers x 365 days) reads quickly', () {
      final names = [for (int i = 0; i < 300; i++) 'Customer $i'];
      final sheets = {
        for (int m = 1; m <= 12; m++)
          'S$m': month(2026, m, names, days: m == 2 ? 28 : 30),
      };
      final watch = Stopwatch()..start();
      final log = DeliveryLog.readWorkbook(sheets)!;
      watch.stop();
      expect(log.customers, hasLength(300));
      expect(log.deliveryCount, 300 * (11 * 30 + 28));
      expect(watch.elapsed.inSeconds, lessThan(10));
    });
  });

  group('DeliveryLog.unpricedDates', () {
    final docs = [
      {'date': '2026-11-01', 'source': 'excel_import', 'ratePaise': 0, 'status': 'delivered'},
      {'date': '2026-11-02', 'source': 'excel_import', 'ratePaise': 6000, 'status': 'delivered'},
      {'date': '2026-11-03', 'ratePaise': 0, 'status': 'delivered'},
      {'date': '2026-11-20', 'source': 'excel_import', 'ratePaise': 0, 'status': 'delivered'},
      {'date': '2026-12-01', 'source': 'excel_import', 'ratePaise': 0, 'status': 'delivered'},
    ];

    test('only imported, unpriced days in the confirmed range', () {
      expect(
        DeliveryLog.unpricedDates(docs, from: '2026-11-01', to: '2026-11-30'),
        ['2026-11-01', '2026-11-20'],
      );
    });

    test('skips invoiced months', () {
      expect(
        DeliveryLog.unpricedDates(
          docs,
          from: '2026-11-01',
          to: '2026-12-31',
          invoicedMonths: {'2026-11'},
        ),
        ['2026-12-01'],
      );
    });
  });

  group('DeliveryLog.plan (re-upload safety)', () {
    CustomerModel customer(
      String id,
      String name, {
      String phone = '',
      String status = 'incomplete',
      String start = '2026-11-01',
    }) =>
        CustomerModel.fromMap(id, {
          'name': name,
          'phone': phone,
          'status': status,
          'deliveryStartDate': start,
        });

    final log = DeliveryLog.read(sheet())!;
    final ram = log.customers[0];
    final sita = log.customers[1];

    test('first upload: new incomplete customers with all deliveries', () {
      final plan = DeliveryLog.plan(
        ram,
        existing: const [],
        savedDeliveries: const {},
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      expect(plan.customerId, isNull);
      expect(plan.newCustomer!['status'], 'incomplete');
      expect(plan.newCustomer!['phone'], '9876500001');
      expect(plan.newCustomer!['ratePaise'], 0);
      expect(plan.newCustomer!['dailyQuantityMl'], 0);
      expect(plan.newCustomer!['deliveryStartDate'], '2026-11-01');
      expect(plan.deliveriesToCreate, hasLength(4));
      expect(plan.conflicts, isEmpty);
      expect(plan.hasChanges, isTrue);
    });

    test('same file again: nothing new, nothing duplicated', () {
      final plan = DeliveryLog.plan(
        ram,
        existing: [customer('c1', 'Ram', phone: '9876500001')],
        savedDeliveries: {'c1': Map.of(ram.deliveriesMl)},
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      expect(plan.customerId, 'c1');
      expect(plan.deliveriesToCreate, isEmpty);
      expect(plan.fieldUpdates, isEmpty);
      expect(plan.skippedDeliveries, 4);
      // Only the import link is new.
      expect(plan.hasChanges, plan.linkToCreate);
    });

    test('updated file: fills a missing phone and adds only new days', () {
      final rows = sheet();
      rows[1][2] = '9876500002';
      final updated = DeliveryLog.read(rows)!.customers[1];

      final plan = DeliveryLog.plan(
        updated,
        existing: [customer('c2', 'sita patil')],
        savedDeliveries: {
          'c2': {'2026-11-01': 500},
        },
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      expect(plan.customerId, 'c2');
      expect(plan.fieldUpdates, {'phone': '9876500002'});
      expect(plan.deliveriesToCreate, {'2026-11-03': 500});
      expect(plan.skippedDeliveries, 1);
      expect(plan.conflicts, isEmpty);
    });

    test('empty sheet values never overwrite saved ones', () {
      final plan = DeliveryLog.plan(
        sita, // no phone in the sheet
        existing: [customer('c2', 'Sita Patil', phone: '9876500002')],
        savedDeliveries: const {},
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      expect(plan.customerId, 'c2');
      expect(plan.fieldUpdates, isEmpty);
      expect(plan.conflicts, isEmpty);
    });

    test('a changed quantity for a saved day is a conflict, not an edit', () {
      final plan = DeliveryLog.plan(
        ram,
        existing: [customer('c1', 'Ram', phone: '9876500001')],
        savedDeliveries: {
          'c1': {'2026-11-01': 2000},
        },
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      expect(plan.conflicts.single, contains('2026-11-01'));
      expect(plan.deliveriesToCreate.containsKey('2026-11-01'), isFalse);
    });

    test('a phone that belongs to someone else: new customer, no mobile',
        () {
      final plan = DeliveryLog.plan(
        ram,
        existing: [customer('c9', 'Mohan', phone: '9876500001')],
        savedDeliveries: const {},
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      // Not merged into Mohan, not blocked, number not reused.
      expect(plan.conflicts, isEmpty);
      expect(plan.customerId, isNull);
      expect(plan.newCustomer!['name'], 'Ram');
      expect(plan.newCustomer!['phone'], '');
      expect(plan.newCustomer!['status'], 'incomplete');
      expect(plan.warnings.single, contains('Mohan'));
      expect(plan.deliveriesToCreate, isNotEmpty);
    });

    test('two existing customers with the same name are not guessed', () {
      final plan = DeliveryLog.plan(
        sita,
        existing: [customer('a', 'Sita Patil'), customer('b', 'Sita Patil')],
        savedDeliveries: const {},
        invoicedMonths: const {},
        today: '2026-12-07',
      );
      expect(plan.conflicts, isNotEmpty);
      expect(plan.customerId, isNull);
      expect(plan.newCustomer, isNull);
    });

    test('billed months, future days and days before the start are refused',
        () {
      final plan = DeliveryLog.plan(
        ram,
        existing: [
          customer('c1', 'Ram',
              phone: '9876500001', status: 'active', start: '2026-11-02'),
        ],
        savedDeliveries: const {},
        invoicedMonths: {'c1_2026-11'},
        today: '2026-11-03',
      );
      expect(plan.deliveriesToCreate, isEmpty);
      expect(plan.conflicts.any((c) => c.contains('already billed')), isTrue);
      expect(plan.conflicts.any((c) => c.contains('future')), isTrue);
      expect(plan.conflicts.any((c) => c.contains('start')), isTrue);
    });
  });
  // Regression: an Excel file where 19 of 73 customers shared a mobile
  // number with another customer showed "Mobile number is in more than one
  // column" and none of the 19 could be imported.
  group('duplicate and missing mobiles (regression)', () {
    const today = '2026-12-08';

    List<List<dynamic>> month(
      int year,
      int month,
      List<String> names, {
      List<dynamic>? phones,
      int days = 3,
    }) =>
        [
          ['Date', ...names],
          if (phones != null) ['Mobile', ...phones],
          for (int d = 1; d <= days; d++)
            [
              '$year-${month.toString().padLeft(2, '0')}-'
                  '${d.toString().padLeft(2, '0')}',
              for (final _ in names) 1,
            ],
        ];

    List<LogPlan> planAll(DeliveryLog log, {List<CustomerModel>? existing}) {
      final plans = [
        for (final c in log.customers)
          DeliveryLog.plan(
            c,
            existing: existing ?? const [],
            savedDeliveries: const {},
            invoicedMonths: const {},
            today: today,
          ),
      ];
      DeliveryLog.dropSharedPhones(plans);
      return plans;
    }

    test('different names with one mobile: both imported, none merged', () {
      final log = DeliveryLog.read([
        ['Date', 'Ramesh', 'Suresh', 'Mahesh'],
        ['Mobile', '9876500001', '9876500001', '9876500003'],
        ['2026-11-01', 1, 0.5, 2],
        ['2026-11-02', 1.5, 0.5, 2],
        ['2026-11-03', 1, '', 2],
      ])!;
      expect(log.customers, hasLength(3));
      expect(log.customers.every((c) => c.problems.isEmpty), isTrue);

      final plans = planAll(log);
      expect(plans.every((p) => p.conflicts.isEmpty), isTrue);
      expect(plans.every((p) => p.newCustomer != null), isTrue);

      // Names and quantities exactly as in the sheet.
      expect(plans[0].newCustomer!['name'], 'Ramesh');
      expect(plans[1].newCustomer!['name'], 'Suresh');
      expect(plans[0].deliveriesToCreate,
          {'2026-11-01': 1000, '2026-11-02': 1500, '2026-11-03': 1000});
      expect(plans[1].deliveriesToCreate,
          {'2026-11-01': 500, '2026-11-02': 500});

      // The shared number is used by neither, and never invented.
      for (final p in plans.take(2)) {
        expect(p.newCustomer!['phone'], '');
        expect(p.newCustomer!['status'], 'incomplete');
        expect(p.newCustomer!['dailyQuantityMl'], 0);
        expect(p.newCustomer!['ratePaise'], 0);
        expect(p.warnings.single, contains('9876500001'));
      }
      // A unique number is kept.
      expect(plans[2].newCustomer!['phone'], '9876500003');
      expect(plans[2].warnings, isEmpty);
    });

    test('rows layout: a name repeated in one month stays two customers', () {
      final log = DeliveryLog.read([
        ['Date', '01/11/2026', '02/11/2026', '03/11/2026', 'Mobile'],
        ['Sunita', 1, 1, 1, '9876500010'],
        ['Sunita', 0.5, 0.5, '', '9876500010'],
        ['Anil', 2, 2, 2, ''],
      ]);
      expect(log, isNotNull);
      final names = log!.customers.map((c) => c.name).toList();
      expect(names, ['Sunita', 'Sunita (2)', 'Anil']);

      final plans = planAll(log);
      expect(plans.every((p) => p.conflicts.isEmpty), isTrue);
      expect(plans[0].newCustomer!['phone'], '');
      expect(plans[1].newCustomer!['phone'], '');
      expect(plans[1].deliveriesToCreate.values.toList(), [500, 500]);
      // Missing mobile: imported incomplete, no warning needed.
      expect(plans[2].newCustomer!['phone'], '');
      expect(plans[2].newCustomer!['status'], 'incomplete');
    });

    test('customer list layout: shared, missing and invalid mobiles', () {
      final log = DeliveryLog.readWorkbook({
        'List': [
          ['Customer Name', 'Mobile No', 'Address', 'Date'],
          ['Kavita', '9876500020', 'Lane 1', '01/11/2026'],
          ['Pooja', '9876500020', 'Lane 2', '01/11/2026'],
          ['Nilesh', '', 'Lane 3', '02/11/2026'],
          ['Vijay', '12345', 'Lane 4', '03/11/2026'],
        ],
      })!;
      expect(log.customers, hasLength(4));
      expect(log.customers.every((c) => c.problems.isEmpty), isTrue);
      expect(log.customers[3].warnings.single, contains('12345'));

      final plans = planAll(log);
      expect(plans.every((p) => p.conflicts.isEmpty), isTrue);
      expect(plans.every((p) => p.newCustomer!['phone'] == ''), isTrue);
      expect(plans[0].newCustomer!['address'], 'Lane 1');
      expect(plans[1].newCustomer!['deliveryStartDate'], '2026-11-01');
    });

    test('73 customers, 19 with a shared mobile: all 73 importable', () {
      final names = [for (int i = 1; i <= 73; i++) 'Customer $i'];
      // 54 unique numbers, then 19 customers reusing earlier ones.
      final phones = [
        for (int i = 0; i < 54; i++) '98765${(i + 10000).toString()}',
        for (int i = 0; i < 19; i++) '98765${(i + 10000).toString()}',
      ];
      final log = DeliveryLog.readWorkbook({
        'Nov': month(2026, 11, names, phones: phones, days: 5),
      })!;
      expect(log.customers, hasLength(73));

      final plans = planAll(log);
      expect(plans.where((p) => p.conflicts.isEmpty), hasLength(73));
      expect(plans.where((p) => p.hasChanges), hasLength(73));
      // 19 numbers are shared by two customers each: 38 without a mobile.
      expect(
        plans.where((p) => p.newCustomer!['phone'] == ''),
        hasLength(38),
      );
      expect(plans.where((p) => p.warnings.isNotEmpty), hasLength(38));
      // Every day and litre is kept.
      expect(
        plans.every((p) => p.deliveriesToCreate.length == 5),
        isTrue,
      );
    });

    test('same name and mobile as a saved customer: still the same one', () {
      final log = DeliveryLog.read([
        ['Date', 'Ram'],
        ['Mobile', '9876500001'],
        ['2026-11-01', 1],
        ['2026-11-02', 1],
        ['2026-11-03', 1],
      ])!;
      final plans = planAll(log, existing: [
        CustomerModel.fromMap('c1', {
          'name': 'Ram', 'phone': '9876500001', 'status': 'active',
          'deliveryStartDate': '2026-11-01',
        }),
      ]);
      expect(plans.single.customerId, 'c1');
      expect(plans.single.newCustomer, isNull);
      expect(plans.single.warnings, isEmpty);
    });

    test('re-importing the same file: no new customers, no new days', () {
      List<List<dynamic>> file() => [
            ['Date', 'Ramesh', 'Suresh', 'Nilesh'],
            ['Mobile', '9876500001', '9876500001', ''],
            ['2026-11-01', 1, 0.5, 2],
            ['2026-11-02', 1.5, 0.5, 2],
            ['2026-11-03', 1, '', 2],
          ];

      // First import.
      final first = planAll(DeliveryLog.read(file())!);
      expect(first.every((p) => p.newCustomer != null), isTrue);

      // What the first import saved (ids as Firestore would give).
      final saved = <CustomerModel>[];
      final savedDays = <String, Map<String, int>>{};
      for (int i = 0; i < first.length; i++) {
        final id = 'id$i';
        saved.add(CustomerModel.fromMap(id, {
          ...first[i].newCustomer!,
          'deliveryStartDate': first[i].newCustomer!['deliveryStartDate'],
        }));
        // As saved: milk days, and sheet days with no milk as 0.
        savedDays[id] = {
          ...first[i].deliveriesToCreate,
          for (final d in first[i].noMilkToCreate) d: 0,
        };
      }

      // Same file again.
      final log = DeliveryLog.read(file())!;
      final again = [
        for (final c in log.customers)
          DeliveryLog.plan(
            c,
            existing: saved,
            savedDeliveries: savedDays,
            invoicedMonths: const {},
            today: today,
          ),
      ];
      DeliveryLog.dropSharedPhones(again);

      expect(again.every((p) => p.conflicts.isEmpty), isTrue);
      expect(again.map((p) => p.customerId), ['id0', 'id1', 'id2']);
      expect(again.every((p) => p.newCustomer == null), isTrue);
      expect(again.every((p) => p.deliveriesToCreate.isEmpty), isTrue);
      expect(again.map((p) => p.skippedDeliveries), [3, 2, 3]);
      expect(again.every((p) => p.noMilkToCreate.isEmpty), isTrue);
      // Suresh's blank day is never saved unless the owner chooses so.
      expect(again[1].blankToCreate, {'2026-11-03'});
      // The shared number is still not given to either of them.
      expect(again[0].fieldUpdates.containsKey('phone'), isFalse);
      expect(again[1].fieldUpdates.containsKey('phone'), isFalse);
      // Only the import links are new.
      expect(again.every((p) => p.hasChanges == p.linkToCreate), isTrue);
    });

    test('a shared mobile is not filled into a saved incomplete customer',
        () {
      final log = DeliveryLog.read([
        ['Date', 'Asha', 'Usha'],
        ['Mobile', '9876500030', '9876500030'],
        ['2026-11-01', 1, 1],
        ['2026-11-02', 1, 1],
        ['2026-11-03', 1, 1],
      ])!;
      final plans = planAll(log, existing: [
        CustomerModel.fromMap('a1', {
          'name': 'Asha', 'phone': '', 'status': 'incomplete',
          'deliveryStartDate': '2026-11-01',
        }),
      ]);
      expect(plans[0].customerId, 'a1');
      expect(plans[0].fieldUpdates.containsKey('phone'), isFalse);
      expect(plans[0].deliveriesToCreate, hasLength(3));
      expect(plans[1].newCustomer!['phone'], '');
      expect(plans.every((p) => p.warnings.isNotEmpty), isTrue);
    });
  });
}
