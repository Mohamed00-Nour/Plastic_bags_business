import 'package:cloud_firestore/cloud_firestore.dart';

/// The independent serial sequences (#1, #2, #3…).
enum InvoiceSequence {
  salesInvoice('sales_invoices', 'sales'),
  salesReturn('sales_returns', 'return');

  const InvoiceSequence(this.counterId, this.reservationPrefix);

  /// Document id in `counters/` holding the highest number used so far.
  final String counterId;

  /// Prefix of the reservation document ids in `invoice_numbers/`.
  final String reservationPrefix;
}

/// Thrown when the chosen number already belongs to another invoice/return.
class DuplicateInvoiceNumberException implements Exception {
  final int number;

  const DuplicateInvoiceNumberException(this.number);

  @override
  String toString() => 'Number #$number is already used.';
}

/// Numbers read inside a transaction, before any write.
class InvoiceNumberCheck {
  final InvoiceSequence sequence;
  final int number;
  final int lastNumber;
  final bool taken;

  const InvoiceNumberCheck._(
    this.sequence,
    this.number,
    this.lastNumber,
    this.taken,
  );
}

/// Hands out serial invoice numbers and guarantees each is used once.
///
/// Every used number has a document `invoice_numbers/{prefix}_{n}`; creating
/// it in the same transaction as the invoice makes duplicates impossible,
/// even across devices. Deleting an invoice replaces that document with a
/// marker `invoice_numbers/{prefix}_deleted_{n}`: the number is never
/// suggested again, but can still be typed in. Old timestamp numbers (INV-…,
/// RET-…) are not part of the sequence.
///
/// `counters/{sequence}.lastNumber` is the highest number used. Only older
/// app versions read it, for their suggestion.
class InvoiceNumberService {
  final FirebaseFirestore _firestore;

  InvoiceNumberService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  /// Parses user input such as "5" or "#5". Returns null when it is not a
  /// whole number above zero.
  static int? parse(String? raw) {
    if (raw == null) return null;
    var text = raw.trim();
    if (text.startsWith('#')) text = text.substring(1).trim();
    if (!RegExp(r'^\d{1,9}$').hasMatch(text)) return null;
    final value = int.parse(text);
    return value > 0 ? value : null;
  }

  DocumentReference<Map<String, dynamic>> _counterRef(InvoiceSequence s) =>
      _firestore.collection('counters').doc(s.counterId);

  DocumentReference<Map<String, dynamic>> reservationRef(
    InvoiceSequence s,
    int number,
  ) => _firestore
      .collection('invoice_numbers')
      .doc('${s.reservationPrefix}_$number');

  /// Shares the reservations' id prefix, so [suggestNext] reads both.
  DocumentReference<Map<String, dynamic>> _deletedMarkerRef(
    InvoiceSequence s,
    int number,
  ) => _firestore
      .collection('invoice_numbers')
      .doc('${s.reservationPrefix}_deleted_$number');

  static int _lastNumberFrom(DocumentSnapshot<Map<String, dynamic>> snap) {
    final data = snap.exists ? snap.data() : null;
    final raw = data == null ? null : data['lastNumber'];
    return raw is num ? raw.toInt() : 0;
  }

  /// The number to pre-fill on a new invoice: the smallest one never used.
  /// After #1, #2 and #10 this is 3. Deleted numbers count as used.
  ///
  /// Always asks the server: a partly filled cache would show false gaps.
  Future<int> suggestNext(InvoiceSequence s) async {
    final snapshot = await _firestore
        .collection('invoice_numbers')
        .where(
          FieldPath.documentId,
          isGreaterThanOrEqualTo: '${s.reservationPrefix}_',
          // '`' is the character right after '_'.
          isLessThan: '${s.reservationPrefix}`',
        )
        .get(const GetOptions(source: Source.server));
    final used = {
      for (final doc in snapshot.docs) (doc.data()['number'] as num?)?.toInt(),
    };
    var next = 1;
    while (used.contains(next)) {
      next++;
    }
    return next;
  }

  /// Like [suggestNext], or null if it can't be loaded (e.g. offline).
  Future<int?> trySuggestNext(InvoiceSequence s) async {
    try {
      return await suggestNext(s);
    } catch (_) {
      return null;
    }
  }

  /// Reads the counter and reservation. Call before any write in [t].
  Future<InvoiceNumberCheck> check(
    Transaction t,
    InvoiceSequence s,
    int number,
  ) async {
    final counter = await t.get(_counterRef(s));
    final reservation = await t.get(reservationRef(s, number));
    return InvoiceNumberCheck._(
      s,
      number,
      _lastNumberFrom(counter),
      reservation.exists,
    );
  }

  /// Throws if the number is taken; otherwise reserves it and raises the
  /// counter when needed. Call after [check], in the same transaction.
  void reserve(Transaction t, InvoiceNumberCheck c, {required String docId}) {
    if (c.taken) throw DuplicateInvoiceNumberException(c.number);
    t.set(reservationRef(c.sequence, c.number), {
      'number': c.number,
      'documentId': docId,
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (c.number > c.lastNumber) {
      t.set(_counterRef(c.sequence), {
        'lastNumber': c.number,
      }, SetOptions(merge: true));
    }
  }

  /// For editing a saved document's number. Returns null when [newNumber]
  /// is the same as [oldNumber] (nothing to move). Otherwise reads the new
  /// number and throws [DuplicateInvoiceNumberException] if it is taken.
  /// Call before any write in [t]; then pass the result to [renumber].
  Future<InvoiceNumberCheck?> checkRenumber(
    Transaction t,
    InvoiceSequence s, {
    required String? oldNumber,
    required int newNumber,
  }) async {
    if (parse(oldNumber) == newNumber) return null;
    final c = await check(t, s, newNumber);
    if (c.taken) throw DuplicateInvoiceNumberException(c.number);
    return c;
  }

  /// Moves a document to its new number: reserves the new one and frees the
  /// old one (if it was a serial number). Nothing was deleted, so the old
  /// number can be suggested again.
  void renumber(
    Transaction t,
    InvoiceNumberCheck c, {
    required String docId,
    required String? oldNumber,
  }) {
    reserve(t, c, docId: docId);
    final old = parse(oldNumber);
    if (old != null && old != c.number) {
      t.delete(reservationRef(c.sequence, old));
    }
  }

  /// Frees the number of a deleted document: it can be typed in again but is
  /// never suggested. Call only if the document owns the reservation.
  void releaseDeleted(Transaction t, InvoiceSequence s, int number) {
    t.delete(reservationRef(s, number));
    t.set(_deletedMarkerRef(s, number), {
      'number': number,
      'deletedAt': FieldValue.serverTimestamp(),
    });
  }
}
