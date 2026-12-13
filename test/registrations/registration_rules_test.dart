import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:doodhdiary/features/management/models/catalog_models.dart';
import 'package:doodhdiary/features/milkman/services/route_search.dart';
import 'package:doodhdiary/features/registrations/services/registration_rules.dart';
import 'package:flutter_test/flutter_test.dart';

RegistrationDraft draft({
  String name = 'Amit Test',
  String phone = '9000000001',
  String address = 'Flat 2, Shivaji Nagar',
  String area = 'Shivaji Nagar',
  String productId = 'cow',
  int dailyQuantityMl = 1000,
  String schedule = 'morning',
  String deliveryStartDate = '2026-12-20',
  String notes = '',
  String email = 'amit@example.com',
}) => RegistrationDraft(
  email: email,
  name: name,
  phone: phone,
  address: address,
  area: area,
  productId: productId,
  dailyQuantityMl: dailyQuantityMl,
  schedule: schedule,
  deliveryStartDate: deliveryStartDate,
  notes: notes,
);

CustomerModel cust(String name, {String address = 'Addr', String area = 'A',
    String phone = '9999999999'}) => CustomerModel(
  id: name,
  name: name,
  phone: phone,
  address: address,
  area: area,
  productId: 'cow',
  milkmanId: 'milkman_1',
  status: 'active',
  language: 'en',
  deliveryStartDate: '2026-01-01',
  dailyQuantityMl: 1000,
  ratePaise: 6000,
);

void main() {
  group('RegistrationRules.error', () {
    test('a complete request is valid', () {
      expect(RegistrationRules.error(draft()), isNull);
    });

    test('mirrors the security rules', () {
      expect(RegistrationRules.error(draft(name: 'A')),
          'Enter the customer\'s full name.');
      expect(RegistrationRules.error(draft(phone: '12345')),
          'Enter a valid 10-digit mobile number.');
      expect(RegistrationRules.error(draft(address: ' ')),
          'Enter the complete address.');
      expect(RegistrationRules.error(draft(productId: '')),
          'Choose the milk type.');
      expect(RegistrationRules.error(draft(dailyQuantityMl: 0)),
          'Enter the daily milk quantity.');
      expect(RegistrationRules.error(draft(schedule: 'night')),
          'Choose morning or evening delivery.');
      expect(RegistrationRules.error(draft(deliveryStartDate: '20-12-2026')),
          'Choose the delivery start date.');
      expect(RegistrationRules.error(draft(notes: 'x' * 301)),
          'Notes can be at most 300 characters.');
    });
  });

  group('RegistrationRules.build', () {
    final doc = RegistrationRules.build(
      draft(name: '  Amit Test  ', phone: ' 9000000001 '),
      businessId: 'dairy_1',
      milkmanId: 'milkman_1',
      milkmanName: 'Rahul Demo',
      authUid: 'mk1-uid',
      timestamp: 'NOW',
    );

    test('referral comes from the signed-in milkman', () {
      expect(doc['milkmanId'], 'milkman_1');
      expect(doc['milkmanName'], 'Rahul Demo');
      expect(doc['submittedBy'], 'mk1-uid');
    });

    test('starts as pending, with no customer and no rate', () {
      expect(doc['status'], 'pending');
      expect(doc['customerId'], '');
      expect(doc['reviewNote'], '');
      expect(doc.containsKey('ratePaise'), isFalse);
    });

    test('has exactly the fields the rules accept, trimmed', () {
      expect(doc.keys.toSet(), {
        'businessId', 'name', 'phone', 'address', 'area', 'productId',
        'dailyQuantityMl', 'schedule', 'deliveryStartDate', 'notes',
        'email', 'milkmanId', 'milkmanName', 'submittedBy', 'status',
        'reviewNote', 'customerId', 'createdAt',
      });
      expect(doc['name'], 'Amit Test');
      expect(doc['phone'], '9000000001');
      expect(doc['createdAt'], 'NOW');
    });

    test('an invalid request is never built', () {
      expect(
        () => RegistrationRules.build(draft(phone: '1'),
            businessId: 'd', milkmanId: 'm', milkmanName: 'n',
            authUid: 'u', timestamp: 'NOW'),
        throwsStateError,
      );
    });
  });

  group('customer email', () {
    test('is required: the milkman must enter it', () {
      expect(RegistrationRules.error(draft(email: '')),
          'Enter the customer\'s email address.');
      expect(RegistrationRules.error(draft(email: '   ')),
          'Enter the customer\'s email address.');
      expect(RegistrationRules.error(draft()), isNull);
    });

    test('when given it must be valid, and is saved trimmed in lower case',
        () {
      expect(RegistrationRules.error(draft(email: 'amit')),
          'Please enter a valid email address.');
      final doc = RegistrationRules.build(draft(email: ' Amit@Example.com '),
          businessId: 'b', milkmanId: 'm', milkmanName: 'M', authUid: 'u',
          timestamp: 0);
      expect(doc['email'], 'amit@example.com');
    });

    test('older requests without an email read as empty', () {
      expect(RegistrationDraft.fromMap({'name': 'x'}).email, '');
    });
  });

  test('approval always uses the same customer id for a request', () {
    expect(RegistrationRules.customerIdFor('abc123'), 'reg_abc123');
  });

  test('status labels', () {
    expect(RegistrationRules.statusLabel('pending'), 'Pending Approval');
    expect(RegistrationRules.statusLabel('approved'), 'Approved');
    expect(RegistrationRules.statusLabel('rejected'), 'Rejected');
    expect(RegistrationRules.statusLabel('correction'), 'Correction Required');
  });

  group('RouteSearch.matches', () {
    final c = cust('Rahul Patil', address: 'Flat 4, MG Road', area: 'Kothrud',
        phone: '9876500001');

    test('empty search matches everyone', () {
      expect(RouteSearch.matches(c, ''), isTrue);
      expect(RouteSearch.matches(c, '   '), isTrue);
    });

    test('matches name, address, area or mobile, ignoring case', () {
      expect(RouteSearch.matches(c, 'rahul'), isTrue);
      expect(RouteSearch.matches(c, 'mg road'), isTrue);
      expect(RouteSearch.matches(c, 'KOTH'), isTrue);
      expect(RouteSearch.matches(c, '500001'), isTrue);
    });

    test('every word must match somewhere', () {
      expect(RouteSearch.matches(c, 'rahul kothrud'), isTrue);
      expect(RouteSearch.matches(c, 'rahul baner'), isFalse);
    });
  });

  group('MilkmanModel address and removal', () {
    test('reads the address, empty for older milkmen', () {
      expect(MilkmanModel.fromMap('m', {'name': 'R', 'address': 'Baner'}).address,
          'Baner');
      expect(MilkmanModel.fromMap('m', {'name': 'R'}).address, '');
    });

    test('a removed milkman is neither active nor listed as inactive', () {
      final removed = MilkmanModel.fromMap('m', {'name': 'R', 'status': 'archived'});
      expect(removed.isArchived, isTrue);
      expect(removed.isActive, isFalse);
      expect(MilkmanModel.fromMap('m', {'name': 'R'}).isActive, isTrue);
    });
  });
}
