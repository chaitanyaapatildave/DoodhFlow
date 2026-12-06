import 'package:doodhdiary/features/billing/models/financial_validation_result.dart';
import 'package:doodhdiary/features/billing/services/billing_service.dart';
import 'package:doodhdiary/features/billing/services/financial_validation_service.dart';
import 'package:doodhdiary/features/deliveries/models/delivery_model.dart';
import 'package:doodhdiary/features/extra_orders/models/extra_order_model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'billing_test_data.dart';

FinancialValidationResult validate({
  List<DeliveryModel> deliveries = const [],
  List<ExtraOrderModel> extraOrders = const [],
}) => FinancialValidationService.validateRecords(
  customerId: customerId,
  year: 2026,
  month: 3,
  deliveries: deliveries,
  extraOrders: extraOrders,
);

List<String> codes(FinancialValidationResult r) =>
    r.issues.map((i) => i.code).toList();

void main() {
  group('FinancialValidationService.validateRecords', () {
    test('clean month is valid and totals match the bill preview', () {
      final deliveries = [
        ...deliveredRange(2026, 3, 1, 28),
        delivery(day(2026, 3, 29), status: 'missed', ml: 0),
        delivery(day(2026, 3, 30), ml: 333, rate: 5555),
      ];
      final extras = [
        extraOrder('x1', day(2026, 3, 2)),
        extraOrder('x2', day(2026, 3, 3), unit: 'kg', ml: 0, grams: 500,
            rate: 40000, productId: 'paneer'), // 0.5 kg @ Rs 400 = Rs 200
        extraOrder('x3', day(2026, 3, 4), status: 'cancelled'),
      ];

      final result = validate(deliveries: deliveries, extraOrders: extras);
      final preview = BillingService.summarize(
        customerId: customerId,
        year: 2026,
        month: 3,
        deliveries: deliveries,
        holidays: const [],
        extraOrders: extras,
      );

      expect(result.issues, isEmpty);
      expect(result.isValid, isTrue);
      expect(result.regularPaise, 28 * 6000 + 1850);
      expect(result.extraPaise, 3000 + 20000);
      expect(result.completedExtraOrders, 2);
      expect(result.cancelledExtraOrders, 1);

      // The validation screen blocks invoices when these disagree.
      expect(result.regularPaise, preview.regularPaise);
      expect(result.extraPaise, preview.extraPaise);
      expect(result.totalPaise, preview.totalPaise);
      expect(result.deliveredQuantityMl, preview.deliveredQuantityMl);
    });

    test('pending extra orders block billing', () {
      final result = validate(
        extraOrders: [extraOrder('x1', day(2026, 3, 2), status: 'pending')],
      );
      expect(result.pendingExtraOrders, 1);
      expect(codes(result), contains('pending_extra_orders'));
      expect(result.isValid, isFalse);
    });

    test('stored extra order total that disagrees with qty x rate is blocked',
        () {
      final result = validate(
        extraOrders: [extraOrder('x1', day(2026, 3, 2), total: 9999)],
      );
      expect(codes(result), ['extra_amount_mismatch']);
      expect(result.extraPaise, 0);
    });

    test('extra orders with missing or mixed units need review', () {
      final result = validate(
        extraOrders: [
          extraOrder('x1', day(2026, 3, 2), unit: 'unknown'),
          extraOrder('x2', day(2026, 3, 3), unit: 'L', ml: 500, grams: 100),
        ],
      );
      expect(codes(result),
          ['invalid_extra_order_unit', 'invalid_extra_order_unit']);
    });

    test('same product ordered twice on one day is a possible duplicate', () {
      final result = validate(
        extraOrders: [
          extraOrder('x1', day(2026, 3, 2)),
          extraOrder('x2', day(2026, 3, 2)),
        ],
      );
      expect(codes(result), ['duplicate_extra_order']);
      expect(result.extraPaise, 3000); // only the first is billed
    });

    test('repeated order id is blocked', () {
      final result = validate(
        extraOrders: [
          extraOrder('x1', day(2026, 3, 2)),
          extraOrder('x1', day(2026, 3, 3)),
        ],
      );
      expect(codes(result), ['duplicate_extra_order_id']);
    });

    test('non-delivered record carrying milk quantity is blocked', () {
      final result = validate(
        deliveries: [delivery(day(2026, 3, 1), status: 'missed', ml: 1000)],
      );
      expect(codes(result), ['invalid_non_delivery_quantity']);
      expect(result.regularPaise, 0);
    });

    test('deliveries from another month or customer are blocked', () {
      final result = validate(
        deliveries: [
          delivery(day(2026, 4, 1)),
          delivery(day(2026, 3, 1), forCustomer: 'other'),
        ],
      );
      expect(codes(result),
          ['invalid_delivery_record', 'invalid_delivery_record']);
      expect(result.regularPaise, 0);
    });

    test('out-of-range quantity and rate are blocked', () {
      final result = validate(
        deliveries: [
          delivery(day(2026, 3, 1), ml: 200000),
          delivery(day(2026, 3, 2), rate: 0),
        ],
      );
      expect(codes(result), ['invalid_milk_quantity', 'invalid_milk_rate']);
    });

    test('duplicate delivery on a date is blocked and billed once', () {
      final result = validate(
        deliveries: [delivery(day(2026, 3, 1)), delivery(day(2026, 3, 1))],
      );
      expect(codes(result), ['duplicate_delivery']);
      expect(result.regularPaise, 6000);
    });
  });
}
