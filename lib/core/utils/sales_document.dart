import 'client_balance.dart';

/// How a saved sales invoice or sales return is worded on the PDF, the image,
/// the WhatsApp message and the action dialog.
class SalesDocument {
  final Map<String, dynamic> data;
  final bool isReturn;

  SalesDocument(this.data) : isReturn = data['isReturn'] == true;

  String get number =>
      (data['invoiceNumber'] ?? data['returnNumber'])?.toString() ?? 'INV-000';

  /// Returns saved by older versions don't know the client's balance.
  bool get hasBalance => !isReturn || data['previousBalance'] != null;

  String get title => isReturn ? 'مرتجع مبيعات' : 'فاتورة مبيعات';
  String get totalLabel => isReturn ? 'إجمالي المرتجع' : 'إجمالي الفاتورة';
  String get paidLabel => isReturn ? 'المسترد نقداً للعميل' : 'المدفوع';

  String remainingLabel(double remaining, {bool isArabic = true}) {
    if (!isReturn) {
      return ClientBalance.invoiceChangeLabel(remaining, isArabic: isArabic);
    }
    return isArabic ? 'المخصوم من رصيد العميل' : 'Credit to Client Debt';
  }

  /// A return's credit is good news for the client, like an overpayment.
  bool remainingIsCredit(double remaining) => isReturn || remaining < 0;

  String balanceAfterLabel(double balance) {
    if (balance < 0) return ClientBalance.label(balance, isArabic: true);
    return isReturn ? 'رصيد العميل بعد المرتجع' : 'رصيد العميل بعد الفاتورة';
  }
}
