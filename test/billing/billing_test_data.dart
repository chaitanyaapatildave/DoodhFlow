import 'package:doodhdiary/features/customers/models/customer_model.dart';
import 'package:doodhdiary/features/deliveries/models/delivery_model.dart';
import 'package:doodhdiary/features/extra_orders/models/extra_order_model.dart';
import 'package:doodhdiary/features/holidays/models/holiday_model.dart';

/// Shared builders for billing tests. Amounts are in paise, quantities in ml
/// (or grams), and dates are 'YYYY-MM-DD' strings, matching the Firestore
/// records.

const customerId = 'cust_1';

/// Rs 60 per litre.
const ratePerLitre = 6000;

String day(int year, int month, int d) =>
    '$year-${month.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';

CustomerModel customer({String startDate = '2026-03-05'}) => CustomerModel(
  id: customerId,
  name: 'Test Customer',
  phone: '9999999999',
  address: 'Addr',
  area: 'Area',
  productId: 'cow_milk',
  milkmanId: 'mm_1',
  status: 'active',
  language: 'en',
  deliveryStartDate: startDate,
  dailyQuantityMl: 1000,
  ratePaise: ratePerLitre,
);

DeliveryModel delivery(
  String date, {
  String status = 'delivered',
  int ml = 1000,
  int rate = ratePerLitre,
  String forCustomer = customerId,
  String productId = 'cow_milk',
}) => DeliveryModel(
  id: '${forCustomer}_$date',
  customerId: forCustomer,
  milkmanId: 'mm_1',
  productId: productId,
  date: date,
  status: status,
  scheduledQuantityMl: 1000,
  deliveredQuantityMl: ml,
  ratePaise: rate,
);

HolidayModel holiday(String start, String end, {String status = 'approved'}) =>
    HolidayModel(
      id: 'hol_${start}_$end',
      customerId: customerId,
      startDate: start,
      endDate: end,
      status: status,
      reason: 'travel',
    );

ExtraOrderModel extraOrder(
  String id,
  String date, {
  String status = 'completed',
  String unit = 'L',
  int ml = 500,
  int grams = 0,
  int rate = ratePerLitre,
  int? total,
  String productId = 'cow_milk',
}) {
  final qty = unit == 'kg' ? grams : ml;
  return ExtraOrderModel(
    id: id,
    customerId: customerId,
    productId: productId,
    deliveryDate: date,
    status: status,
    unit: unit,
    quantityMl: ml,
    quantityGrams: grams,
    ratePaise: rate,
    totalPaise: total ?? (qty * rate + 500) ~/ 1000,
  );
}

/// One delivered record per day from [fromDay] to [toDay] inclusive.
List<DeliveryModel> deliveredRange(int year, int month, int fromDay, int toDay) =>
    [for (var d = fromDay; d <= toDay; d++) delivery(day(year, month, d))];
