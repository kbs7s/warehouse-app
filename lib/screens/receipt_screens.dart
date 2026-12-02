import 'package:flutter/material.dart';

import '../l10n.dart';
import '../models.dart';
import '../pdf.dart';
import '../shell.dart';
import '../store.dart';
import '../theme.dart';
import '../ui.dart';
import 'item_picker.dart';
import 'scan.dart';
import 'send_file.dart';

/// List of issue receipts (items given to departments), newest first.
class ReceiptsScreen extends StatefulWidget {
  const ReceiptsScreen({super.key, required this.store});
  final WarehouseStore store;

  @override
  State<ReceiptsScreen> createState() => _ReceiptsScreenState();
}

class _ReceiptsScreenState extends State<ReceiptsScreen> {
  String _q = '';
  bool _reviewOnly = false;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final q = _q.trim().toLowerCase();
    final owner = !(store.cloud?.isStaff ?? false);
    final waiting = store.toReview.length;
    if (waiting == 0) _reviewOnly = false;
    final list = store.receipts.reversed.where((r) {
      if (_reviewOnly && !r.review) return false;
      if (q.isEmpty) return true;
      return '${r.no}' == q ||
          (r.department ?? '').toLowerCase().contains(q) ||
          (r.customer ?? '').toLowerCase().contains(q) ||
          r.lines.any((l) => (store.item(l.itemId)?.name ?? '').contains(q));
    }).toList();

    return Scaffold(
      appBar: HeaderBar(title: Text(tx('Issues to departments', 'الصرف إلى الأقسام')), bottom: SubNav.bar(context)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openReceipt(context, store, null),
        icon: const Icon(Icons.add),
        label: Text(tx('Issue supplies', 'صرف مواد')),
      ),
      body: CardList(
        empty: tx('No issue receipts found.', 'لا توجد وصولات صرف.'),
        header: [SearchField(onChanged: (v) => setState(() => _q = v), hint: tx('Receipt number, department, person or item', 'رقم الوصل أو القسم أو المستلم أو المادة')),
          if (owner && waiting > 0)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilterChip(
                  avatar: const Icon(Icons.fact_check_outlined, size: 18),
                  label: Text(tx('Waiting for your review ($waiting)', 'بانتظار مراجعتك ($waiting)')),
                  selected: _reviewOnly,
                  onSelected: (v) => setState(() => _reviewOnly = v),
                ),
              ),
            ),
        ],
        itemCount: list.length,
        itemBuilder: (_, i) {
          final r = list[i];
          return ListTile(
            leading: NumberMark(r.no, color: r.review ? Theme.of(context).colorScheme.warning : null),
            title: Row(
              children: [
                Flexible(child: NameText(r.department ?? tx('No department', 'بدون قسم'), style: const TextStyle(fontSize: 17))),
                if (r.customer != null) ...[const Text('  ·  '), Flexible(child: NameText(r.customer!))],
              ],
            ),
            subtitle: Text(tx('${fmtDate(r.date)}  ·  ${r.lines.length} items', '${fmtDate(r.date)}  ·  ${r.lines.length} مادة') +
                (r.fromReserve ? tx('  ·  from reserve', '  ·  من الاحتياط') : '') +
                (r.review ? tx('  ·  waiting for review', '  ·  بانتظار المراجعة') + (r.by == null ? '' : ' (${r.by})') : '')),
            trailing: IconButton(
              tooltip: 'PDF',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => sendReceipt(context, store, r),
            ),
            onTap: () => openReceipt(context, store, r),
          );
        },
      ),
    );
  }
}

/// The send / print / save sheet for an issue receipt's PDF.
Future<void> sendReceipt(BuildContext context, WarehouseStore store, Receipt r) => showPdfSheet(context,
    name: receiptFileName(r), make: () => buildReceiptPdf(store, r), print: () => shareReceiptPdf(store, r));

void openReceipt(BuildContext context, WarehouseStore store, Receipt? r, {bool fromReserve = false}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => ReceiptEditor(store: store, existing: r, fromReserve: fromReserve),
    fullscreenDialog: true,
  ),
);

class _Line {
  _Line(this.itemId, num? qty) : qty = TextEditingController(text: qty == null ? '' : fmtQty(qty));
  final String itemId;
  final TextEditingController qty;
  final focus = FocusNode();
}

/// Items counted in whole packs (a packet, a carton): one is the usual quantity, filled in by itself.
bool countedInPacks(String unit) {
  final u = unit.trim().toLowerCase();
  return ['باكيت', 'باكت', 'كارتون', 'كرتون', 'packet', 'pack', 'carton'].any(u.contains);
}

class ReceiptEditor extends StatefulWidget {
  const ReceiptEditor({super.key, required this.store, this.existing, this.fromReserve = false, this.request});
  final WarehouseStore store;
  final Receipt? existing;
  final bool fromReserve;

  /// A department's request being answered: its department and items are filled in.
  final StoreRequest? request;

  @override
  State<ReceiptEditor> createState() => _ReceiptEditorState();
}

class _ReceiptEditorState extends State<ReceiptEditor> {
  late final WarehouseStore store = widget.store;
  late final _no = TextEditingController(text: '${widget.existing?.no ?? store.nextReceiptNo}');
  late String? _date = widget.existing?.date ?? todayIso();
  late bool _reserve = widget.existing?.fromReserve ?? widget.fromReserve;
  late final _dept = TextEditingController(text: widget.existing?.department ?? widget.request?.department);
  late final _person = TextEditingController(text: widget.existing?.customer);
  late final _note = TextEditingController(text: widget.existing?.note);
  late final List<_Line> _lines = [for (final l in widget.existing?.lines ?? widget.request?.lines ?? <ReceiptLine>[]) _Line(l.itemId, l.qty)];

  /// Departments to pick from: the Settings list, most recently used first.
  late final List<String> _depts = () {
    final listed = store.departments.toSet();
    final seen = <String>{};
    for (final r in store.receipts.reversed) {
      final d = r.department?.trim() ?? '';
      if (listed.contains(d)) seen.add(d);
      if (seen.length == 8) break;
    }
    final old = widget.existing?.department?.trim() ?? '';
    return [
      if (old.isNotEmpty && !listed.contains(old)) old, // an older issue to a department since removed
      ...seen,
      ...(store.departments.where((d) => !seen.contains(d)).toList()..sort()),
    ];
  }();

  @override
  void initState() {
    super.initState();
    _dept.addListener(() => setState(() {})); // refresh the "Received by" suggestions
  }

  /// Stock available for this receipt: current stock plus what this receipt already took (when editing).
  num _available(String itemId) {
    final ex = widget.existing;
    final before = ex == null || ex.fromReserve != _reserve
        ? 0
        : ex.lines.where((l) => l.itemId == itemId).fold<num>(0, (s, l) => s + l.qty);
    final st = store.stock(itemId);
    return (_reserve ? st.reserve : st.qty) + before;
  }

  Future<void> _addItem() async {
    final id = await pickItem(context, store, already: {for (final l in _lines) l.itemId}, reserve: _reserve);
    if (id != null) _addLines([id]);
  }

  /// Scans several boxes one after another, then the quantities are typed.
  Future<void> _scanItems() async {
    final ids = await scanItems(context, store, already: {for (final l in _lines) l.itemId});
    if (ids != null && ids.isNotEmpty) _addLines(ids);
  }

  /// Packets and cartons start at 1; for anything counted by the piece the cursor goes to its
  /// quantity box (the first one still empty), so the keyboard stays up to type the number.
  void _addLines(List<String> ids) {
    final added = [
      for (final id in ids)
        if (!_lines.any((l) => l.itemId == id)) _Line(id, countedInPacks(store.item(id)?.unit ?? '') ? 1 : null),
    ];
    if (added.isEmpty) return;
    setState(() => _lines.addAll(added));
    final empty = added.where((l) => l.qty.text.isEmpty).firstOrNull;
    if (empty != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) empty.focus.requestFocus();
      });
    }
  }

  /// After a quantity: on to the next empty quantity, if there is one.
  void _nextEmpty(_Line from) {
    final i = _lines.indexOf(from);
    final next = [..._lines.skip(i + 1), ..._lines.take(i)].where((l) => l.qty.text.isEmpty).firstOrNull;
    if (next != null) {
      next.focus.requestFocus();
    } else {
      from.focus.unfocus();
    }
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.focus.dispose();
    }
    super.dispose();
  }

  Receipt? _build() {
    final no = int.tryParse(_no.text.trim());
    if (no == null) return _fail(tx('Enter a receipt number.', 'أدخل رقم الوصل.'));
    if (no != widget.existing?.no && store.receipts.any((r) => r.no == no)) {
      return _fail(tx('Receipt number $no already exists.', 'رقم الوصل $no موجود مسبقاً.'));
    }
    if (_dept.text.trim().isEmpty) return _fail(tx('Choose the department.', 'اختر القسم.'));
    final lines = <ReceiptLine>[];
    for (final l in _lines) {
      final q = parseNum(l.qty.text);
      if (q == null || q <= 0) return _fail(tx('Enter a quantity for ${store.item(l.itemId)?.name}.', 'أدخل الكمية لـ ${store.item(l.itemId)?.name}.'));
      lines.add(ReceiptLine(itemId: l.itemId, qty: q));
    }
    if (lines.isEmpty) return _fail(tx('Add at least one item.', 'أضف مادة واحدة على الأقل.'));
    String? t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return Receipt(no: no, date: _date, department: t(_dept), customer: t(_person), note: t(_note), lines: lines, fromReserve: _reserve);
  }

  Null _fail(String msg) {
    toast(context, msg);
    return null;
  }

  Future<void> _save({bool pdf = false}) async {
    final r = _build();
    if (r == null) return;
    final over = r.lines.where((l) => l.qty > _available(l.itemId)).toList();
    String overLine(ReceiptLine l) {
      final q = fmtQty(l.qty), a = fmtQty(_available(l.itemId));
      return '• ${store.item(l.itemId)?.name}: ${tx('issuing $q, only $a in stock', 'صرف $q، والموجود $a فقط')}';
    }

    if (over.isNotEmpty &&
        !await confirm(
          context,
          tx('Not enough stock', 'المخزون غير كافٍ'),
          '${_reserve ? tx('From the reserve store. ', 'من مخزن الاحتياط. ') : ''}${tx('These items would go below zero:', 'هذه المواد ستصبح دون الصفر:')}\n\n'
          '${over.map(overLine).join('\n')}\n\n'
          '${tx('Save anyway?', 'الحفظ على أي حال؟')}',
          action: tx('Save anyway', 'احفظ على أي حال'),
        )) {
      return;
    }
    store.saveReceipt(r, replacingNo: widget.existing?.no);
    if (widget.request != null) store.closeRequest(widget.request!.no, receipt: r);
    if (!mounted) return;
    final nav = Navigator.of(context);
    nav.pop();
    if (pdf && nav.mounted) await sendReceipt(nav.context, store, r);
  }

  @override
  Widget build(BuildContext context) {
    final people = [
      for (final c in store.customers)
        if (_dept.text.trim().isEmpty || c.department == _dept.text.trim()) c.name,
    ];
    return Scaffold(
      appBar: HeaderBar(
        title: Text(widget.existing == null
            ? (_reserve ? tx('Emergency issue (reserve)', 'صرف طارئ من الاحتياط') : tx('New issue receipt', 'وصل صرف جديد'))
            : tx('Receipt #${widget.existing!.no}', 'وصل رقم ${widget.existing!.no}')),
        bottom: widget.request == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(32),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(tx('Answering request #${widget.request!.no}: change the quantities to what you give.', 'إجابة الطلب رقم ${widget.request!.no}: عدّل الكميات إلى ما تصرفه فعلاً.'),
                      style: const TextStyle(color: Colors.white)),
                ),
              ),
        actions: [
          if (widget.existing != null)
            IconButton(
              tooltip: tx('Delete receipt', 'حذف الوصل'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(context, tx('Delete receipt #${widget.existing!.no}?', 'حذف الوصل رقم ${widget.existing!.no}؟'),
                    tx('The items on it go back into stock.', 'ستعود مواده إلى المخزون.'))) {
                  store.deleteReceipt(widget.existing!.no);
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
          TextButton(onPressed: () => _save(pdf: true), child: Text(tx('Save & PDF', 'حفظ و PDF'))),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _save, child: Text(tx('Save', 'حفظ'))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if ((widget.existing?.review ?? false) && !(store.cloud?.isStaff ?? false))
            Card(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              margin: const EdgeInsets.only(bottom: 16),
              child: ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: Text(tx('Waiting for your review', 'بانتظار مراجعتك')),
                subtitle: Text(tx(
                    'Written by ${widget.existing!.by ?? 'a team member'}. Correct the quantities or items if needed, then approve.',
                    'كتبه ${widget.existing!.by ?? 'أحد الكادر'}. صحّح الكميات أو المواد إن لزم ثم اعتمده.')),
                trailing: FilledButton(onPressed: _save, child: Text(tx('Approve', 'اعتماد'))),
              ),
            ),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              SizedBox(
                width: 140,
                child: TextField(
                  controller: _no,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tx('Receipt #', 'رقم الوصل'), border: const OutlineInputBorder()),
                ),
              ),
              SizedBox(
                width: 200,
                child: InkWell(
                  onTap: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(_date ?? '') ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (d != null) setState(() => _date = isoDate(d));
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(labelText: tx('Date', 'التاريخ'), border: const OutlineInputBorder()),
                    child: Text(fmtDate(_date)),
                  ),
                ),
              ),
              SizedBox(
                width: 260,
                child: SuggestField(label: tx('Received by', 'المستلم'), controller: _person, options: people),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _reserve,
            onChanged: (v) => setState(() => _reserve = v),
            secondary: Icon(Icons.emergency_outlined, color: _reserve ? Colors.red : null),
            title: Text(tx('Issue from the reserve store (emergency)', 'صرف من مخزن الاحتياط (طوارئ)')),
          ),
          const SizedBox(height: 8),
          Text(tx('Department', 'القسم'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_depts.isEmpty)
            Text(tx('No departments yet. The owner adds them in Settings > Departments.', 'لا توجد أقسام بعد. يضيفها المالك من الإعدادات > الأقسام.'))
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in _depts)
                ChoiceChip(
                  avatar: const Icon(Icons.local_hospital_outlined, size: 18),
                  label: NameText(d),
                  selected: _dept.text.trim() == d,
                  showCheckmark: false,
                  onSelected: (_) => _dept.text = d,
                ),
            ]),
          const SizedBox(height: 24),
          Row(
            children: [
              Text(tx('Items', 'المواد'), style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              IconButton.filledTonal(
                tooltip: tx('Scan several items', 'مسح عدة مواد'),
                onPressed: _scanItems,
                icon: const Icon(Icons.qr_code_scanner),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(onPressed: _addItem, icon: const Icon(Icons.add), label: Text(tx('Add item', 'إضافة مادة'))),
            ],
          ),
          const SizedBox(height: 8),
          if (_lines.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(tx('Tap "Add item" to start.', 'اضغط "إضافة مادة" للبدء.'))),
            ),
          for (final (i, l) in _lines.indexed) _lineRow(i, l),
        ],
      ),
    );
  }

  /// Which expiry batch this line is taken from (oldest first), shown under the item.
  String? _batchHint(String itemId) {
    final saved = widget.existing?.lines.where((l) => l.itemId == itemId).firstOrNull?.taken;
    final b = (saved != null && saved.isNotEmpty) ? saved.first : store.nextBatch(itemId, reserve: _reserve);
    if (b == null) return null;
    final lot = (b.lot ?? '').isEmpty ? '' : tx(' · lot ${b.lot}', ' · تشغيلة ${b.lot}');
    return tx('Taken from the batch expiring ${fmtDate(b.date)}$lot', 'يُصرف من الوجبة التي تنتهي ${fmtDate(b.date)}$lot');
  }

  Widget _lineRow(int i, _Line l) {
    final item = store.item(l.itemId);
    final avail = _available(l.itemId);
    final phone = isPhone(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            if (!phone)
              SizedBox(
                width: 32,
                child: Text('${i + 1}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NameText(item?.name ?? l.itemId, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                  Text(
                    tx('${l.itemId}  ·  in stock: ${fmtQty(avail)}', '${l.itemId}  ·  الموجود: ${fmtQty(avail)}'),
                    style: TextStyle(color: avail <= 0 ? Theme.of(context).colorScheme.bad : Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  if (_batchHint(l.itemId) case final hint?)
                    Text(hint, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                ],
              ),
            ),
            SizedBox(
              width: phone ? 84 : 120,
              child: TextField(
                controller: l.qty,
                focusNode: l.focus,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _nextEmpty(l),
                textAlign: TextAlign.end,
                decoration: InputDecoration(labelText: tx('Qty', 'الكمية'), border: const OutlineInputBorder(), isDense: true),
              ),
            ),
            SizedBox(
              width: phone ? 56 : 90,
              child: Padding(padding: const EdgeInsets.only(left: 8), child: NameText(item?.unit ?? '')),
            ),
            IconButton(tooltip: tx('Remove', 'إزالة'), icon: const Icon(Icons.close), onPressed: () => setState(() => _lines.removeAt(i))),
          ],
        ),
      ),
    );
  }
}
