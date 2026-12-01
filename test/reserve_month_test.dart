import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:warehouse_app/expiry.dart';
import 'package:warehouse_app/models.dart';
import 'package:warehouse_app/month.dart';
import 'package:warehouse_app/store.dart';

WarehouseStore seeded() => WarehouseStore(null)
  ..applyJson(jsonDecode(File('seed/app_seed.json').readAsStringSync()) as Map<String, dynamic>, save: false);

void main() {
  test('the open month does not move with the calendar before a month is closed', () {
    final s = seeded();
    expect(s.monthCloses, isEmpty);
    final first = ([for (final r in s.receipts) r.date, for (final p in s.purchases) p.date].whereType<String>().toList()..sort()).first;
    expect(s.openMonthStart, '${first.substring(0, 7)}-01');
    // After a close it starts the day after, whatever today is.
    s.closeMonth(to: '2026-09-30');
    expect(s.openMonthStart, '2026-10-01');
  });

  test('emergency issues take only reserve batches, main issues only main ones', () {
    final s = seeded();
    final it = s.item('P001')!;
    it.expiries = [ExpiryBatch(date: '2027-01-01', qty: 5, lot: 'R', reserve: true), ExpiryBatch(date: '2027-06-01', qty: 20, lot: 'M')];
    expect(s.nextBatch('P001')!.lot, 'M');
    expect(s.nextBatch('P001', reserve: true)!.lot, 'R');
    s.saveReceipt(Receipt(no: 900, date: '2026-11-20', department: 'NICU', lines: [ReceiptLine(itemId: 'P001', qty: 3)]));
    expect(it.expiries.firstWhere((b) => b.lot == 'M').qty, 17);
    expect(it.expiries.firstWhere((b) => b.lot == 'R').qty, 5);
    s.saveReceipt(Receipt(no: 901, date: '2026-11-20', department: 'NICU', fromReserve: true, lines: [ReceiptLine(itemId: 'P001', qty: 2)]));
    expect(it.expiries.firstWhere((b) => b.lot == 'R').qty, 3);
    s.deleteReceipt(901);
    expect(it.expiries.firstWhere((b) => b.lot == 'R').qty, 5);
    expect(s.expiryList(all: true, reserve: true).map((e) => e.batch.lot), ['R']);
  });

  test('moving to the reserve takes the latest dates along, and back brings the soonest', () {
    final s = seeded();
    final it = s.item('P001')!;
    it.expiries = [ExpiryBatch(date: '2027-01-01', qty: 10, lot: 'A'), ExpiryBatch(date: '2027-06-01', qty: 10, lot: 'B')];
    s.transfer('P001', 15, toReserve: true, date: '2026-11-20');
    String show(ExpiryBatch b) => '${b.lot}:${b.qty}:${b.reserve ? 'R' : 'M'}';
    expect(it.expiries.map(show), ['A:5:M', 'A:5:R', 'B:10:R']);
    s.transfer('P001', 5, toReserve: false, date: '2026-11-21');
    expect(it.expiries.map(show), ['A:10:M', 'B:10:R']);
  });

  test('buying into the reserve marks the expiry dates as reserve, and the reserve note is kept', () {
    final s = seeded();
    s.savePurchase(Purchase(no: s.nextPurchaseNo, date: '2026-11-20', toReserve: true, lines: [
      PurchaseLine(itemId: 'P001', qty: 4, expiry: '2027-03-01', lot: 'X'),
    ]));
    expect(s.item('P001')!.expiries.firstWhere((b) => b.lot == 'X').reserve, isTrue);
    s.setReserveNote('P001', '  الرف 3  ');
    final again = WarehouseStore(null)..applyJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>, save: false);
    expect(again.item('P001')!.reserveNote, 'الرف 3');
    expect(again.item('P001')!.expiries.firstWhere((b) => b.lot == 'X').reserve, isTrue);
  });
}
