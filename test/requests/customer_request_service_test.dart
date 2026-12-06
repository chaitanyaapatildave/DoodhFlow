import 'package:doodhdiary/features/requests/models/customer_request_model.dart';
import 'package:doodhdiary/features/requests/services/customer_request_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 3, 15, 9);
  Map<String, dynamic> build(String type,
          {DateTime? start, DateTime? end, int ml = 0, String msg = ''}) =>
      CustomerRequestService.buildRequestData(
        customerId: 'c1', type: type, today: today,
        startDate: start, endDate: end, quantityMl: ml, message: msg,
      );

  test('holiday request', () {
    final d = build(CustomerRequestModel.holiday,
        start: DateTime(2026, 3, 16), end: DateTime(2026, 3, 18));
    expect(d['startDate'], '2026-03-16');
    expect(d['endDate'], '2026-03-18');
    expect(d['quantityMl'], 0);
    expect(d['status'], 'pending');
  });

  test('extra milk uses one day and quantity', () {
    final d = build(CustomerRequestModel.extraMilk,
        start: DateTime(2026, 3, 20), ml: 1500);
    expect(d['endDate'], '2026-03-20');
    expect(d['quantityMl'], 1500);
  });

  test('message needs text and no dates', () {
    final d = build(CustomerRequestModel.other, msg: ' Ring bell ');
    expect(d['message'], 'Ring bell');
    expect(d['startDate'], '');
    expect(() => build(CustomerRequestModel.other), throwsStateError);
  });

  test('rejects today, reversed ranges, long pauses and bad quantities', () {
    expect(() => build(CustomerRequestModel.holiday, start: today),
        throwsStateError);
    expect(() => build(CustomerRequestModel.holiday,
        start: DateTime(2026, 3, 20), end: DateTime(2026, 3, 18)),
        throwsStateError);
    expect(() => build(CustomerRequestModel.holiday,
        start: DateTime(2026, 3, 16), end: DateTime(2026, 4, 20)),
        throwsStateError);
    expect(() => build(CustomerRequestModel.extraMilk,
        start: DateTime(2026, 3, 16), ml: 0), throwsStateError);
    expect(() => build('weird'), throwsStateError);
  });
}
