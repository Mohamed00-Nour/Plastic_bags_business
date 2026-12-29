double _toDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0.0;
}

/// The date an invoice or return counts under in reports: its own date, not
/// the day it was typed in.
Object? reportDateOf(Map<String, dynamic> document) =>
    document['date'] ?? document['createdAt'] ?? document['timestamp'];

/// The profit a sales return cancels: what the client was credited minus the
/// cost of the goods, which are back in stock.
double returnLostProfit(
  Map<String, dynamic> salesReturn,
  Map<String, double> costByProductId,
) {
  final total = _toDouble(salesReturn['totalAmount'] ?? salesReturn['netTotal']);
  var cost = 0.0;
  for (final item in (salesReturn['items'] as List?) ?? const []) {
    if (item is! Map) continue;
    final unitCost =
        item['costPrice'] ?? costByProductId[item['productId']?.toString()];
    cost += _toDouble(item['quantity']) * _toDouble(unitCost);
  }
  return total - cost;
}
