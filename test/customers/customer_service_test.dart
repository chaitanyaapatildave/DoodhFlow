import 'package:doodhdiary/features/customers/services/customer_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CustomerService.nextDay', () {
    test('rolls over months, years and leap days', () {
      expect(CustomerService.nextDay('2026-12-05'), '2026-12-06');
      expect(CustomerService.nextDay('2026-04-30'), '2026-05-01');
      expect(CustomerService.nextDay('2026-12-31'), '2027-01-01');
      expect(CustomerService.nextDay('2028-02-28'), '2028-02-29');
      expect(CustomerService.nextDay('2027-02-28'), '2027-03-01');
    });
  });

  test('TodayDeliveryRecordedError is a StateError with a clear message', () {
    final error = TodayDeliveryRecordedError();
    expect(error, isA<StateError>());
    expect(error.message, contains('already recorded'));
  });
}
