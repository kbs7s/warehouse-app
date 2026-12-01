import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sembast/sembast.dart';

import 'ledger.dart';
import 'models.dart';
import 'month.dart';
import 'sync.dart';

/// Holds all warehouse data in memory and saves it to the device after every change.
///
/// The whole data set is small (a few hundred items and receipts), so it is stored as
/// one JSON document in the browser's IndexedDB via sembast. That document has the same
/// shape as a backup file, so backup and restore are just export and import of it.
class WarehouseStore extends ChangeNotifier {
  WarehouseStore(this._db);

  final Database? _db;
  static final _record = StoreRef<String, String>.main().record('warehouse');
  // Device-only settings (the interface language). Kept apart so they never go into backup files.
  static final _deviceRecord = StoreRef<String, String>.main().record('device');

  List<Item> items = [];
  List<String> departments = [];
  List<Customer> customers = [];
  List<String> suppliers = [];
  List<Receipt> receipts = [];
  List<StoreRequest> requests = []; // what departments asked for
  List<Transfer> transfers = []; // between the main and reserve stores
  StockCount? stockCount; // a count in progress
  StockCount? reserveCount; // a count of the reserve store in progress
  List<Purchase> purchases = [];
  List<HistoryRow> history = []; // Excel Year sheet, read-only
  List<Equipment> equipment = [];
  List<Payment> payments = []; // supplier bills
  List<Client> clients = [];
  List<Invoice> invoices = [];
  List<Expense> expenses = [];
  List<MonthClose> monthCloses = []; // saved month ends, oldest first
  int expiryWarnDays = 90; // alert this many days before an expiry date
  String? monthStart; // start of the open month when set by hand (see openMonthStart)
  String companyName = '';
  String? source;
  String? lastBackupAt; // when a backup file was last exported
  String lang = 'en'; // interface language on this device: 'en' or 'ar'
  String themeMode = 'system'; // 'system', 'light' or 'dark'
  int accent = 0; // index into accentChoices
  double textSize = 1.0; // text scale on this device
  String? backupSnooze; // the backup reminder is hidden until after this date

  /// Days since the last backup export (null: never), and whether the weekly reminder should show.
  int? get daysSinceBackup {
    final last = lastBackupAt == null ? null : DateTime.tryParse(lastBackupAt!);
    return last == null ? null : DateTime.now().difference(last).inDays;
  }

  bool get backupDue {
    final d = daysSinceBackup;
    if (d != null && d < 7) return false;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return backupSnooze == null || backupSnooze!.compareTo(today) < 0;
  }

  Future<void> snoozeBackup() async {
    backupSnooze = DateTime.now().toIso8601String().substring(0, 10);
    await _saveDevice();
  }

  Map<String, StockInfo> _stock = {};
  Ledger ledger = Ledger.build(items: [], purchases: [], receipts: [], invoices: []);

  /// True once data has been loaded from a file or the user chose to start empty.
  bool started = false;

  /// Called after every saved change (the online sync uses it to send the change).
  VoidCallback? onLocalSave;

  /// Online sharing for this device; set by CloudSync.
  CloudSync? cloud;

  /// Loads the data saved on this device, if any. The Excel data is not bundled with the app
  /// (it contains staff names and phone numbers); it is loaded once from a file instead.
  ///
  /// [legacy] is the first version's database. When this device has nothing saved yet, its data
  /// is copied in once; the old database itself is left as it was.
  Future<void> load({Database? legacy}) async {
    final saved = _db == null ? null : await _record.get(_db);
    if (saved != null) {
      applyJson(jsonDecode(saved) as Map<String, dynamic>, save: false);
    } else if (legacy != null) {
      final old = await _record.get(legacy);
      if (old != null) applyJson(jsonDecode(old) as Map<String, dynamic>);
    }
    final device = _db == null ? null : await _deviceRecord.get(_db);
    if (device != null) {
      final j = jsonDecode(device) as Map<String, dynamic>;
      lang = (j['lang'] as String?) ?? 'en';
      themeMode = (j['themeMode'] as String?) ?? 'system';
      accent = (j['accent'] as num?)?.toInt() ?? 0;
      textSize = (j['textSize'] as num?)?.toDouble() ?? 1.0;
      backupSnooze = j['backupSnooze'] as String?;
    }
  }

  Future<void> setLang(String code) async {
    lang = code;
    await _saveDevice();
  }

  Future<void> setLook({String? mode, int? accentIndex, double? size}) async {
    themeMode = mode ?? themeMode;
    accent = accentIndex ?? accent;
    textSize = size ?? textSize;
    await _saveDevice();
  }

  Future<void> _saveDevice() async {
    if (_db != null) {
      await _deviceRecord.put(
          _db, jsonEncode({
            'lang': lang,
            'themeMode': themeMode,
            'accent': accent,
            'textSize': textSize,
            if (backupSnooze != null) 'backupSnooze': backupSnooze,
          }));
    }
    notifyListeners();
  }

  /// Redraws screens that depend on the online sign-in.
  void refresh() => notifyListeners();

  void startEmpty() => applyJson({'format': 'warehouse-backup', 'version': 1, 'source': 'Started empty'});

  /// Deletes everything on this device and goes back to the welcome screen.
  Future<void> eraseAll() async {
    if (_db != null) {
      await _record.delete(_db);
      await _deviceRecord.delete(_db);
    }
    items = [];
    departments = [];
    customers = [];
    suppliers = [];
    receipts = [];
    requests = [];
    transfers = [];
    stockCount = null;
    reserveCount = null;
    purchases = [];
    history = [];
    equipment = [];
    payments = [];
    clients = [];
    invoices = [];
    expenses = [];
    monthCloses = [];
    monthStart = null;
    expiryWarnDays = 90;
    companyName = '';
    source = null;
    lastBackupAt = null;
    started = false;
    _stock = {};
    notifyListeners();
  }

  void applyJson(Map<String, dynamic> j, {bool save = true}) {
    if (j['format'] != 'warehouse-backup') {
      throw const FormatException('This is not a warehouse backup file.');
    }
    List<Map<String, dynamic>> list(String k) => [for (final e in (j[k] as List? ?? [])) e as Map<String, dynamic>];
    items = list('items').map(Item.fromJson).toList();
    departments = [for (final d in (j['departments'] as List? ?? [])) d as String];
    customers = list('customers').map(Customer.fromJson).toList();
    suppliers = [for (final s in (j['suppliers'] as List? ?? [])) s as String];
    receipts = list('receipts').map(Receipt.fromJson).toList();
    requests = list('requests').map(StoreRequest.fromJson).toList();
    transfers = list('transfers').map(Transfer.fromJson).toList();
    stockCount = j['stockCount'] == null ? null : StockCount.fromJson((j['stockCount'] as Map).cast<String, dynamic>());
    reserveCount = j['reserveCount'] == null ? null : StockCount.fromJson((j['reserveCount'] as Map).cast<String, dynamic>());
    purchases = list('purchases').map(Purchase.fromJson).toList();
    history = list('history').map(HistoryRow.fromJson).toList();
    equipment = list('equipment').map(Equipment.fromJson).toList();
    payments = list('payments').map(Payment.fromJson).toList();
    clients = list('clients').map(Client.fromJson).toList();
    invoices = list('invoices').map(Invoice.fromJson).toList();
    expenses = list('expenses').map(Expense.fromJson).toList();
    monthCloses = list('monthCloses').map(MonthClose.fromJson).toList();
    monthStart = j['monthStart'] as String?;
    expiryWarnDays = (j['expiryWarnDays'] as num?)?.toInt() ?? 90;
    companyName = (j['companyName'] as String?) ?? '';
    source = j['source'] as String?;
    lastBackupAt = j['lastBackupAt'] as String?;
    started = true;
    _changed(save: save);
  }

  Map<String, dynamic> toJson() => {
        'format': 'warehouse-backup',
        'version': 2,
        'companyName': companyName,
        'source': source,
        'lastBackupAt': lastBackupAt,
        'savedAt': DateTime.now().toIso8601String(),
        'items': [for (final i in items) i.toJson()],
        'departments': departments,
        'customers': [for (final c in customers) c.toJson()],
        'suppliers': suppliers,
        'receipts': [for (final r in receipts) r.toJson()],
        'requests': [for (final r in requests) r.toJson()],
        'transfers': [for (final t in transfers) t.toJson()],
        if (stockCount != null) 'stockCount': stockCount!.toJson(),
        if (reserveCount != null) 'reserveCount': reserveCount!.toJson(),
        'purchases': [for (final p in purchases) p.toJson()],
        'history': [for (final h in history) h.toJson()],
        'equipment': [for (final e in equipment) e.toJson()],
        'payments': [for (final p in payments) p.toJson()],
        'clients': [for (final c in clients) c.toJson()],
        'invoices': [for (final i in invoices) i.toJson()],
        'expenses': [for (final e in expenses) e.toJson()],
        'monthCloses': [for (final m in monthCloses) m.toJson()],
        'monthStart': monthStart,
        'expiryWarnDays': expiryWarnDays,
      };

  void _changed({bool save = true}) {
    final bought = <String, num>{};
    final issued = <String, num>{};
    final live = liveInvoices;
    for (final p in purchases) {
      for (final l in p.lines) {
        bought[l.itemId] = (bought[l.itemId] ?? 0) + l.qty;
      }
    }
    for (final r in receipts) {
      for (final l in r.lines) {
        issued[l.itemId] = (issued[l.itemId] ?? 0) + l.qty;
      }
    }
    final sold = <String, num>{};
    for (final inv in live) {
      for (final l in inv.lines) {
        if (l.itemId != null) sold[l.itemId!] = (sold[l.itemId!] ?? 0) + l.qty;
      }
    }
    final reserve = <String, num>{for (final i in items) if (i.openingReserve != 0) i.id: i.openingReserve};
    for (final p in purchases) {
      if (!p.toReserve) continue;
      for (final l in p.lines) {
        reserve[l.itemId] = (reserve[l.itemId] ?? 0) + l.qty;
      }
    }
    for (final t in transfers) {
      reserve[t.itemId] = (reserve[t.itemId] ?? 0) + (t.toReserve ? t.qty : -t.qty);
    }
    for (final r in receipts) {
      if (!r.fromReserve) continue;
      for (final l in r.lines) {
        reserve[l.itemId] = (reserve[l.itemId] ?? 0) - l.qty;
      }
    }
    _stock = {
      for (final i in items) i.id: StockInfo(i, bought[i.id] ?? 0, issued[i.id] ?? 0, sold[i.id] ?? 0, reserve[i.id] ?? 0)
    };
    ledger = Ledger.build(items: items, purchases: purchases, receipts: receipts, invoices: live);
    if (save && _db != null) _record.put(_db, jsonEncode(toJson()));
    notifyListeners();
    if (save) onLocalSave?.call();
  }

  /// Adds an expiry date to an item, or replaces [replacing] with it; null [batch] removes [replacing].
  void saveExpiry(String itemId, ExpiryBatch? batch, {ExpiryBatch? replacing}) {
    final it = item(itemId);
    if (it == null) return;
    if (replacing != null) it.expiries.remove(replacing);
    if (batch != null) it.expiries.add(batch);
    it.expiries.sort((a, b) => a.date.compareTo(b.date));
    _changed();
  }

  void setExpiryWarnDays(int days) {
    expiryWarnDays = days;
    _changed();
  }

  void setMonthBook(List<MonthClose> closes, String? start) {
    monthCloses = closes;
    monthStart = start;
    _changed();
  }

  /// Last day of the latest month closed with a fresh start: records up to it are counted in the
  /// items' opening stock. Null when no month was closed that way.
  String? get stockCutoff {
    for (final m in monthCloses.reversed) {
      if (m.fresh) return m.to;
    }
    return null;
  }

  /// Client invoices that still change stock: those after the last fresh-start close.
  List<Invoice> get liveInvoices {
    final cut = stockCutoff;
    if (cut == null) return invoices;
    return [for (final i in invoices) if (i.date.compareTo(cut) > 0) i];
  }

  /// Issues of the open month plus those kept with closed months, oldest month first.
  List<Receipt> get allReceipts => [for (final m in monthCloses) ...m.issueList, ...receipts];
  List<Purchase> get allPurchases => [for (final m in monthCloses) ...m.purchaseList, ...purchases];
  List<Transfer> get allTransfers => [for (final m in monthCloses) ...m.transferList, ...transfers];

  /// Saves [c] as closed and starts the new month from the stock it ended with (see closeMonth).
  void startFreshMonth(MonthClose c, {required Map<String, num> closing, required Map<String, num> reserve}) {
    for (final i in items) {
      final q = closing[i.id];
      if (q == null) continue;
      final value = ledger.itemValue(i.id);
      if (q > 0 && value > 0) i.openingUnitCost = value / q;
      i.openingQty = q;
      i.openingReserve = reserve[i.id] ?? 0;
    }
    for (final p in c.purchaseList) {
      if (p.owed <= 0) continue;
      payments.add(Payment(
        no: nextPaymentNo,
        supplier: p.supplier,
        date: p.date,
        amount: p.total,
        paid: p.paid,
        details: 'Purchase #${p.no}${p.ref == null || p.ref!.isEmpty ? '' : ' (${p.ref})'} · ${c.from.substring(0, 7)}',
        carriedFrom: c.from,
      ));
    }
    final r = c.issueList.toSet(), p = c.purchaseList.toSet(), t = c.transferList.toSet();
    receipts.removeWhere(r.contains);
    purchases.removeWhere(p.contains);
    transfers.removeWhere(t.contains);
    monthCloses = [...monthCloses, c];
    monthStart = null;
    _changed();
  }

  /// Puts a fresh-start month back: its records return to the open lists and the items get back
  /// the opening stock they had before it was closed.
  void undoFreshMonth(MonthClose c) {
    receipts = [...c.issueList, ...receipts]..sort((a, b) => a.no.compareTo(b.no));
    purchases = [...c.purchaseList, ...purchases]..sort((a, b) => a.no.compareTo(b.no));
    transfers = [...c.transferList, ...transfers]..sort((a, b) => a.no.compareTo(b.no));
    payments.removeWhere((b) => b.carriedFrom == c.from);
    for (final i in items) {
      final b = c.before[i.id];
      if (b == null) continue;
      i.openingQty = b[0] ?? 0;
      i.openingReserve = b.length > 1 ? (b[1] ?? 0) : 0;
      i.openingUnitCost = b.length > 2 ? b[2] : null;
    }
    monthCloses = monthCloses.where((m) => !identical(m, c)).toList();
    monthStart = c.from;
    _changed();
  }

  // ---------- Queries ----------

  Item? item(String id) => items.where((i) => i.id == id).firstOrNull;
  StockInfo stock(String itemId) => _stock[itemId] ?? StockInfo(item(itemId) ?? Item(id: itemId, name: itemId, unit: ''), 0, 0);
  /// Active items of the main store (items kept only in the reserve are left out).
  List<StockInfo> get stockList => [for (final i in items) if (i.active && !i.reserveOnly) _stock[i.id]!];

  /// Active items of the reserve store: those with stock in it and those kept only there.
  List<StockInfo> get reserveStockList =>
      [for (final i in items) if (i.active && (i.reserveOnly || _stock[i.id]!.reserve != 0)) _stock[i.id]!];

  /// Every active item, in either store.
  List<StockInfo> get allStockList => [for (final i in items) if (i.active) _stock[i.id]!];
  List<Item> get activeItems => [for (final i in items) if (i.active) i];

  /// Every purchase and issue of one item, newest first.
  List<({String? date, String kind, String party, int no, num qty})> movements(String itemId) {
    final out = <({String? date, String kind, String party, int no, num qty})>[
      for (final p in allPurchases)
        for (final l in p.lines)
          if (l.itemId == itemId) (date: p.date, kind: 'Purchase', party: p.supplier ?? '', no: p.no, qty: l.qty),
      for (final r in allReceipts)
        for (final l in r.lines)
          if (l.itemId == itemId)
            (date: r.date, kind: 'Issue', party: r.department ?? '', no: r.no, qty: -l.qty),
      for (final inv in invoices)
        for (final l in inv.lines)
          if (l.itemId == itemId)
            (date: inv.date, kind: 'Invoice', party: client(inv.clientId)?.name ?? '', no: inv.no, qty: -l.qty),
    ];
    out.sort((a, b) => (b.date ?? '').compareTo(a.date ?? ''));
    return out;
  }

  int get nextReceiptNo => receipts.fold<int>(0, (m, r) => r.no > m ? r.no : m) + 1;
  int get nextPurchaseNo => purchases.fold<int>(0, (m, p) => p.no > m ? p.no : m) + 1;

  /// Next item code in the Excel style (P001, P003, ... stepping by 2).
  String get nextItemId {
    var max = 0;
    for (final i in items) {
      final m = RegExp(r'^P(\d+)$').firstMatch(i.id);
      if (m != null) max = int.parse(m.group(1)!) > max ? int.parse(m.group(1)!) : max;
    }
    return 'P${(max + 2).toString().padLeft(3, '0')}';
  }

  /// The item a scanned code belongs to: its maker's barcode, or its own code (printed on our labels).
  Item? itemByCode(String code) {
    final c = code.trim().toLowerCase();
    if (c.isEmpty) return null;
    return items.where((i) => (i.barcode ?? '').trim().toLowerCase() == c).firstOrNull ??
        items.where((i) => i.id.toLowerCase() == c).firstOrNull;
  }

  bool nameTaken(String name, {String? exceptId}) =>
      items.any((i) => i.id != exceptId && i.name.trim() == name.trim());

  // ---------- Changes ----------

  void markBackedUp() {
    lastBackupAt = DateTime.now().toIso8601String();
    _changed();
  }

  void saveItem(Item item) {
    final idx = items.indexWhere((i) => i.id == item.id);
    idx < 0 ? items.add(item) : items[idx] = item;
    _changed();
  }

  // ---------- Department requests ----------

  int get nextRequestNo => requests.fold<int>(0, (m, r) => r.no > m ? r.no : m) + 1;

  /// Requests the store has not answered yet, oldest first.
  List<StoreRequest> get openRequests => [for (final r in requests) if (r.open) r];

  void saveRequest(StoreRequest r) {
    r.by = cloud?.who ?? r.by;
    r.at ??= DateTime.now().toUtc().toIso8601String();
    requests.removeWhere((x) => x.no == r.no);
    requests.add(r);
    requests.sort((a, b) => a.no.compareTo(b.no));
    _changed();
  }

  void deleteRequest(int no) {
    requests.removeWhere((r) => r.no == no);
    _changed();
  }

  /// Marks a request answered: issued with [receipt], or turned down when there is none.
  void closeRequest(int no, {Receipt? receipt}) {
    for (final r in requests.where((r) => r.no == no)) {
      r.status = receipt == null ? 'rejected' : 'done';
      r.receiptNo = receipt?.no;
      r.given = receipt == null ? null : [for (final l in receipt.lines) ReceiptLine(itemId: l.itemId, qty: l.qty)];
    }
    _changed();
  }

  /// Issues written by team members that the owner has not checked yet, newest first.
  List<Receipt> get toReview => [for (final r in receipts.reversed) if (r.review) r];

  /// The owner has checked a team member's issue.
  void approveReceipt(int no) {
    for (final r in receipts.where((r) => r.no == no)) {
      r.review = false;
    }
    _changed();
  }

  /// The batch an issue of this item is taken from first: the soonest expiry date with stock left.
  /// Only batches of the store the issue is taken from count ([reserve] for an emergency issue).
  ExpiryBatch? nextBatch(String itemId, {bool reserve = false}) {
    final it = item(itemId);
    return it?.expiries.where((b) => b.qty != null && b.qty! > 0 && inReserve(it, b) == reserve).firstOrNull;
  }

  /// Whether a batch is in the reserve store: marked so, or its item is kept only there.
  bool inReserve(Item it, ExpiryBatch b) => b.reserve || it.reserveOnly;

  /// Saves the note shown with an item on the reserve store page.
  void setReserveNote(String itemId, String? note) {
    final it = item(itemId);
    if (it == null) return;
    final n = note?.trim();
    it.reserveNote = (n == null || n.isEmpty) ? null : n;
    _changed();
  }

  /// Oldest expiry first: lowers the item's batches by what an issue takes (or gives it back),
  /// and notes on each line which batches it came from.
  void _issueExpiries(Receipt r, {required bool take}) {
    for (final l in r.lines) {
      final it = item(l.itemId);
      if (it == null) continue;
      if (take) {
        var left = l.qty;
        final taken = <ExpiryBatch>[];
        for (final b in [...it.expiries]) {
          if (left <= 0) break;
          if (b.qty == null || b.qty! <= 0 || inReserve(it, b) != r.fromReserve) continue;
          final q = b.qty! < left ? b.qty! : left;
          b.qty = b.qty! - q;
          left -= q;
          taken.add(ExpiryBatch(date: b.date, qty: q, lot: b.lot, reserve: b.reserve));
          if (b.qty == 0) it.expiries.remove(b);
        }
        l.taken = taken.isEmpty ? null : taken;
      } else {
        for (final t in l.taken ?? const <ExpiryBatch>[]) {
          final b = it.expiries.where((b) => b.date == t.date && b.lot == t.lot && b.reserve == t.reserve && b.qty != null).firstOrNull;
          if (b != null) {
            b.qty = b.qty! + (t.qty ?? 0);
          } else {
            it.expiries.add(ExpiryBatch(date: t.date, qty: t.qty, lot: t.lot, reserve: t.reserve));
            it.expiries.sort((a, b) => a.date.compareTo(b.date));
          }
        }
        l.taken = null;
      }
    }
  }

  void saveReceipt(Receipt r, {int? replacingNo}) {
    r.by = cloud?.who ?? r.by;
    final old = receipts.where((x) => x.no == (replacingNo ?? r.no)).firstOrNull;
    r.at = old?.at ?? r.at ?? DateTime.now().toUtc().toIso8601String();
    r.review = cloud?.isStaff ?? false; // the owner saving it is the check
    if (old != null) _issueExpiries(old, take: false);
    _issueExpiries(r, take: true);
    receipts.removeWhere((x) => x.no == (replacingNo ?? r.no));
    receipts.add(r);
    receipts.sort((a, b) => a.no.compareTo(b.no));
    _remember(department: r.department, customer: r.customer);
    _changed();
  }

  int get nextTransferNo => transfers.fold<int>(0, (m, t) => t.no > m ? t.no : m) + 1;

  /// Moves [qty] of an item to the reserve store, or back to the main store.
  void transfer(String itemId, num qty, {required bool toReserve, required String date}) {
    transfers.add(Transfer(no: nextTransferNo, date: date, itemId: itemId, qty: qty, toReserve: toReserve));
    _moveBatches(itemId, qty, toReserve: toReserve);
    _changed();
  }

  /// The expiry dates follow the boxes moved: to the reserve go the latest dates (the main store
  /// keeps the soonest, to use first); back to the main store come the soonest.
  void _moveBatches(String itemId, num qty, {required bool toReserve}) {
    final it = item(itemId);
    if (it == null || it.reserveOnly) return;
    final from = [for (final b in it.expiries) if (b.reserve != toReserve && b.qty != null && b.qty! > 0) b];
    var left = qty;
    for (final b in toReserve ? from.reversed : from) {
      if (left <= 0) break;
      final q = b.qty! < left ? b.qty! : left;
      left -= q;
      if (q == b.qty) {
        b.reserve = toReserve;
      } else {
        b.qty = b.qty! - q;
        it.expiries.add(ExpiryBatch(date: b.date, qty: q, lot: b.lot, reserve: toReserve));
      }
    }
    // One line per date, lot and store.
    final merged = <String, ExpiryBatch>{};
    for (final b in it.expiries) {
      final k = '${b.date}|${b.lot}|${b.reserve}|${b.qty == null}';
      final m = merged[k];
      if (m == null || b.qty == null) {
        merged[k] ??= b;
      } else {
        m.qty = m.qty! + b.qty!;
      }
    }
    it.expiries = merged.values.toList()..sort((a, b) => a.date.compareTo(b.date));
  }

  void deleteTransfer(int no) {
    transfers.removeWhere((t) => t.no == no);
    _changed();
  }

  /// Ends the stock count. Each item counted short is recorded as issued to the department in [deptFor];
  /// items counted over are added back as a "Stock count" purchase. Returns the receipts made.
  /// With [reserve] it ends the reserve store's count: the shortfall becomes emergency issues from the
  /// reserve, and extras are added as a purchase moved straight into the reserve.
  List<Receipt> finishStockCount(Map<String, String> deptFor, {required String date, String label = 'Stock count', bool reserve = false}) {
    final c = countOf(reserve: reserve);
    if (c == null) return [];
    final byDept = <String, List<ReceiptLine>>{};
    final extra = <PurchaseLine>[];
    for (final e in c.counted.entries) {
      final st = stock(e.key);
      final diff = (reserve ? st.reserve : st.qty) - e.value;
      if (diff > 0) {
        final d = deptFor[e.key];
        if (d == null) continue;
        (byDept[d] ??= []).add(ReceiptLine(itemId: e.key, qty: diff));
      } else if (diff < 0) {
        extra.add(PurchaseLine(itemId: e.key, qty: -diff, total: 0));
      }
    }
    final made = <Receipt>[];
    for (final e in byDept.entries) {
      final r = Receipt(no: nextReceiptNo, date: date, department: e.key, note: label, lines: e.value, fromReserve: reserve);
      receipts.add(r);
      made.add(r);
    }
    if (extra.isNotEmpty) purchases.add(Purchase(no: nextPurchaseNo, date: date, supplier: label, note: label, lines: extra));
    if (reserve) {
      for (final l in extra) {
        transfers.add(Transfer(no: nextTransferNo, date: date, itemId: l.itemId, qty: l.qty, toReserve: true));
      }
      reserveCount = null;
    } else {
      stockCount = null;
    }
    _changed();
    return made;
  }

  StockCount? countOf({bool reserve = false}) => reserve ? reserveCount : stockCount;

  void setStockCount(StockCount? c, {bool reserve = false}) {
    reserve ? reserveCount = c : stockCount = c;
    _changed();
  }

  void deleteReceipt(int no) {
    for (final r in receipts.where((r) => r.no == no)) {
      _issueExpiries(r, take: false);
    }
    receipts.removeWhere((r) => r.no == no);
    _changed();
  }

  void savePurchase(Purchase p, {int? replacingNo}) {
    p.by = cloud?.who ?? p.by;
    final old = purchases.where((x) => x.no == (replacingNo ?? p.no)).firstOrNull;
    if (old != null) _purchaseExpiries(old, add: false);
    _purchaseExpiries(p, add: true);
    purchases.removeWhere((x) => x.no == (replacingNo ?? p.no));
    purchases.add(p);
    purchases.sort((a, b) => a.no.compareTo(b.no));
    final s = p.supplier?.trim();
    if (s != null && s.isNotEmpty && !suppliers.contains(s)) suppliers.add(s);
    _changed();
  }

  void deletePurchase(int no) {
    for (final p in purchases.where((p) => p.no == no)) {
      _purchaseExpiries(p, add: false);
    }
    purchases.removeWhere((p) => p.no == no);
    _changed();
  }

  /// Keeps the expiry dates typed on a purchase's lines on the items themselves.
  void _purchaseExpiries(Purchase p, {required bool add}) {
    for (final l in p.lines) {
      final it = item(l.itemId);
      if (l.expiry == null || it == null) continue;
      if (add) {
        it.expiries.add(ExpiryBatch(date: l.expiry!, qty: l.qty, lot: l.lot, reserve: p.toReserve));
        it.expiries.sort((a, b) => a.date.compareTo(b.date));
      } else {
        // The exact batch if it is unchanged, otherwise the same date and lot edited on the expiry page.
        final same = it.expiries.where((b) => b.date == l.expiry && b.lot == l.lot && b.reserve == p.toReserve);
        final b = same.where((b) => b.qty == l.qty).firstOrNull ?? same.firstOrNull;
        if (b != null) it.expiries.remove(b);
      }
    }
  }

  /// Purchases and suppliers' payment state.
  List<Purchase> purchasesOf(String supplier) => [for (final p in purchases) if ((p.supplier ?? '') == supplier) p];

  /// Unpaid purchases carried over from closed months, as bills.
  List<Payment> carriedBillsOf(String supplier) =>
      [for (final b in payments) if (b.carriedFrom != null && (b.supplier ?? '') == supplier) b];
  num owedTo(String supplier) =>
      purchasesOf(supplier).fold<num>(0, (s, p) => s + p.owed) +
      carriedBillsOf(supplier).fold<num>(0, (s, b) => s + (b.remaining > 0 ? b.remaining : 0));

  /// Records [amount] paid to [supplier], settling their oldest unpaid purchases first.
  /// Returns what was left over because nothing more was owed.
  num paySupplier(String supplier, num amount, {required String date, String? note}) {
    var left = amount;
    final carried = carriedBillsOf(supplier).where((b) => b.remaining > 0).toList()
      ..sort((a, b) => (a.date ?? '').compareTo(b.date ?? ''));
    for (final b in carried) {
      if (left <= 0) break;
      final part = left < b.remaining ? left : b.remaining;
      b.paid += part;
      left -= part;
    }
    final open = purchasesOf(supplier).where((p) => p.owed > 0).toList()
      ..sort((a, b) => (a.date ?? '').compareTo(b.date ?? '') != 0
          ? (a.date ?? '').compareTo(b.date ?? '')
          : a.no.compareTo(b.no));
    for (final p in open) {
      if (left <= 0) break;
      final part = left < p.owed ? left : p.owed;
      p.paidLog!.add(PurchasePaid(amount: part, date: date, note: note));
      left -= part;
    }
    _changed();
    return left;
  }

  int get nextPaymentNo => payments.fold<int>(0, (m, p) => p.no > m ? p.no : m) + 1;

  void savePayment(Payment p, {int? replacingNo}) {
    payments.removeWhere((x) => x.no == (replacingNo ?? p.no));
    payments.add(p);
    payments.sort((a, b) => a.no.compareTo(b.no));
    final s = p.supplier?.trim();
    if (s != null && s.isNotEmpty && !suppliers.contains(s)) suppliers.add(s);
    _changed();
  }

  void deletePayment(int no) {
    payments.removeWhere((p) => p.no == no);
    _changed();
  }

  /// [index] null adds a new tool.
  void saveEquipment(Equipment e, {int? index}) {
    index == null ? equipment.add(e) : equipment[index] = e;
    _changed();
  }

  void deleteEquipment(int index) {
    equipment.removeAt(index);
    _changed();
  }

  // ---------- Reports ----------

  /// Quantity issued per item per month (yyyy-MM): app receipts, plus Excel history for months with no receipts.
  Map<String, Map<String, num>> monthlyIssued() {
    final out = <String, Map<String, num>>{};
    final appMonths = <String>{};
    for (final r in allReceipts) {
      if (r.date == null) continue;
      final m = r.date!.substring(0, 7);
      appMonths.add(m);
      for (final l in r.lines) {
        final row = out.putIfAbsent(l.itemId, () => {});
        row[m] = (row[m] ?? 0) + l.qty;
      }
    }
    for (final h in history) {
      if (h.itemId == null || appMonths.contains(h.month)) continue;
      final row = out.putIfAbsent(h.itemId!, () => {});
      row[h.month] = (row[h.month] ?? 0) + h.issued;
    }
    return out;
  }

  /// Quantity issued per department per item between two dates (inclusive, yyyy-MM-dd).
  Map<String, Map<String, num>> issuedByDepartment(String from, String to) {
    final out = <String, Map<String, num>>{};
    for (final r in allReceipts) {
      final d = r.date;
      if (d == null || d.compareTo(from) < 0 || d.compareTo(to) > 0) continue;
      final dept = out.putIfAbsent(r.department ?? '—', () => {});
      for (final l in r.lines) {
        dept[l.itemId] = (dept[l.itemId] ?? 0) + l.qty;
      }
    }
    return out;
  }

  // ---------- Billing ----------

  Client? client(String? id) => id == null ? null : clients.where((c) => c.id == id).firstOrNull;
  int get nextInvoiceNo => invoices.fold<int>(0, (m, i) => i.no > m ? i.no : m) + 1;
  String newId(String prefix) => '$prefix${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  void saveClient(Client c) {
    final i = clients.indexWhere((x) => x.id == c.id);
    i < 0 ? clients.add(c) : clients[i] = c;
    _changed();
  }

  /// Clients with invoices cannot be deleted (their history would be lost).
  bool deleteClient(String id) {
    if (invoices.any((i) => i.clientId == id)) return false;
    clients.removeWhere((c) => c.id == id);
    _changed();
    return true;
  }

  void saveInvoice(Invoice inv, {int? replacingNo}) {
    invoices.removeWhere((x) => x.no == (replacingNo ?? inv.no));
    invoices.add(inv);
    invoices.sort((a, b) => a.no.compareTo(b.no));
    _changed();
  }

  void deleteInvoice(int no) {
    invoices.removeWhere((i) => i.no == no);
    _changed();
  }

  void addInvoicePayment(int invoiceNo, InvoicePayment p) {
    invoices.firstWhere((i) => i.no == invoiceNo).payments.add(p);
    _changed();
  }

  List<Invoice> invoicesOf(String clientId) => [for (final i in invoices) if (i.clientId == clientId) i];
  num owedBy(String clientId) => invoicesOf(clientId).fold<num>(0, (s, i) => s + (i.balance > 0 ? i.balance : 0));
  num get owedToUs => invoices.fold<num>(0, (s, i) => s + (i.balance > 0 ? i.balance : 0));
  /// Still owed on purchases whose payment is tracked.
  num get weOwe =>
      purchases.fold<num>(0, (s, p) => s + p.owed) +
      payments.fold<num>(0, (s, b) => s + (b.carriedFrom != null && b.remaining > 0 ? b.remaining : 0));

  /// Older supplier bills (the Excel تسديد sheet) not yet fully paid.
  List<Payment> get openBills => [for (final p in payments) if (!p.settled && p.carriedFrom == null) p];
  List<Invoice> overdue(String today) => [for (final i in invoices) if (i.status(today) == InvoiceStatus.overdue) i];

  void saveExpense(Expense e) {
    final i = expenses.indexWhere((x) => x.id == e.id);
    i < 0 ? expenses.add(e) : expenses[i] = e;
    expenses.sort((a, b) => a.date.compareTo(b.date));
    _changed();
  }

  void deleteExpense(String id) {
    expenses.removeWhere((e) => e.id == id);
    _changed();
  }

  List<String> get expenseCategories {
    final seen = {for (final e in expenses) e.category};
    return {...seen, 'Rent', 'Salaries', 'Electricity', 'Transport', 'Maintenance', 'Other'}.toList();
  }

  void setCompanyName(String name) {
    companyName = name.trim();
    _changed();
  }

  /// Plain-words money summary for a period.
  ProfitReport profit(String from, String to) =>
      ledger.report(from: from, to: to, invoices: invoices, receipts: receipts, expenses: expenses);

  /// Cost of one invoice line's stock (0 for services).
  num invoiceLineCost(int invoiceNo, int line) => ledger.lineCost['inv:$invoiceNo:$line'] ?? 0;

  // ---------- Departments ----------

  /// Adds a department; returns false when the name is empty or already there.
  bool addDepartment(String name) {
    final n = name.trim();
    if (n.isEmpty || departments.contains(n)) return false;
    departments.add(n);
    _changed();
    return true;
  }

  /// Renames a department everywhere, including the issues already given to it.
  void renameDepartment(String from, String to) {
    final n = to.trim();
    if (n.isEmpty || n == from) return;
    departments = [for (final d in departments) d == from ? n : d];
    if (!departments.contains(n)) departments.add(n);
    for (final r in receipts) {
      if (r.department?.trim() == from) r.department = n;
    }
    for (final c in customers) {
      if (c.department?.trim() == from) c.department = n;
    }
    departments = departments.toSet().toList();
    _changed();
  }

  /// Takes a department off the pick list. Issues already given to it are kept.
  void removeDepartment(String name) {
    departments.remove(name);
    _changed();
  }

  void _remember({String? department, String? customer}) {
    final d = department?.trim();
    if (d != null && d.isNotEmpty && !departments.contains(d)) departments.add(d);
    final c = customer?.trim();
    if (c != null && c.isNotEmpty && !customers.any((x) => x.name.trim() == c)) {
      customers.add(Customer(name: c, department: d));
    }
  }
}
