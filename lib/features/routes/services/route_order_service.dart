import '../../../core/business/current_business.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../customers/models/customer_model.dart';

/// The owner's stop order for each milkman, stored in routes/{milkmanId}.
class RouteOrderService {
  static String get businessId => CurrentBusiness.id;

  DocumentReference<Map<String, dynamic>> _doc(String milkmanId) =>
      FirebaseFirestore.instance
          .collection('businesses')
          .doc(businessId)
          .collection('routes')
          .doc(milkmanId);

  /// Saved order, or an empty list if none (or not readable offline).
  Future<List<String>> getOrder(String milkmanId) async {
    try {
      final snap = await _doc(milkmanId).get();
      final ids = snap.data()?['customerIds'];
      return ids is List ? ids.map((e) => e.toString()).toList() : [];
    } catch (_) {
      return [];
    }
  }

  Future<void> saveOrder(String milkmanId, List<String> customerIds) {
    return _doc(milkmanId).set({
      'businessId': businessId,
      'milkmanId': milkmanId,
      'customerIds': customerIds,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Sorts [customers] by [order]; customers not in it go last, by area
  /// then name. Pure and unit-tested.
  static List<CustomerModel> applyOrder(
    List<CustomerModel> customers,
    List<String> order,
  ) {
    final position = {for (var i = 0; i < order.length; i++) order[i]: i};

    int fallback(CustomerModel a, CustomerModel b) {
      final area = a.area.toLowerCase().compareTo(b.area.toLowerCase());
      return area != 0
          ? area
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }

    return [...customers]..sort((a, b) {
      final pa = position[a.id];
      final pb = position[b.id];

      if (pa != null && pb != null) return pa.compareTo(pb);
      if (pa != null) return -1;
      if (pb != null) return 1;
      return fallback(a, b);
    });
  }
}
