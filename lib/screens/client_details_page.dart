import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:printing/printing.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/invoice_search.dart';
import '../core/utils/quantity_formatter.dart';
import '../core/utils/sales_document.dart';
import '../services/client_invoice_balance_sync_service.dart';
import '../services/client_statement_pdf_service.dart';
import '../services/sales_invoice_actions_service.dart';
import '../services/whatsapp_invoice_share_service.dart';
import 'sales_invoice_page.dart';

/// Complete, production-ready Client Details & Invoices Page (`ClientDetailsPage`).
class ClientDetailsPage extends StatefulWidget {
  final Map<String, dynamic>? clientData;
  final String? clientId;

  /// Defaults to [FirebaseFirestore.instance]; tests pass an in-memory store.
  final FirebaseFirestore? firestore;

  const ClientDetailsPage({
    super.key,
    this.clientData,
    this.clientId,
    this.firestore,
  });

  @override
  State<ClientDetailsPage> createState() => _ClientDetailsPageState();
}

class _ClientDetailsPageState extends State<ClientDetailsPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final DateFormat _dateFormat = DateFormat('yyyy/MM/dd HH:mm');
  late final FirebaseFirestore _firestore =
      widget.firestore ?? FirebaseFirestore.instance;
  late final ClientInvoiceBalanceSyncService _syncService =
      ClientInvoiceBalanceSyncService(firestore: _firestore);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String get _effectiveClientId {
    if (widget.clientId != null && widget.clientId!.isNotEmpty) {
      return widget.clientId!;
    }
    if (widget.clientData != null && widget.clientData!['id'] != null) {
      return widget.clientData!['id'].toString();
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تفاصيل العميل والمعاملات'),
        centerTitle: true,
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream:
            _effectiveClientId.isNotEmpty
                ? _firestore
                    .collection('clients')
                    .doc(_effectiveClientId)
                    .snapshots()
                : null,
        builder: (context, snapshot) {
          Map<String, dynamic> client = widget.clientData ?? {};
          if (snapshot.hasData &&
              snapshot.data != null &&
              snapshot.data!.exists) {
            client = Map<String, dynamic>.from(snapshot.data!.data() as Map);
            client['id'] = snapshot.data!.id;
          }

          final clientName = client['name']?.toString() ?? 'عميل بدون اسم';
          final clientPhone = client['phone']?.toString() ?? '';
          final clientAddress = client['address']?.toString() ?? '';
          final balance = (client['balance'] ?? 0.0).toDouble();

          return Column(
            children: [
              // 1. Client Header Card
              _buildClientHeaderCard(
                client: client,
                clientName: clientName,
                clientPhone: clientPhone,
                clientAddress: clientAddress,
                balance: balance,
              ),

              // 2. Tab Navigation
              Container(
                color: Theme.of(context).cardColor,
                child: TabBar(
                  controller: _tabController,
                  indicatorColor: AppTheme.primaryColor,
                  labelColor: AppTheme.primaryColor,
                  unselectedLabelColor: Colors.grey,
                  tabs: const [
                    Tab(
                      icon: Icon(Icons.receipt_long_rounded),
                      text: 'الفواتير',
                    ),
                    Tab(
                      icon: Icon(Icons.assignment_return_rounded),
                      text: 'المرتجعات',
                    ),
                    Tab(icon: Icon(Icons.history_rounded), text: 'سجل الرصيد'),
                  ],
                ),
              ),

              // 3. Tab Views Content
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildInvoicesTab(clientName: clientName, isSales: true),
                    _buildInvoicesTab(clientName: clientName, isSales: false),
                    _buildBalanceHistoryTab(client: client),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // Header Card showing Client Info, Balance, and Top Action Buttons
  Widget _buildClientHeaderCard({
    required Map<String, dynamic> client,
    required String clientName,
    required String clientPhone,
    required String clientAddress,
    required double balance,
  }) {
    Color balanceColor;
    String balanceTitle;
    if (balance > 0) {
      balanceColor = AppTheme.dangerColor;
      balanceTitle = 'مديونية مستحقة على العميل';
    } else if (balance < 0) {
      balanceColor = Colors.blue;
      balanceTitle = 'رصيد دائن للعميل';
    } else {
      balanceColor = AppTheme.successColor;
      balanceTitle = 'لا يوجد مديونية';
    }

    final identity = Row(
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.15),
          child: Text(
            clientName.isNotEmpty
                ? clientName.substring(0, 1).toUpperCase()
                : 'C',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: AppTheme.primaryColor,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                clientName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (clientPhone.isNotEmpty) ...[
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(
                      Icons.phone_rounded,
                      size: 14,
                      color: Colors.grey,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        clientPhone,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (clientAddress.isNotEmpty) ...[
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on_rounded,
                      size: 14,
                      color: Colors.grey,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        clientAddress,
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 12,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final balanceBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: balanceColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: balanceColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            balanceTitle,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 10,
              color: balanceColor,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '\$${balance.toStringAsFixed(2)}',
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: balanceColor,
            ),
          ),
        ],
      ),
    );

    return Card(
      margin: const EdgeInsets.all(16),
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 560) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      identity,
                      const SizedBox(height: 12),
                      balanceBadge,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: identity),
                    const SizedBox(width: 16),
                    balanceBadge,
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),

            // Action Buttons Bar
            LayoutBuilder(
              builder: (context, constraints) {
                final adjustButton = ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(
                    Icons.account_balance_wallet_rounded,
                    size: 18,
                  ),
                  label: Text(
                    Localizations.localeOf(context).languageCode == 'ar'
                        ? 'إضافة أو خصم رصيد'
                        : 'Add or Deduct Balance',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onPressed: () => _showBalanceAdjustmentModal(context, client),
                );
                final statementButton = OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primaryColor,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    side: const BorderSide(color: AppTheme.primaryColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text(
                    'كشف الحساب',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onPressed: () => _showStatementFilterDialog(context, client),
                );

                if (constraints.maxWidth < 430) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      adjustButton,
                      const SizedBox(height: 8),
                      statementButton,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: adjustButton),
                    const SizedBox(width: 12),
                    Expanded(child: statementButton),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // Invoices Tab (Collapsible List for Sales or Returns)
  Widget _buildInvoicesTab({
    required String clientName,
    required bool isSales,
  }) {
    final collectionName = isSales ? 'sales_invoices' : 'return_invoices';

    return StreamBuilder<QuerySnapshot>(
      stream:
          _firestore
              .collection(collectionName)
              // By id: a renamed client keeps its invoices and returns.
              .where(
                _effectiveClientId.isNotEmpty ? 'clientId' : 'clientName',
                isEqualTo:
                    _effectiveClientId.isNotEmpty
                        ? _effectiveClientId
                        : clientName,
              )
              .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isSales
                      ? Icons.receipt_long_outlined
                      : Icons.assignment_return_outlined,
                  size: 64,
                  color: Colors.grey,
                ),
                const SizedBox(height: 12),
                Text(
                  isSales
                      ? 'لا يوجد فواتير مبيعات لهذا العميل'
                      : 'لا يوجد فواتير مرتجعات لهذا العميل',
                  style: const TextStyle(fontSize: 16, color: Colors.grey),
                ),
              ],
            ),
          );
        }

        final invoices =
            docs.map((doc) {
                final data = Map<String, dynamic>.from(doc.data() as Map);
                data['id'] = doc.id;
                return data;
              }).toList()
              ..sort(compareInvoicesByNumberDesc);

        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          itemCount: invoices.length,
          itemBuilder: (context, index) {
            final inv = invoices[index];
            return _buildCollapsibleInvoiceCard(invoice: inv, isSales: isSales);
          },
        );
      },
    );
  }

  // Collapsible Invoice Card Item
  Widget _buildCollapsibleInvoiceCard({
    required Map<String, dynamic> invoice,
    required bool isSales,
  }) {
    final document = SalesDocument(invoice);
    final invoiceNumber = document.number;
    final totalAmount = (invoice['totalAmount'] ?? 0.0).toDouble();
    final paidAmount = (invoice['paidAmount'] ?? 0.0).toDouble();
    final remainingAmount =
        (invoice['remainingAmount'] ?? (totalAmount - paidAmount)).toDouble();
    final discount = (invoice['discount'] ?? 0.0).toDouble();
    final subtotal =
        (invoice['subtotal'] ?? (totalAmount + discount)).toDouble();
    final notes = invoice['notes']?.toString().trim() ?? '';
    final items =
        (invoice['items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final rawFees =
        invoice['additionalFees'] ??
        invoice['additionalExpenses'] ??
        invoice['additionalCosts'];
    final additionalFeeAmount =
        (invoice['additionalFeeAmount'] ?? 0.0).toDouble();
    final paymentMethod = invoice['paymentMethod']?.toString() ?? 'نقدي';

    final rawDate = invoice['date'] ?? invoice['createdAt'];
    DateTime date = DateTime.now();
    if (rawDate is Timestamp) date = rawDate.toDate();

    Color statusColor;
    String statusText;
    if (!isSales) {
      // A return never leaves the client owing money.
      statusColor = AppTheme.successColor;
      if (paidAmount <= 0) {
        statusText = 'خُصم من رصيد العميل';
      } else if (remainingAmount <= 0) {
        statusText = 'مسترد نقداً';
      } else {
        statusText = 'مسترد نقداً جزئياً';
      }
    } else if (remainingAmount <= 0) {
      statusColor = AppTheme.successColor;
      statusText = 'مدفوع بالكامل';
    } else if (paidAmount > 0) {
      statusColor = Colors.amber;
      statusText = 'مدفوع جزئياً';
    } else {
      statusColor = AppTheme.dangerColor;
      statusText = 'آجل / متبقي';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(
          backgroundColor:
              isSales
                  ? AppTheme.successColor.withValues(alpha: 0.15)
                  : Colors.orange.withValues(alpha: 0.15),
          child: Icon(
            isSales ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            color: isSales ? AppTheme.successColor : Colors.orange,
            size: 20,
          ),
        ),
        title: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '#$invoiceNumber',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                statusText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(
          isSales
              ? '${_dateFormat.format(date)} • $paymentMethod'
              : _dateFormat.format(date),
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '\$${totalAmount.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            if (remainingAmount > 0)
              Text(
                '${isSales ? 'متبقي' : 'خصم من الرصيد'}: \$${remainingAmount.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 11,
                  color:
                      isSales ? AppTheme.dangerColor : AppTheme.successColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Divider(),
                const Text(
                  'تفاصيل الأصناف:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.grey.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Column(
                    children:
                        items.map((item) {
                          final name =
                              item['productName'] ?? item['name'] ?? 'منتج';
                          final rawQty = item['quantity'] ?? 1;
                          final qty =
                              rawQty is num
                                  ? rawQty.toDouble()
                                  : double.tryParse(rawQty.toString()) ?? 1.0;
                          final price = (item['price'] ?? 0.0).toDouble();
                          final total = price * qty;
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    name,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                                Text(
                                  'x${formatQuantity(qty)}',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  '\$${price.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  '\$${total.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                if (rawFees is List && rawFees.isNotEmpty) ...[
                  ...rawFees
                      .where(
                        (f) =>
                            f is Map &&
                            (((f['amount'] ?? f['value'] ?? 0.0) as num) > 0 ||
                                (f['name'] ?? f['label'] ?? '')
                                    .toString()
                                    .isNotEmpty),
                      )
                      .map((f) {
                        final name =
                            (f['name'] ?? f['label'] ?? 'مصروف إضافي')
                                .toString();
                        final amount =
                            ((f['amount'] ?? f['value'] ?? 0.0) as num)
                                .toDouble();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  color: Colors.orange,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                '+\$${amount.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  color: Colors.orange,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                ] else if (additionalFeeAmount > 0) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'مصاريف إضافية',
                        style: TextStyle(color: Colors.orange, fontSize: 13),
                      ),
                      Text(
                        '+\$${additionalFeeAmount.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.orange,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                if (discount > 0) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'المجموع قبل الخصم: \$${subtotal.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        'الخصم: \$${discount.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.orange,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${document.paidLabel}: \$${paidAmount.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      '${document.remainingLabel(remainingAmount)}: \$${remainingAmount.abs().toStringAsFixed(2)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color:
                            document.remainingIsCredit(remainingAmount)
                                ? AppTheme.successColor
                                : AppTheme.dangerColor,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.blue.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.note_alt_rounded,
                          size: 16,
                          color: Colors.blue,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'ملاحظات: $notes',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.blue,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Divider(),

                // Action Buttons for this Invoice
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.primaryColor,
                      ),
                      icon: const Icon(Icons.edit_rounded, size: 18),
                      label: const Text('تعديل'),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder:
                                (context) =>
                                    isSales
                                        ? SalesInvoicePage(
                                          initialInvoiceData: invoice,
                                          firestore: widget.firestore,
                                        )
                                        : SalesInvoicePage(
                                          initialReturnData: invoice,
                                          firestore: widget.firestore,
                                        ),
                          ),
                        );
                      },
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Colors.red),
                      icon: const Icon(Icons.delete_forever_rounded, size: 18),
                      label: const Text('حذف'),
                      onPressed: () async {
                        if (isSales) {
                          await SalesInvoiceActionsService.deleteSalesInvoice(
                            context: context,
                            invoiceData: invoice,
                            database: _firestore,
                          );
                        } else {
                          await SalesInvoiceActionsService.deleteSalesReturn(
                            context: context,
                            returnData: invoice,
                            database: _firestore,
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      icon: const Icon(Icons.print_rounded, size: 18),
                      label: const Text('طباعة'),
                      onPressed: () async {
                        final pdfBytes =
                            await ClientStatementPdfService.generateSalesInvoicePdf(
                              invoiceData: invoice,
                            );
                        await Printing.layoutPdf(onLayout: (_) => pdfBytes);
                      },
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.share_rounded, size: 18),
                      label: const Text('مشاركة واتساب'),
                      onPressed: () async {
                        final pdfBytes =
                            await ClientStatementPdfService.generateSalesInvoicePdf(
                              invoiceData: invoice,
                            );
                        if (!mounted) return;
                        await WhatsappInvoiceShareService.showShareOptions(
                          context: context,
                          invoiceData: invoice,
                          pdfBytes: pdfBytes,
                          isSalesInvoice: isSales,
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Balance History Tab
  Widget _buildBalanceHistoryTab({required Map<String, dynamic> client}) {
    return StreamBuilder<List<ClientBalanceRecord>>(
      stream:
          _effectiveClientId.isNotEmpty
              ? _syncService.getClientBalanceHistoryStream(_effectiveClientId)
              : Stream.value([]),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final records = snapshot.data ?? [];
        if (records.isEmpty) {
          return const Center(
            child: Text(
              'لا يوجد سجل كشف حساب لهذا العميل حتى الآن',
              style: TextStyle(color: Colors.grey, fontSize: 15),
            ),
          );
        }

        final isArabic = Localizations.localeOf(context).languageCode == 'ar';

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: records.length,
          itemBuilder: (context, index) {
            final rec = records[index];
            final signedAmount = ClientInvoiceBalanceSyncService.signedAmount(
              rec,
            );
            final isReduction = signedAmount < 0;
            final isIncrease = signedAmount > 0;

            Color amountColor = Colors.grey;
            IconData icon = Icons.swap_horiz_rounded;
            if (isReduction) {
              amountColor = AppTheme.successColor;
              icon = Icons.add_circle_outline_rounded;
            } else if (isIncrease) {
              amountColor = AppTheme.dangerColor;
              icon = Icons.remove_circle_outline_rounded;
            }

            final String typeDesc;
            if (rec.description.startsWith('تعديل قيمة فاتورة #')) {
              typeDesc =
                  rec.invoiceNumber.isNotEmpty
                      ? 'تعديل فاتورة مبيعات #${rec.invoiceNumber}'
                      : 'تعديل فاتورة مبيعات';
            } else if (rec.type == 'manual_debt' ||
                rec.type == 'debt' ||
                (rec.type == 'sales_invoice' && rec.invoiceNumber.isEmpty)) {
              typeDesc = 'إضافة مديونية';
            } else if (rec.type == 'sales_invoice') {
              typeDesc =
                  'فاتورة مبيعات ${rec.invoiceNumber.isNotEmpty ? "#${rec.invoiceNumber}" : ""}';
            } else if (rec.type == 'payment') {
              typeDesc =
                  rec.invoiceNumber.isNotEmpty
                      ? 'تحصيل من فاتورة #${rec.invoiceNumber}'
                      : 'تحصيل دفعة مالية';
            } else if (rec.type == 'sales_return') {
              typeDesc =
                  rec.invoiceNumber.isNotEmpty
                      ? 'فاتورة مرتجع #${rec.invoiceNumber}'
                      : 'فاتورة مرتجع';
            } else if (rec.type == 'cancellation') {
              typeDesc =
                  rec.invoiceNumber.isNotEmpty
                      ? 'إلغاء فاتورة #${rec.invoiceNumber}'
                      : 'إلغاء فاتورة';
            } else if (rec.type == 'opening') {
              typeDesc = 'رصيد افتتاحي';
            } else {
              typeDesc = 'حركة رصيد';
            }

            final hasCustomNote = rec.notes.trim().isNotEmpty;

            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: amountColor.withValues(alpha: 0.15),
                          child: Icon(icon, color: amountColor, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                typeDesc,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _dateFormat.format(rec.timestamp),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '\$${rec.amount.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: amountColor,
                              ),
                            ),
                            Text(
                              'الرصيد بعدها: \$${rec.balanceAfter.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 4),
                        PopupMenuButton<String>(
                          icon: const Icon(
                            Icons.more_vert_rounded,
                            color: Colors.grey,
                          ),
                          onSelected: (val) async {
                            if (!await _isManualRecord(rec, isArabic)) return;
                            if (!context.mounted) return;
                            if (val == 'edit') {
                              _showEditBalanceRecordDialog(context, rec);
                            } else if (val == 'delete') {
                              _confirmDeleteBalanceRecord(context, rec);
                            }
                          },
                          itemBuilder:
                              (context) => [
                                PopupMenuItem<String>(
                                  value: 'edit',
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.edit_rounded,
                                        color: AppTheme.primaryColor,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(isArabic ? 'تعديل الحركة' : 'Edit'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem<String>(
                                  value: 'delete',
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Colors.redAccent,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isArabic ? 'حذف الحركة' : 'Delete',
                                        style: const TextStyle(
                                          color: Colors.redAccent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                        ),
                      ],
                    ),
                    if (hasCustomNote) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppTheme.primaryColor.withValues(alpha: 0.3),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.sticky_note_2_rounded,
                              size: 15,
                              color: AppTheme.primaryLight,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${isArabic ? "ملاحظات: " : "Notes: "}${rec.notes}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFE2E8F0),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Rows of an existing invoice or return can't be changed here: that would
  /// leave the document as it was and correct the balance twice. Tells the
  /// user where to go instead.
  Future<bool> _isManualRecord(
    ClientBalanceRecord record,
    bool isArabic,
  ) async {
    String message;
    try {
      switch (await _syncService.balanceRecordSource(record)) {
        case BalanceRecordSource.manual:
          return true;
        case BalanceRecordSource.salesInvoice:
          message =
              isArabic
                  ? 'هذه الحركة تابعة لفاتورة المبيعات #${record.invoiceNumber}. عدّل الفاتورة نفسها أو احذفها وسيتم تحديث الرصيد تلقائياً'
                  : 'This record belongs to sales invoice #${record.invoiceNumber}. Edit or delete the invoice itself and the balance will update.';
        case BalanceRecordSource.salesReturn:
          message =
              isArabic
                  ? 'هذه الحركة تابعة لمرتجع المبيعات #${record.invoiceNumber}. عدّل المرتجع نفسه أو احذفه وسيتم تحديث الرصيد تلقائياً'
                  : 'This record belongs to sales return #${record.invoiceNumber}. Edit or delete the return itself and the balance will update.';
      }
    } catch (e) {
      message = isArabic ? 'تعذر التحقق من الحركة: $e' : 'Could not check: $e';
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppTheme.warningColor,
        ),
      );
    }
    return false;
  }

  void _confirmDeleteBalanceRecord(
    BuildContext context,
    ClientBalanceRecord record,
  ) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final pageContext = context;

    showDialog(
      context: context,
      builder:
          (dialogCtx) => AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.red),
                const SizedBox(width: 8),
                Text(isArabic ? 'تأكيد حذف الحركة' : 'Confirm Delete Record'),
              ],
            ),
            content: Text(
              isArabic
                  ? 'هل أنت تأكد من حذف حركة الرصيد بقيمة \$${record.amount.toStringAsFixed(2)}؟ سيتم إعادة احتساب وتحديث رصيد العميل آلياً.'
                  : 'Are you sure you want to delete this balance record of \$${record.amount.toStringAsFixed(2)}? Client balance will be recalculated.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: Text(isArabic ? 'إلغاء' : 'Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () async {
                  Navigator.pop(dialogCtx);

                  // Show loading overlay
                  BuildContext? loadingContext;
                  showDialog(
                    context: pageContext,
                    barrierDismissible: false,
                    builder: (lCtx) {
                      loadingContext = lCtx;
                      return AlertDialog(
                        content: Row(
                          children: [
                            const CircularProgressIndicator(),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Text(
                                isArabic
                                    ? 'جاري حذف حركة الرصيد...'
                                    : 'Deleting balance record...',
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );

                  try {
                    await _syncService.deleteBalanceRecord(
                      clientId: _effectiveClientId,
                      record: record,
                    );

                    if (loadingContext != null && loadingContext!.mounted) {
                      Navigator.pop(loadingContext!);
                    }

                    if (pageContext.mounted) {
                      ScaffoldMessenger.of(pageContext).showSnackBar(
                        SnackBar(
                          content: Text(
                            isArabic
                                ? 'تم حذف حركة الرصيد وتحديث حساب العميل بنجاح'
                                : 'Balance record deleted & client balance updated!',
                          ),
                          backgroundColor: AppTheme.successColor,
                        ),
                      );
                    }
                  } catch (e) {
                    if (loadingContext != null && loadingContext!.mounted) {
                      Navigator.pop(loadingContext!);
                    }
                    if (pageContext.mounted) {
                      ScaffoldMessenger.of(pageContext).showSnackBar(
                        SnackBar(
                          content: Text('Error deleting record: $e'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                },
                child: Text(
                  isArabic ? 'حذف' : 'Delete',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
    );
  }

  void _showEditBalanceRecordDialog(
    BuildContext context,
    ClientBalanceRecord record,
  ) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final pageContext = context;

    final amountController = TextEditingController(
      text: record.amount.toStringAsFixed(2),
    );
    final existingNote =
        record.notes.isNotEmpty
            ? record.notes
            : (record.description != 'تحصيل دفعة نقداً' &&
                    record.description != 'إضافة مديونية' &&
                    !record.description.startsWith('تحصيل من فاتورة #')
                ? record.description
                : '');
    final notesController = TextEditingController(text: existingNote);
    String selectedType = record.type;
    DateTime selectedDate = record.timestamp;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(
                    Icons.edit_note_rounded,
                    color: AppTheme.primaryColor,
                  ),
                  const SizedBox(width: 8),
                  Text(isArabic ? 'تعديل حركة الرصيد' : 'Edit Balance Record'),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: isArabic ? 'المبلغ (\$)' : 'Amount (\$)',
                        prefixIcon: const Icon(Icons.attach_money),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: selectedType,
                      decoration: InputDecoration(
                        labelText: isArabic ? 'نوع الحركة' : 'Transaction Type',
                        prefixIcon: const Icon(Icons.category),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'manual_debt',
                          child: Text(isArabic ? 'إضافة مديونية' : 'Add Debt'),
                        ),
                        DropdownMenuItem(
                          value: 'payment',
                          child: Text(
                            isArabic
                                ? 'تحصيل دفعة مالية'
                                : 'Payment Collection',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'sales_return',
                          child: Text(
                            isArabic ? 'فاتورة مرتجع' : 'Sales Return',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'sales_invoice',
                          child: Text(
                            isArabic ? 'فاتورة مبيعات' : 'Sales Invoice',
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null)
                          setDialogState(() => selectedType = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          isArabic
                              ? 'التاريخ: ${DateFormat('yyyy/MM/dd HH:mm').format(selectedDate)}'
                              : 'Date: ${DateFormat('yyyy/MM/dd HH:mm').format(selectedDate)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(
                            Icons.calendar_month,
                            color: AppTheme.primaryColor,
                          ),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: selectedDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime.now().add(
                                const Duration(days: 365),
                              ),
                            );
                            if (picked != null) {
                              setDialogState(() => selectedDate = picked);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesController,
                      decoration: InputDecoration(
                        labelText: isArabic ? 'ملاحظات الحركة' : 'Notes',
                        prefixIcon: const Icon(Icons.note),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text(isArabic ? 'إلغاء' : 'Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final newAmount =
                        double.tryParse(amountController.text.trim()) ?? 0.0;
                    if (newAmount <= 0) return;

                    Navigator.pop(dialogCtx);

                    // Show loading overlay
                    BuildContext? loadingContext;
                    showDialog(
                      context: pageContext,
                      barrierDismissible: false,
                      builder: (lCtx) {
                        loadingContext = lCtx;
                        return AlertDialog(
                          content: Row(
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Text(
                                  isArabic
                                      ? 'جاري تعديل حركة الرصيد...'
                                      : 'Updating balance record...',
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );

                    try {
                      await _syncService.updateBalanceRecord(
                        clientId: _effectiveClientId,
                        oldRecord: record,
                        newAmount: newAmount,
                        newType: selectedType,
                        newDate: selectedDate,
                        newNotes:
                            notesController.text.trim().isNotEmpty
                                ? notesController.text.trim()
                                : null,
                      );

                      if (loadingContext != null && loadingContext!.mounted) {
                        Navigator.pop(loadingContext!);
                      }

                      if (pageContext.mounted) {
                        ScaffoldMessenger.of(pageContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              isArabic
                                  ? 'تم تعديل حركة الرصيد وتحديث حساب العميل بنجاح'
                                  : 'Balance record updated successfully!',
                            ),
                            backgroundColor: AppTheme.successColor,
                          ),
                        );
                      }
                    } catch (e) {
                      if (loadingContext != null && loadingContext!.mounted) {
                        Navigator.pop(loadingContext!);
                      }
                      if (pageContext.mounted) {
                        ScaffoldMessenger.of(pageContext).showSnackBar(
                          SnackBar(
                            content: Text('Error updating record: $e'),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
                    }
                  },
                  child: Text(isArabic ? 'حفظ التعديلات' : 'Save Changes'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Balance Adjustment Modal (Tabs for Add Payment / Add Debt)
  void _showBalanceAdjustmentModal(
    BuildContext context,
    Map<String, dynamic> client,
  ) {
    final amountController = TextEditingController();
    final notesController = TextEditingController();
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    DateTime selectedDate = DateTime.now();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bCtx) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return DefaultTabController(
              length: 2,
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(bCtx).viewInsets.bottom + 20,
                  top: 20,
                  left: 20,
                  right: 20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isArabic ? 'تعديل رصيد العميل' : 'Adjust Client Balance',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TabBar(
                      indicatorColor: AppTheme.primaryColor,
                      labelColor: AppTheme.primaryColor,
                      unselectedLabelColor: Colors.grey,
                      tabs: [
                        Tab(
                          text:
                              isArabic
                                  ? 'إضافة دفعة (خصم رصيد)'
                                  : 'Add Payment (Deduct)',
                        ),
                        Tab(
                          text:
                              isArabic
                                  ? 'إضافة مديونية (زيادة رصيد)'
                                  : 'Add Debt (Increase)',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: isArabic ? 'المبلغ (\$)' : 'Amount (\$)',
                        prefixIcon: const Icon(Icons.attach_money_rounded),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesController,
                      decoration: InputDecoration(
                        labelText:
                            isArabic
                                ? 'ملاحظات / طريقة الدفع'
                                : 'Notes / Payment Method',
                        prefixIcon: const Icon(Icons.note_alt_rounded),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Record date (defaults to now; can be backdated)
                    InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: sheetContext,
                          initialDate: selectedDate,
                          firstDate: DateTime(2020),
                          lastDate: now,
                        );
                        if (picked == null) return;
                        // Keep the current time of day so records on the same
                        // day stay in the order they were entered.
                        setSheetState(() {
                          selectedDate = DateTime(
                            picked.year,
                            picked.month,
                            picked.day,
                            now.hour,
                            now.minute,
                            now.second,
                          );
                        });
                      },
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: isArabic ? 'تاريخ العملية' : 'Record Date',
                          prefixIcon: const Icon(
                            Icons.calendar_month_rounded,
                            color: AppTheme.primaryColor,
                          ),
                          border: const OutlineInputBorder(),
                        ),
                        child: Text(
                          DateFormat('yyyy/MM/dd').format(selectedDate),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: TabBarView(
                        children: [
                          // Mode 1: Add Payment (Reduce Balance)
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.successColor,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.check_circle_rounded),
                            label: Text(
                              isArabic
                                  ? 'تسجيل الدفعة وخصم المديونية'
                                  : 'Record Payment & Reduce Debt',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: () async {
                              final amt =
                                  double.tryParse(amountController.text) ?? 0.0;
                              if (amt <= 0) return;
                              Navigator.of(bCtx).pop();

                              await _addManualPayment(
                                amount: amt,
                                notes: notesController.text.trim(),
                                date: selectedDate,
                              );

                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isArabic
                                          ? 'تم تسجيل الدفعة وتحديث رصيد العميل بنجاح'
                                          : 'Payment recorded and client balance updated',
                                    ),
                                  ),
                                );
                              }
                            },
                          ),

                          // Mode 2: Add Debt (Increase Balance)
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.dangerColor,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.add_circle_rounded),
                            label: Text(
                              isArabic
                                  ? 'إضافة مديونية جديدة على العميل'
                                  : 'Add New Debt to Client',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: () async {
                              final amt =
                                  double.tryParse(amountController.text) ?? 0.0;
                              if (amt <= 0) return;
                              Navigator.of(bCtx).pop();

                              await _addManualDebt(
                                amount: amt,
                                notes: notesController.text.trim(),
                                date: selectedDate,
                              );

                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isArabic
                                          ? 'تم إضافة المديونية وتحديث رصيد العميل بنجاح'
                                          : 'Debt added and client balance updated',
                                    ),
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // Atomic payment addition transaction
  Future<void> _addManualPayment({
    required double amount,
    required String notes,
    required DateTime date,
  }) async {
    final firestore = _firestore;
    final clientRef = firestore.collection('clients').doc(_effectiveClientId);

    await firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(clientRef);
      if (!snapshot.exists) return;

      final currentBalance = (snapshot.data()?['balance'] ?? 0.0).toDouble();
      final newBalance = currentBalance - amount;

      transaction.update(clientRef, {'balance': newBalance});

      final historyRef = clientRef.collection('balanceHistory').doc();
      transaction.set(historyRef, {
        'type': 'payment',
        'description': notes.isEmpty ? 'تحصيل دفعة نقداً' : notes,
        'notes': notes,
        'amount': amount,
        'balanceBefore': currentBalance,
        'balanceAfter': newBalance,
        'timestamp': Timestamp.fromDate(date),
        'entryOrder': 0,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // Atomic manual debt addition transaction
  Future<void> _addManualDebt({
    required double amount,
    required String notes,
    required DateTime date,
  }) async {
    final firestore = _firestore;
    final clientRef = firestore.collection('clients').doc(_effectiveClientId);

    await firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(clientRef);
      if (!snapshot.exists) return;

      final currentBalance = (snapshot.data()?['balance'] ?? 0.0).toDouble();
      final newBalance = currentBalance + amount;

      transaction.update(clientRef, {'balance': newBalance});

      final historyRef = clientRef.collection('balanceHistory').doc();
      transaction.set(historyRef, {
        'type': 'manual_debt',
        'description': notes.isEmpty ? 'إضافة مديونية' : notes,
        'notes': notes,
        'amount': amount,
        'balanceBefore': currentBalance,
        'balanceAfter': newBalance,
        'timestamp': Timestamp.fromDate(date),
        'entryOrder': 0,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  // Statement Filter Dialog (Date range & Statement Type)
  void _showStatementFilterDialog(
    BuildContext context,
    Map<String, dynamic> client,
  ) {
    final pageContext = context;
    DateTime fromDate = DateTime.now().subtract(const Duration(days: 30));
    DateTime toDate = DateTime.now();

    showDialog(
      context: context,
      builder: (dCtx) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text(
                'كشف حساب العميل (PDF)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.date_range_rounded,
                      color: AppTheme.primaryColor,
                    ),
                    title: const Text('من تاريخ:'),
                    subtitle: Text(DateFormat('yyyy/MM/dd').format(fromDate)),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: dialogContext,
                        initialDate: fromDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) {
                        setDialogState(() => fromDate = picked);
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.event_rounded,
                      color: AppTheme.primaryColor,
                    ),
                    title: const Text('إلى تاريخ:'),
                    subtitle: Text(DateFormat('yyyy/MM/dd').format(toDate)),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: dialogContext,
                        initialDate: toDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) {
                        setDialogState(() => toDate = picked);
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dCtx).pop(),
                  child: const Text('إلغاء'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  label: const Text('عرض وتصدير كشف الحساب'),
                  onPressed: () async {
                    Navigator.of(dCtx).pop();

                    // Show Loading Overlay
                    BuildContext? loadingDialogContext;
                    showDialog(
                      context: pageContext,
                      barrierDismissible: false,
                      builder: (lCtx) {
                        loadingDialogContext = lCtx;
                        return Center(
                          child: Card(
                            color: const Color(0xFF1E293B),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 18,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                    color: AppTheme.primaryColor,
                                  ),
                                  SizedBox(width: 16),
                                  Text(
                                    'جاري إعداد وتوليد كشف الحساب PDF...',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    );

                    try {
                      debugPrint('=== STATEMENT GENERATION DEBUG ===');
                      debugPrint('effectiveClientId: $_effectiveClientId');
                      debugPrint('Client Map: $client');
                      debugPrint('fromDate: $fromDate, toDate: $toDate');

                      List<ClientBalanceRecord> allRecords = [];
                      try {
                        allRecords = await _syncService
                            .getClientBalanceHistoryStream(_effectiveClientId)
                            .first
                            .timeout(const Duration(seconds: 4));
                      } catch (err) {
                        debugPrint('Stream first timeout/err: $err');
                      }

                      debugPrint(
                        'Total calculated records for client: ${allRecords.length}',
                      );

                      final startLimit = DateTime(
                        fromDate.year,
                        fromDate.month,
                        fromDate.day,
                        0,
                        0,
                        0,
                      );
                      final endLimit = DateTime(
                        toDate.year,
                        toDate.month,
                        toDate.day,
                        23,
                        59,
                        59,
                      );

                      final filteredRecords =
                          allRecords.where((r) {
                              return (r.timestamp.isAfter(
                                        startLimit.subtract(
                                          const Duration(seconds: 1),
                                        ),
                                      ) &&
                                      r.timestamp.isBefore(
                                        endLimit.add(
                                          const Duration(seconds: 1),
                                        ),
                                      )) ||
                                  r.type == 'opening';
                            }).toList()
                            ..sort(
                              (a, b) => a.timestamp.compareTo(b.timestamp),
                            );

                      debugPrint(
                        'Filtered records count: ${filteredRecords.length}',
                      );

                      if (loadingDialogContext != null &&
                          loadingDialogContext!.mounted) {
                        Navigator.of(
                          loadingDialogContext!,
                        ).pop(); // Pop loading overlay cleanly
                      }

                      if (!pageContext.mounted) {
                        debugPrint('pageContext no longer mounted');
                        return;
                      }

                      await ClientStatementPdfService.showStatementActionDialog(
                        context: pageContext,
                        clientData: client,
                        records: filteredRecords,
                      );
                    } catch (e, stackTrace) {
                      debugPrint('Error generating statement: $e');
                      debugPrint('StackTrace: $stackTrace');
                      if (loadingDialogContext != null &&
                          loadingDialogContext!.mounted) {
                        Navigator.of(loadingDialogContext!).pop();
                      }
                      if (!pageContext.mounted) return;
                      ScaffoldMessenger.of(pageContext).showSnackBar(
                        SnackBar(
                          content: Text('حدث خطأ أثناء إعداد كشف الحساب: $e'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }
}
