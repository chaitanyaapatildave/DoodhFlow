import '../../deliveries/models/delivery_model.dart';
import '../../deliveries/services/delivery_service.dart';
import '../../extra_orders/models/extra_order_model.dart';
import '../../extra_orders/services/extra_order_service.dart';

import '../models/billing_validation_model.dart';
import '../models/financial_validation_result.dart';

class FinancialValidationService {
  final DeliveryService _deliveryService = DeliveryService();

  final ExtraOrderService _extraOrderService = ExtraOrderService();

  Future<FinancialValidationResult> validate({
    required String customerId,
    required int year,
    required int month,
  }) async {
    if (month < 1 || month > 12) {
      throw ArgumentError('Invalid billing month.');
    }

    final deliveries = await _deliveryService.getMonthlyDeliveries(
      customerId: customerId,
      year: year,
      month: month,
    );

    final extraOrders = await _extraOrderService.getMonthlyOrders(
      customerId: customerId,
      year: year,
      month: month,
    );

    return validateRecords(
      customerId: customerId,
      year: year,
      month: month,
      deliveries: deliveries,
      extraOrders: extraOrders,
    );
  }

  // PURE FINANCIAL VALIDATION (no Firestore access; unit-tested)

  static FinancialValidationResult validateRecords({
    required String customerId,
    required int year,
    required int month,
    required List<DeliveryModel> deliveries,
    required List<ExtraOrderModel> extraOrders,
  }) {
    if (month < 1 || month > 12) {
      throw ArgumentError('Invalid billing month.');
    }

    final period = '$year-${month.toString().padLeft(2, '0')}';

    final issues = <BillingIssue>[];

    final deliveryDates = <String>{};

    final orderIds = <String>{};

    final orderKeys = <String>{};

    int deliveredQuantityMl = 0;
    int regularPaise = 0;
    int extraPaise = 0;

    int completedExtraOrders = 0;
    int pendingExtraOrders = 0;
    int cancelledExtraOrders = 0;

    void addBlocker(String code, String title, String message) {
      issues.add(
        BillingIssue(
          code: code,
          title: title,
          message: message,
          severity: BillingIssueSeverity.blocker,
        ),
      );
    }

    bool validDate(String value) {
      final date = DateTime.tryParse(value);

      return date != null &&
          DeliveryService.formatDate(date) == value &&
          value.startsWith('$period-');
    }

    // ===================================
    // VALIDATE REGULAR MILK DELIVERIES
    // ===================================

    for (final delivery in deliveries) {
      if (delivery.customerId != customerId || !validDate(delivery.date)) {
        addBlocker(
          'invalid_delivery_record',
          'Invalid Delivery Record',
          'Invalid delivery details: ${delivery.id}',
        );

        continue;
      }

      if (!deliveryDates.add(delivery.date)) {
        addBlocker(
          'duplicate_delivery',
          'Duplicate Delivery',
          'Multiple deliveries on ${delivery.date}.',
        );

        continue;
      }

      if (!delivery.isDelivered) {
        if (delivery.deliveredQuantityMl != 0) {
          addBlocker(
            'invalid_non_delivery_quantity',
            'Invalid Delivery Quantity',
            'Non-delivered record contains milk quantity '
                'on ${delivery.date}.',
          );
        }

        continue;
      }

      final quantity = delivery.deliveredQuantityMl;

      final rate = delivery.ratePaise;

      if (quantity <= 0 || quantity > 100000) {
        addBlocker(
          'invalid_milk_quantity',
          'Invalid Milk Quantity',
          'Invalid quantity on ${delivery.date}.',
        );

        continue;
      }

      if (rate <= 0 || rate > 100000) {
        addBlocker(
          'invalid_milk_rate',
          'Invalid Historical Rate',
          'Invalid rate on ${delivery.date}.',
        );

        continue;
      }

      // Integer arithmetic prevents rounding errors.

      final expectedPaise = (quantity * rate + 500) ~/ 1000;

      if (delivery.totalAmountPaise != expectedPaise) {
        addBlocker(
          'delivery_amount_mismatch',
          'Delivery Amount Mismatch',
          'Incorrect amount on ${delivery.date}.',
        );

        continue;
      }

      deliveredQuantityMl += quantity;

      regularPaise += expectedPaise;
    }

    // ===================================
    // VALIDATE EXTRA ORDERS
    // ===================================

    for (final order in extraOrders) {
      if (order.customerId != customerId || !validDate(order.deliveryDate)) {
        addBlocker(
          'invalid_extra_order',
          'Invalid Extra Order',
          'Invalid extra order details: ${order.id}',
        );

        continue;
      }

      if (!orderIds.add(order.id)) {
        addBlocker(
          'duplicate_extra_order_id',
          'Duplicate Extra Order',
          'Repeated order ID: ${order.id}',
        );

        continue;
      }

      if (order.isCancelled) {
        cancelledExtraOrders++;
        continue;
      }

      final orderKey =
          '${order.customerId}_'
          '${order.productId}_'
          '${order.deliveryDate}';

      if (!orderKeys.add(orderKey)) {
        addBlocker(
          'duplicate_extra_order',
          'Possible Duplicate Extra Order',
          'Repeated product order on '
              '${order.deliveryDate}.',
        );

        continue;
      }

      if (order.isPending) {
        pendingExtraOrders++;
        continue;
      }

      if (!order.isCompleted) {
        addBlocker(
          'unknown_order_status',
          'Invalid Order Status',
          'Unknown status for order ${order.id}.',
        );

        continue;
      }

      completedExtraOrders++;

      final ml = order.quantityMl;

      final grams = order.quantityGrams;

      int quantity = 0;

      // Current litre-based order.

      if (order.unit == 'L' && ml > 0 && grams == 0) {
        quantity = ml;
      }
      // Current kilogram-based order.
      else if (order.unit == 'kg' && grams > 0 && ml == 0) {
        quantity = grams;
      }
      // Legacy or malformed orders require review.
      else {
        addBlocker(
          'invalid_extra_order_unit',
          'Extra Order Unit Requires Review',
          'Missing or invalid unit for ${order.id}.',
        );

        continue;
      }

      final rate = order.ratePaise;

      if (quantity <= 0 || quantity > 100000) {
        addBlocker(
          'invalid_extra_quantity',
          'Invalid Extra Order Quantity',
          'Invalid quantity for ${order.id}.',
        );

        continue;
      }

      if (rate <= 0 || rate > 100000) {
        addBlocker(
          'invalid_extra_rate',
          'Invalid Extra Order Rate',
          'Invalid rate for ${order.id}.',
        );

        continue;
      }

      final expectedPaise = (quantity * rate + 500) ~/ 1000;

      if (order.totalPaise != expectedPaise) {
        addBlocker(
          'extra_amount_mismatch',
          'Extra Order Amount Mismatch',
          'Stored amount does not match quantity '
              'and rate for ${order.id}.',
        );

        continue;
      }

      extraPaise += expectedPaise;
    }

    // ===================================
    // CHECK UNRESOLVED ORDERS
    // ===================================

    if (pendingExtraOrders > 0) {
      addBlocker(
        'pending_extra_orders',
        'Pending Extra Orders',
        '$pendingExtraOrders extra orders '
            'require completion or cancellation.',
      );
    }

    if (regularPaise < 0 || extraPaise < 0) {
      addBlocker(
        'negative_bill_amount',
        'Invalid Bill Amount',
        'Billing amount cannot be negative.',
      );
    }

    return FinancialValidationResult(
      deliveredQuantityMl: deliveredQuantityMl,
      regularPaise: regularPaise,
      extraPaise: extraPaise,
      completedExtraOrders: completedExtraOrders,
      pendingExtraOrders: pendingExtraOrders,
      cancelledExtraOrders: cancelledExtraOrders,
      issues: List.unmodifiable(issues),
    );
  }
}
