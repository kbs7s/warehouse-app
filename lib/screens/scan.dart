import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n.dart';
import '../platform/scan.dart';
import '../store.dart';
import '../ui.dart';

/// Opens the camera and returns the first barcode or QR code read (or a code typed by hand).
Future<String?> scanCode(BuildContext context) => showDialog<String>(context: context, builder: (_) => const _ScanDialog());

/// Scans a code and returns the item it belongs to. Tells the user when no item has that code.
Future<String?> scanItem(BuildContext context, WarehouseStore store) async {
  final code = await scanCode(context);
  if (code == null || !context.mounted) return null;
  final item = store.itemByCode(code);
  if (item == null) toast(context, tx('No item has the code $code.', 'لا توجد مادة بالرمز $code.'));
  return item?.id;
}

/// Keeps the camera open and collects every item scanned, one after the other. Returns their ids
/// in the order scanned (each item once), or null when closed without any.
Future<List<String>?> scanItems(BuildContext context, WarehouseStore store, {Set<String> already = const {}}) =>
    showDialog<List<String>>(context: context, builder: (_) => _ScanDialog(store: store, already: already));

class _ScanDialog extends StatefulWidget {
  const _ScanDialog({this.store, this.already = const {}});

  /// Set for scanning several items: the dialog stays open and lists what was read.
  final WarehouseStore? store;
  final Set<String> already;

  @override
  State<_ScanDialog> createState() => _ScanDialogState();
}

class _ScanDialogState extends State<_ScanDialog> {
  final _typed = TextEditingController();
  final _typedFocus = FocusNode();
  String? _error;
  bool _done = false;
  final List<String> _items = [];
  String? _last; // the last code read, so a box held in front of the camera counts once
  DateTime _lastAt = DateTime(2000);
  String? _note; // what happened with the last code, under the camera

  bool get _multi => widget.store != null;

  @override
  void dispose() {
    _typedFocus.dispose();
    stopScanner();
    super.dispose();
  }

  void _found(String code) {
    if (_done || !mounted || code.trim().isEmpty) return;
    if (_multi) return _add(code.trim());
    _done = true;
    Navigator.pop(context, code.trim());
  }

  void _add(String code) {
    final now = DateTime.now();
    if (code == _last && now.difference(_lastAt) < const Duration(seconds: 3)) {
      _lastAt = now;
      return;
    }
    _last = code;
    _lastAt = now;
    final item = widget.store!.itemByCode(code);
    setState(() {
      if (item == null) {
        _note = tx('No item has the code $code.', 'لا توجد مادة بالرمز $code.');
      } else if (_items.contains(item.id) || widget.already.contains(item.id)) {
        _note = tx('${item.name} is already on the list.', '${item.name} موجودة في القائمة.');
      } else {
        _items.add(item.id);
        _note = tx('Added ${item.name}', 'أُضيفت ${item.name}');
        HapticFeedback.mediumImpact();
      }
    });
    _typed.clear();
    if (_typedFocus.hasFocus) _typedFocus.requestFocus(); // typing codes one after another
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
            child: Row(children: [
              const Icon(Icons.qr_code_scanner),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(_multi ? tx('Scan several items', 'مسح عدة مواد') : tx('Scan a barcode', 'قراءة الباركود'),
                      style: t.textTheme.titleLarge)),
              IconButton(tooltip: tx('Close', 'إغلاق'), icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
            ]),
          ),
          SizedBox(
            height: 300,
            child: !scannerAvailable || _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        tx('The camera could not be opened. Allow camera access for this app in Safari settings, or type the code below.',
                            'تعذّر فتح الكاميرا. اسمح للتطبيق باستخدام الكاميرا من إعدادات Safari، أو اكتب الرمز في الأسفل.'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : Stack(fit: StackFit.expand, children: [
                    scannerView(onCode: _found, onError: (e) => mounted ? setState(() => _error = e) : null),
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 260,
                          height: 150,
                          decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                  ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _typed,
                  focusNode: _typedFocus,
                  onEditingComplete: () {}, // stay in the box after Enter, ready for the next code
                  onSubmitted: _found,
                  decoration: InputDecoration(labelText: tx('Or type the code', 'أو اكتب الرمز'), border: const OutlineInputBorder(), isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: () => _found(_typed.text), child: Text(_multi ? tx('Add', 'إضافة') : tx('Find', 'بحث'))),
            ]),
          ),
          if (_multi) ...[
            if (_note != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(_note!, style: TextStyle(color: t.colorScheme.primary, fontWeight: FontWeight.w600)),
              ),
            if (_items.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 150),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final id in _items)
                      InputChip(
                        label: NameText(widget.store!.item(id)?.name ?? id),
                        onDeleted: () => setState(() => _items.remove(id)),
                      ),
                  ]),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                onPressed: _items.isEmpty
                    ? null
                    : () {
                        _done = true;
                        Navigator.pop(context, [..._items]);
                      },
                icon: const Icon(Icons.check),
                label: Text(tx('Done: add ${_items.length} items', 'تم: إضافة ${_items.length} مادة')),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
