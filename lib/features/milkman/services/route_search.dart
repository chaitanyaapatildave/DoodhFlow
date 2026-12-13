import '../../customers/models/customer_model.dart';

/// Search on the milkman's route: every word typed must appear in the
/// customer's name, address, area or mobile (case ignored).
class RouteSearch {
  static bool matches(CustomerModel c, String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return true;
    final text = '${c.name} ${c.address} ${c.area} ${c.phone}'.toLowerCase();
    return words.every(text.contains);
  }
}
