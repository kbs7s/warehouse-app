// Plain data classes for the warehouse. Everything round-trips through the
// backup JSON format (see toJson/fromJson), which is also what is stored on the iPad.

num _n(Object? v) => v is num ? v : 0;

class Item {
  Item({
    required this.id,
    required this.name,
    required this.unit,
    this.openingQty = 0,
    this.minLevel = 0,
    this.category,
    this.active = true,
    this.note,
    this.salePrice,
    this.openingUnitCost,
    this.openingReserve = 0,
    this.reserveOnly = false,
    this.barcode,
    this.reserveNote,
    List<ExpiryBatch>? expiries,
  }) : expiries = expiries ?? [];

  final String id;
  String name;
  String unit;
  num openingQty;
  num minLevel;
  String? category;
  bool active;
  String? note;
  num? salePrice; // usual selling price, suggested on invoices (IQD)
  num? openingUnitCost; // cost of each unit of opening stock; null = use the first purchase price
  List<ExpiryBatch> expiries; // expiry dates of the stock on hand, entered by hand
  num openingReserve; // part of openingQty that starts in the reserve (emergency) store
  bool reserveOnly; // kept only in the reserve store: hidden from the main store's lists and count
  String? barcode; // the maker's barcode on the box, when it has one (the item code always works too)
  String? reserveNote; // a note about this item in the reserve store (shelf, who may use it...)

  factory Item.fromJson(Map<String, dynamic> j) => Item(
        id: j['id'] as String,
        name: j['name'] as String,
        unit: (j['unit'] as String?) ?? '',
        openingQty: _n(j['openingQty']),
        minLevel: _n(j['minLevel']),
        category: j['category'] as String?,
        active: (j['active'] as bool?) ?? true,
        note: j['note'] as String?,
        salePrice: j['salePrice'] as num?,
        openingUnitCost: j['openingUnitCost'] as num?,
        openingReserve: _n(j['openingReserve']),
        reserveOnly: j['reserveOnly'] == true,
        barcode: j['barcode'] as String?,
        reserveNote: j['reserveNote'] as String?,
        expiries: [for (final e in (j['expiries'] as List? ?? [])) ExpiryBatch.fromJson(e as Map<String, dynamic>)],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'unit': unit,
        'openingQty': openingQty,
        'minLevel': minLevel,
        'category': category,
        'active': active,
        'note': note,
        'salePrice': salePrice,
        'openingUnitCost': openingUnitCost,
        if (openingReserve != 0) 'openingReserve': openingReserve,
        if (reserveOnly) 'reserveOnly': true,
        if (barcode != null) 'barcode': barcode,
        if (reserveNote != null && reserveNote!.isNotEmpty) 'reserveNote': reserveNote,
        if (expiries.isNotEmpty) 'expiries': [for (final e in expiries) e.toJson()],
      };
}

/// Part of an item's stock that expires on one date: how many (if known) and the lot number.
class ExpiryBatch {
  ExpiryBatch({required this.date, this.qty, this.lot, this.reserve = false});
  String date; // yyyy-MM-dd
  num? qty;
  String? lot;
  bool reserve; // these boxes are in the reserve (emergency) store

  factory ExpiryBatch.fromJson(Map<String, dynamic> j) =>
      ExpiryBatch(date: j['date'] as String, qty: j['qty'] as num?, lot: j['lot'] as String?, reserve: j['reserve'] == true);
  Map<String, dynamic> toJson() =>
      {'date': date, if (qty != null) 'qty': qty, if (lot != null) 'lot': lot, if (reserve) 'reserve': true};
}

class Customer {
  Customer({required this.name, this.department, this.phone});
  String name;
  String? department;
  String? phone;

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
      name: j['name'] as String, department: j['department'] as String?, phone: j['phone']?.toString());
  Map<String, dynamic> toJson() => {'name': name, 'department': department, 'phone': phone};
}

class ReceiptLine {
  ReceiptLine({required this.itemId, required this.qty, this.taken});
  String itemId;
  num qty;
  List<ExpiryBatch>? taken; // the expiry batches this line was taken from, soonest first

  factory ReceiptLine.fromJson(Map<String, dynamic> j) => ReceiptLine(
        itemId: j['itemId'] as String,
        qty: _n(j['qty']),
        taken: j['taken'] == null ? null : [for (final b in j['taken'] as List) ExpiryBatch.fromJson(b as Map<String, dynamic>)],
      );
  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        'qty': qty,
        if (taken != null && taken!.isNotEmpty) 'taken': [for (final b in taken!) b.toJson()],
      };
}

/// An issue of items from the store to a hospital department.
class Receipt {
  Receipt({required this.no, this.date, this.department, this.customer, this.note, List<ReceiptLine>? lines, this.fromReserve = false, this.by, this.at, this.review = false})
      : lines = lines ?? [];
  int no;
  String? date; // yyyy-MM-dd
  String? department;
  String? customer;
  String? note;
  List<ReceiptLine> lines;
  bool fromReserve; // an emergency issue taken from the reserve store
  String? by; // who saved it last, when signed in to the shared store
  String? at; // when it was first written; decides who keeps a number two devices both used
  bool review; // written by a team member and waiting for the owner to check it

  factory Receipt.fromJson(Map<String, dynamic> j) => Receipt(
        no: (j['no'] as num).toInt(),
        date: j['date'] as String?,
        department: j['department'] as String?,
        customer: j['customer'] as String?,
        note: j['note'] as String?,
        lines: [for (final l in (j['lines'] as List? ?? [])) ReceiptLine.fromJson(l as Map<String, dynamic>)],
        fromReserve: j['fromReserve'] == true,
        by: j['by'] as String?,
        at: j['at'] as String?,
        review: j['review'] == true,
      );
  Map<String, dynamic> toJson() => {
        'no': no,
        'date': date,
        'department': department,
        'customer': customer,
        'note': note,
        'lines': [for (final l in lines) l.toJson()],
        if (fromReserve) 'fromReserve': true,
        if (by != null) 'by': by,
        if (at != null) 'at': at,
        if (review) 'review': true,
      };
}

/// What a department asks the store for. The store turns it into an issue receipt.
class StoreRequest {
  StoreRequest({required this.no, this.date, this.department, this.note, List<ReceiptLine>? lines, this.status = 'open', this.given, this.receiptNo, this.by, this.at})
      : lines = lines ?? [];
  int no;
  String? date; // yyyy-MM-dd
  String? department;
  String? note;
  List<ReceiptLine> lines; // what was asked for
  String status; // 'open', 'done' or 'rejected'
  List<ReceiptLine>? given; // what the store issued for it
  int? receiptNo; // the issue receipt made from it
  String? by; // who asked
  String? at; // when it was written

  bool get open => status == 'open';

  factory StoreRequest.fromJson(Map<String, dynamic> j) => StoreRequest(
        no: (j['no'] as num).toInt(),
        date: j['date'] as String?,
        department: j['department'] as String?,
        note: j['note'] as String?,
        lines: [for (final l in (j['lines'] as List? ?? [])) ReceiptLine.fromJson(l as Map<String, dynamic>)],
        status: (j['status'] as String?) ?? 'open',
        given: j['given'] == null ? null : [for (final l in j['given'] as List) ReceiptLine.fromJson(l as Map<String, dynamic>)],
        receiptNo: (j['receiptNo'] as num?)?.toInt(),
        by: j['by'] as String?,
        at: j['at'] as String?,
      );
  Map<String, dynamic> toJson() => {
        'no': no,
        'date': date,
        'department': department,
        if (note != null) 'note': note,
        'lines': [for (final l in lines) {'itemId': l.itemId, 'qty': l.qty}],
        'status': status,
        if (given != null) 'given': [for (final l in given!) {'itemId': l.itemId, 'qty': l.qty}],
        if (receiptNo != null) 'receiptNo': receiptNo,
        if (by != null) 'by': by,
        if (at != null) 'at': at,
      };
}

/// Items moved between the main store and the reserve store.
class Transfer {
  Transfer({required this.no, required this.date, required this.itemId, required this.qty, required this.toReserve});
  int no;
  String date;
  String itemId;
  num qty;
  bool toReserve; // false: back from the reserve to the main store

  factory Transfer.fromJson(Map<String, dynamic> j) => Transfer(
      no: (j['no'] as num).toInt(),
      date: j['date'] as String,
      itemId: j['itemId'] as String,
      qty: _n(j['qty']),
      toReserve: j['toReserve'] == true);
  Map<String, dynamic> toJson() => {'no': no, 'date': date, 'itemId': itemId, 'qty': qty, 'toReserve': toReserve};
}

/// A stock count in progress: what was counted so far, item by item.
class StockCount {
  StockCount({required this.started, Map<String, num>? counted, this.items}) : counted = counted ?? {};
  String started;
  Map<String, num> counted;
  List<String>? items; // the items to count, fixed when the count starts (reserve count); null = every item

  factory StockCount.fromJson(Map<String, dynamic> j) => StockCount(
      started: j['started'] as String,
      counted: {for (final e in (j['counted'] as Map? ?? {}).entries) '${e.key}': _n(e.value)},
      items: (j['items'] as List?)?.map((e) => '$e').toList());
  Map<String, dynamic> toJson() => {'started': started, 'counted': counted, if (items != null) 'items': items};
}

class PurchaseLine {
  PurchaseLine({required this.itemId, required this.qty, this.unitPrice, num? total, this.note, this.expiry, this.lot})
      : total = total ?? (unitPrice ?? 0) * qty;
  String itemId;
  num qty;
  num? unitPrice; // IQD
  num total; // IQD
  String? note;
  String? expiry; // yyyy-MM-dd; saving the purchase adds it to the item's expiry dates
  String? lot;

  factory PurchaseLine.fromJson(Map<String, dynamic> j) => PurchaseLine(
        itemId: j['itemId'] as String,
        qty: _n(j['qty']),
        unitPrice: j['unitPrice'] as num?,
        total: _n(j['total']),
        note: j['note'] as String?,
        expiry: j['expiry'] as String?,
        lot: j['lot'] as String?,
      );
  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        'qty': qty,
        'unitPrice': unitPrice,
        'total': total,
        'note': note,
        if (expiry != null) 'expiry': expiry,
        if (lot != null) 'lot': lot,
      };
}

/// Money paid to the supplier against one purchase.
class PurchasePaid {
  PurchasePaid({required this.amount, this.date, this.note});
  num amount;
  String? date;
  String? note;

  factory PurchasePaid.fromJson(Map<String, dynamic> j) =>
      PurchasePaid(amount: _n(j['amount']), date: j['date'] as String?, note: j['note'] as String?);
  Map<String, dynamic> toJson() => {'amount': amount, 'date': date, if (note != null) 'note': note};
}

/// Items bought from a supplier.
class Purchase {
  Purchase({required this.no, this.date, this.supplier, this.note, this.ref, List<PurchaseLine>? lines, this.paidLog, this.by, this.toReserve = false})
      : lines = lines ?? [];
  int no;
  String? date;
  String? supplier;
  String? note;
  String? ref; // the supplier's own invoice number
  List<PurchaseLine> lines;
  String? by; // who saved it last, when signed in to the shared store
  bool toReserve; // what was bought goes straight into the reserve (emergency) store

  /// Payments made on this purchase. Null for older purchases whose payment was never recorded:
  /// those count as neither paid nor owed.
  List<PurchasePaid>? paidLog;

  num get total => lines.fold<num>(0, (s, l) => s + l.total);
  bool get tracked => paidLog != null;
  num get paid => (paidLog ?? const []).fold<num>(0, (s, p) => s + p.amount);
  num get owed => tracked && total > paid ? total - paid : 0;
  bool get settled => tracked && owed <= 0;

  factory Purchase.fromJson(Map<String, dynamic> j) => Purchase(
        no: (j['no'] as num).toInt(),
        date: j['date'] as String?,
        supplier: j['supplier'] as String?,
        note: j['note'] as String?,
        ref: j['ref'] as String?,
        lines: [for (final l in (j['lines'] as List? ?? [])) PurchaseLine.fromJson(l as Map<String, dynamic>)],
        paidLog: j['paidLog'] == null
            ? null
            : [for (final p in j['paidLog'] as List) PurchasePaid.fromJson(p as Map<String, dynamic>)],
        by: j['by'] as String?,
        toReserve: j['toReserve'] == true,
      );
  Map<String, dynamic> toJson() => {
        'no': no,
        'date': date,
        'supplier': supplier,
        'note': note,
        if (ref != null) 'ref': ref,
        'lines': [for (final l in lines) l.toJson()],
        if (paidLog != null) 'paidLog': [for (final p in paidLog!) p.toJson()],
        if (by != null) 'by': by,
        if (toReserve) 'toReserve': true,
      };
}

enum StockStatus { inStock, low, out }

class StockInfo {
  StockInfo(this.item, this.bought, this.issued, [this.sold = 0, this.reserve = 0]);
  final Item item;
  final num bought;
  final num issued; // given to departments (internal use), from either store
  final num sold; // on client invoices
  final num reserve; // kept in the reserve store

  /// Both stores together. (The item's opening quantity already includes its opening reserve.)
  num get total => item.openingQty + bought - issued - sold;

  /// In the main store.
  num get qty => total - reserve;

  // Same rule as the Excel ALL sheet: above minimum is in stock, 0 or less is out.
  StockStatus get status => qty <= 0
      ? StockStatus.out
      : qty > item.minLevel
          ? StockStatus.inStock
          : StockStatus.low;
}

/// A supplier invoice and how much of it has been paid (sheet تسديد).
class Payment {
  Payment({required this.no, this.supplier, this.date, this.amount = 0, this.paid = 0, this.details, this.carriedFrom});
  int no;
  String? supplier;
  String? date;
  num amount;
  num paid;
  String? details;
  /// Set on an unpaid purchase carried over when its month was closed: the start of that month.
  /// These still count as owed to the supplier and are settled by "Record payment".
  String? carriedFrom;

  num get remaining => amount - paid;
  bool get settled => remaining <= 0;

  factory Payment.fromJson(Map<String, dynamic> j) => Payment(
        no: (j['no'] as num).toInt(),
        supplier: j['supplier'] as String?,
        date: j['date'] as String?,
        amount: _n(j['amount']),
        paid: _n(j['paid']),
        details: j['details'] as String?,
        carriedFrom: j['carriedFrom'] as String?,
      );
  Map<String, dynamic> toJson() => {
        'no': no,
        'supplier': supplier,
        'date': date,
        'amount': amount,
        'paid': paid,
        'details': details,
        if (carriedFrom != null) 'carriedFrom': carriedFrom,
      };
}

/// Durable surgery tools (sheet Store). Each use is recorded as a date.
/// One purchase or issue of a surgery tool.
class EquipmentMove {
  EquipmentMove({required this.date, required this.qty, required this.kind, this.party});
  String date;
  num qty;
  String kind; // 'buy' or 'issue'
  String? party; // supplier for a purchase, department for an issue

  bool get isBuy => kind == 'buy';

  factory EquipmentMove.fromJson(Map<String, dynamic> j) => EquipmentMove(
      date: j['date'] as String, qty: _n(j['qty']), kind: j['kind'] as String, party: j['party'] as String?);
  Map<String, dynamic> toJson() => {'date': date, 'qty': qty, 'kind': kind, if (party != null) 'party': party};
}

class Equipment {
  Equipment({required this.name, this.dateReceived, this.startQty = 0, this.boughtQty = 0, List<String>? usageDates, List<EquipmentMove>? moves})
      : usageDates = usageDates ?? [],
        moves = moves ?? [];
  String name;
  String? dateReceived;
  num startQty;
  num boughtQty; // bought before purchases were recorded one by one
  List<String> usageDates; // uses recorded before issues were recorded (one each)
  List<EquipmentMove> moves;

  num get bought => boughtQty + moves.where((m) => m.isBuy).fold<num>(0, (s, m) => s + m.qty);
  num get issued => usageDates.length + moves.where((m) => !m.isBuy).fold<num>(0, (s, m) => s + m.qty);
  num get nowQty => startQty + bought - issued;

  factory Equipment.fromJson(Map<String, dynamic> j) => Equipment(
        name: j['name'] as String,
        dateReceived: j['dateReceived'] as String?,
        startQty: _n(j['startQty']),
        boughtQty: _n(j['boughtQty']),
        usageDates: [for (final d in (j['usageDates'] as List? ?? [])) d as String],
        moves: [for (final m in (j['moves'] as List? ?? [])) EquipmentMove.fromJson(m as Map<String, dynamic>)],
      );
  Map<String, dynamic> toJson() => {
        'name': name,
        'dateReceived': dateReceived,
        'startQty': startQty,
        'boughtQty': boughtQty,
        'usageDates': usageDates,
        if (moves.isNotEmpty) 'moves': [for (final m in moves) m.toJson()],
      };
}

/// Monthly issued/stock figures typed into the Excel Year sheet (before the app existed).
class HistoryRow {
  HistoryRow({this.itemId, required this.itemName, this.unit, required this.month, this.issued = 0, this.stock = 0});
  final String? itemId;
  final String itemName;
  final String? unit;
  final String month; // yyyy-MM
  final num issued;
  final num stock;

  factory HistoryRow.fromJson(Map<String, dynamic> j) => HistoryRow(
        itemId: j['itemId'] as String?,
        itemName: j['itemName'] as String,
        unit: j['unit'] as String?,
        month: j['month'] as String,
        issued: _n(j['issued']),
        stock: _n(j['stock']),
      );
  Map<String, dynamic> toJson() =>
      {'itemId': itemId, 'itemName': itemName, 'unit': unit, 'month': month, 'issued': issued, 'stock': stock};
}

/// Someone you bill.
class Client {
  Client({required this.id, required this.name, this.phone, this.email, this.address, this.note});
  final String id;
  String name;
  String? phone;
  String? email;
  String? address;
  String? note;

  factory Client.fromJson(Map<String, dynamic> j) => Client(
        id: j['id'] as String,
        name: j['name'] as String,
        phone: j['phone'] as String?,
        email: j['email'] as String?,
        address: j['address'] as String?,
        note: j['note'] as String?,
      );
  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'phone': phone, 'email': email, 'address': address, 'note': note};
}

/// One line on an invoice: a stock item (itemId set, reduces stock) or a service (description only).
class InvoiceLine {
  InvoiceLine({this.itemId, this.description, required this.qty, required this.unitPrice});
  String? itemId;
  String? description;
  num qty;
  num unitPrice; // IQD

  num get total => qty * unitPrice;

  factory InvoiceLine.fromJson(Map<String, dynamic> j) => InvoiceLine(
        itemId: j['itemId'] as String?,
        description: j['description'] as String?,
        qty: _n(j['qty']),
        unitPrice: _n(j['unitPrice']),
      );
  Map<String, dynamic> toJson() => {'itemId': itemId, 'description': description, 'qty': qty, 'unitPrice': unitPrice};
}

/// Money received against an invoice.
class InvoicePayment {
  InvoicePayment({required this.date, required this.amount, this.method, this.note});
  String date;
  num amount;
  String? method; // cash, bank, ...
  String? note;

  factory InvoicePayment.fromJson(Map<String, dynamic> j) => InvoicePayment(
      date: j['date'] as String, amount: _n(j['amount']), method: j['method'] as String?, note: j['note'] as String?);
  Map<String, dynamic> toJson() => {'date': date, 'amount': amount, 'method': method, 'note': note};
}

enum InvoiceStatus { paid, partlyPaid, unpaid, overdue }

/// A bill sent to a client.
class Invoice {
  Invoice({
    required this.no,
    required this.date,
    this.dueDate,
    this.clientId,
    this.discount = 0,
    this.note,
    List<InvoiceLine>? lines,
    List<InvoicePayment>? payments,
  })  : lines = lines ?? [],
        payments = payments ?? [];
  int no;
  String date;
  String? dueDate;
  String? clientId;
  num discount; // IQD off the whole invoice
  String? note;
  List<InvoiceLine> lines;
  List<InvoicePayment> payments;

  num get subtotal => lines.fold<num>(0, (s, l) => s + l.total);
  num get total => subtotal - discount;
  num get paid => payments.fold<num>(0, (s, p) => s + p.amount);
  num get balance => total - paid;

  InvoiceStatus status(String today) {
    if (balance <= 0) return InvoiceStatus.paid;
    if (dueDate != null && dueDate!.compareTo(today) < 0) return InvoiceStatus.overdue;
    return paid > 0 ? InvoiceStatus.partlyPaid : InvoiceStatus.unpaid;
  }

  factory Invoice.fromJson(Map<String, dynamic> j) => Invoice(
        no: (j['no'] as num).toInt(),
        date: j['date'] as String,
        dueDate: j['dueDate'] as String?,
        clientId: j['clientId'] as String?,
        discount: _n(j['discount']),
        note: j['note'] as String?,
        lines: [for (final l in (j['lines'] as List? ?? [])) InvoiceLine.fromJson(l as Map<String, dynamic>)],
        payments: [for (final p in (j['payments'] as List? ?? [])) InvoicePayment.fromJson(p as Map<String, dynamic>)],
      );
  Map<String, dynamic> toJson() => {
        'no': no,
        'date': date,
        'dueDate': dueDate,
        'clientId': clientId,
        'discount': discount,
        'note': note,
        'lines': [for (final l in lines) l.toJson()],
        'payments': [for (final p in payments) p.toJson()],
      };
}

/// Money spent that is not stock: rent, salaries, transport, electricity...
class Expense {
  Expense({required this.id, required this.date, required this.category, required this.amount, this.note});
  final String id;
  String date;
  String category;
  num amount; // IQD
  String? note;

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
      id: j['id'] as String,
      date: j['date'] as String,
      category: j['category'] as String,
      amount: _n(j['amount']),
      note: j['note'] as String?);
  Map<String, dynamic> toJson() => {'id': id, 'date': date, 'category': category, 'amount': amount, 'note': note};
}
