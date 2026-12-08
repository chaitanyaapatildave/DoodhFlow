import 'package:doodhdiary/features/customers/services/excel_import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final service = ExcelImportService();

  group('ExcelImportService.readRows finds columns dynamically', () {
    test('owner sheet without the template headers is accepted', () {
      // The screenshot case: a sheet with no "name" header spelled the
      // template way used to fail with "Missing column: name".
      final records = service.readRows([
        ['Customer Name', 'Mobile No.', 'Address', 'Qty (Ltr)'],
        ['Ramesh Patil', 9876543210.0, 'Shivaji Nagar', 1.5],
      ]);

      expect(records, hasLength(1));
      expect(records.first['name'], 'Ramesh Patil');
      expect(records.first['phone'], '9876543210');
      expect(records.first['address'], 'Shivaji Nagar');
      expect(records.first['quantityLitres'], '1.5');
      expect(records.first['rateRupees'], '');
      expect(records.first['rowNumber'], '2');
    });

    test('the original template headers still work', () {
      final records = service.readRows([
        ExcelImportService.headers,
        ['A B', '9876543210', 'x', 'y', 'cow', '1', '60', 'milkman_1',
          '2026-12-10', 'mr'],
      ]);
      expect(records.first['productId'], 'cow');
      expect(records.first['milkmanId'], 'milkman_1');
      expect(records.first['language'], 'mr');
    });

    test('header row can be below a title, columns in any order', () {
      final records = service.readRows([
        ['My Dairy customer list'],
        [],
        ['Rate', 'Milkman', 'NAME', 'phone number', 'Milk Type'],
        ['60', 'Raju', 'Sita', '9876500000', 'Buffalo'],
      ]);
      expect(records, hasLength(1));
      expect(records.first['name'], 'Sita');
      expect(records.first['rateRupees'], '60');
      expect(records.first['milkmanId'], 'Raju');
      expect(records.first['productId'], 'Buffalo');
      expect(records.first['rowNumber'], '4');
    });

    test('Marathi and Hindi headers are recognised', () {
      final records = service.readRows([
        ['नाव', 'मोबाईल', 'पत्ता', 'लिटर', 'दर'],
        ['सीता', '9876500000', 'गाव', '2', '55'],
      ]);
      expect(records.first['name'], 'सीता');
      expect(records.first['phone'], '9876500000');
      expect(records.first['quantityLitres'], '2');
      expect(records.first['rateRupees'], '55');
    });

    test('a sheet with no recognisable name column gives a clear error', () {
      expect(
        () => service.readRows([
          ['foo', 'bar'],
          ['1', '2'],
        ]),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('customer name'),
        )),
      );
    });
  });

  group('ExcelImportService.resolveRow', () {
    final products = [
      {'id': 'cow', 'name': 'Cow Milk', 'ratePaise': 6000},
      {'id': 'buffalo', 'name': 'Buffalo Milk', 'ratePaise': 7000},
    ];
    final milkmen = [
      {'id': 'milkman_1', 'name': 'Raju'},
      {'id': 'milkman_2', 'name': 'Shyam'},
    ];

    Map<String, String> row(Map<String, String> values) => {
          for (final h in ExcelImportService.headers) h: '',
          'rowNumber': '2',
          ...values,
        };

    String? resolve(
      Map<String, String> r, {
      List<Map<String, dynamic>>? p,
      List<Map<String, dynamic>>? m,
    }) =>
        ExcelImportService.resolveRow(
          r,
          products: p ?? products,
          milkmen: m ?? milkmen,
          today: '2026-12-07',
        );

    test('normalises names, numbers, dates and language', () {
      final r = row({
        'name': ' Sita ',
        'phone': '+91 98765-43210',
        'area': 'Ward 4',
        'productId': 'buffalo milk',
        'milkmanId': 'shyam',
        'quantityLitres': '500 ml',
        'rateRupees': '₹ 72',
        'deliveryStartDate': '15/12/2026',
        'language': 'Marathi',
      });
      expect(resolve(r), isNull);
      expect(r['name'], 'Sita');
      expect(r['phone'], '9876543210');
      expect(r['address'], 'Ward 4');
      expect(r['productId'], 'buffalo');
      expect(r['milkmanId'], 'milkman_2');
      expect(r['quantityLitres'], '0.5');
      expect(r['rateRupees'], '72');
      expect(r['deliveryStartDate'], '2026-12-15');
      expect(r['language'], 'mr');
    });

    test('fills safe defaults for missing optional values', () {
      final r = row({
        'name': 'Sita',
        'phone': '9876543210',
        'address': 'Lane 1',
        'quantityLitres': '1',
      });
      // One product and one milkman: unambiguous, so they are used.
      expect(
        resolve(r, p: [products.first], m: [milkmen.first]),
        isNull,
      );
      expect(r['productId'], 'cow');
      expect(r['milkmanId'], 'milkman_1');
      expect(r['rateRupees'], '60');
      expect(r['deliveryStartDate'], '2026-12-07');
      expect(r['language'], 'en');
    });

    test('Excel serial dates and Devanagari product names', () {
      final r = row({
        'name': 'Sita',
        'phone': '9876543210',
        'address': 'x',
        'productId': 'म्हैस',
        'milkmanId': 'milkman_1',
        'quantityLitres': '1',
        'deliveryStartDate': '46368', // 2026-12-12
      });
      expect(resolve(r), isNull);
      expect(r['productId'], 'buffalo');
      expect(r['deliveryStartDate'], '2026-12-12');
    });

    test('rows that still lack required data are invalid with a reason', () {
      expect(resolve(row({'name': 'S'})), 'Invalid name');
      expect(
        resolve(row({'name': 'Sita', 'phone': '12345'})),
        'Invalid mobile number',
      );
      expect(
        resolve(row({'name': 'Sita', 'phone': '9876543210'})),
        'Invalid address or area',
      );
      expect(
        resolve(row({
          'name': 'Sita',
          'phone': '9876543210',
          'address': 'x',
          'quantityLitres': '1',
        })),
        'Milk product missing or not found',
      );
      expect(
        resolve(row({
          'name': 'Sita',
          'phone': '9876543210',
          'address': 'x',
          'productId': 'cow',
          'quantityLitres': '1',
        })),
        'Delivery staff missing or not found',
      );
      expect(
        resolve(row({
          'name': 'Sita',
          'phone': '9876543210',
          'address': 'x',
          'productId': 'cow',
          'milkmanId': 'Raju',
        })),
        'Invalid milk quantity',
      );
      expect(
        resolve(row({
          'name': 'Sita',
          'phone': '9876543210',
          'address': 'x',
          'productId': 'cow',
          'milkmanId': 'Raju',
          'quantityLitres': '1',
          'deliveryStartDate': '31/02/2026',
        })),
        'Invalid start date',
      );
    });
  });
}
