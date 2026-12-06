import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../app/item_split.dart';
import '../app/receipts.dart';

/// Receipts for the web preview (T19): made-up bills drawn on the fly (no
/// real photo anywhere), kept in memory. The first sample payment has two
/// photos and a two-page PDF; adding one "imports" a new drawing after a
/// moment, the way the phone's job would.
class SampleReceipts extends ChangeNotifier implements ReceiptActions {
  SampleReceipts({DateTime Function()? clock, this.items}) : _clock = clock ?? DateTime.now {
    _on['sample-1'] = [
      _Sample(const ReceiptRef(hash: 'sample-receipt-1', mime: 'image/jpeg', size: 412000), _Bill.food),
      _Sample(const ReceiptRef(hash: 'sample-receipt-2', mime: 'image/jpeg', size: 286000), _Bill.slip),
      _Sample(const ReceiptRef(hash: 'sample-receipt-3', mime: 'application/pdf', size: 96000), _Bill.invoice),
    ];
  }

  /// Draws the sample photos ahead (the preview's screenshots open their
  /// sheet at once).
  void warm() {
    for (final s in _on['sample-1']!) {
      if (!s.ref.isPdf) unawaited(bytes(s.ref).then((_) {}, onError: (_) {}));
    }
  }

  final DateTime Function() _clock;

  @override
  final ItemSplits? items;
  final _on = <String, List<_Sample>>{};
  final _importing = <String, List<ReceiptImport>>{};
  final _drawn = <String, Future<Uint8List>>{};
  final _removed = <String, (int, _Sample)>{};
  var _next = 4;

  @override
  Future<PaymentReceipts> receipts(String txnId) async => PaymentReceipts(
    attached: [for (final s in _on[txnId] ?? const <_Sample>[]) s.ref],
    importing: [...?_importing[txnId]],
  );

  @override
  Future<List<ReceiptImport>> importing(String txnId) async => [...?_importing[txnId]];

  @override
  Future<bool> add(String txnId, ReceiptSource source) async {
    final n = _next++;
    final i = ReceiptImport(
      id: 'sample-import-$n',
      txnId: txnId,
      uri: 'sample:$n',
      mime: 'image/jpeg',
      source: source,
      at: _clock(),
    );
    (_importing[txnId] ??= []).add(i);
    notifyListeners();
    Timer(const Duration(seconds: 2), () {
      _importing[txnId]?.remove(i);
      (_on[txnId] ??= []).add(
        _Sample(ReceiptRef(hash: 'sample-receipt-$n', mime: 'image/jpeg', size: 300000), _Bill.slip),
      );
      notifyListeners();
    });
    return true;
  }

  _Sample? _find(ReceiptRef r) {
    for (final list in _on.values) {
      for (final s in list) {
        if (s.ref == r) return s;
      }
    }
    for (final (_, s) in _removed.values) {
      if (s.ref == r) return s;
    }
    return null;
  }

  @override
  Future<Uint8List> bytes(ReceiptRef receipt) {
    final s = _find(receipt);
    if (s == null) return Future.error(const ReceiptUnreadable());
    return _drawn.putIfAbsent('${receipt.hash}:0', () => _draw(s.bill, 0, 720));
  }

  @override
  Future<ReceiptPdf> openPdf(ReceiptRef receipt) async {
    final s = _find(receipt);
    if (s == null) throw const ReceiptUnreadable();
    return _SamplePdf(s.bill);
  }

  @override
  Future<RemovedReceipt?> remove(String txnId, ReceiptRef receipt) async {
    final list = _on[txnId];
    final i = list?.indexWhere((s) => s.ref == receipt) ?? -1;
    if (list == null || i < 0) return null;
    _removed['$txnId/${receipt.hash}'] = (i, list.removeAt(i));
    notifyListeners();
    return RemovedReceipt(txnId: txnId, receipt: receipt, at: _clock());
  }

  @override
  Future<bool> undoRemove(RemovedReceipt removed) async {
    final r = _removed.remove('${removed.txnId}/${removed.receipt.hash}');
    if (r == null) return false;
    final list = _on[removed.txnId] ??= [];
    list.insert(r.$1.clamp(0, list.length), r.$2);
    notifyListeners();
    return true;
  }

  @override
  Future<void> dismiss(ReceiptImport import) async {
    _importing[import.txnId]?.removeWhere((i) => i.id == import.id);
    notifyListeners();
  }

  @override
  Future<void> share(ReceiptRef receipt) async {}
}

class _Sample {
  const _Sample(this.ref, this.bill);
  final ReceiptRef ref;
  final _Bill bill;
}

enum _Bill { food, slip, invoice }

class _SamplePdf implements ReceiptPdf {
  _SamplePdf(this.bill);
  final _Bill bill;
  @override
  int get pages => 2;
  @override
  Future<Uint8List> page(int index, int width) => _draw(bill, index, width.clamp(320, 1200));
  @override
  Future<void> close() async {}
}

/// Lines of a made-up bill (no real shop, card or person).
List<(String, String)> _lines(_Bill bill, int page) => switch (bill) {
  _Bill.food => const [
    ('Paneer tikka', '280.00'),
    ('Dal makhani', '220.00'),
    ('Butter naan x3', '135.00'),
    ('Packing', '13.00'),
    ('', ''),
    ('Total', '648.00'),
  ],
  _Bill.slip => const [
    ('Sale', ''),
    ('Card', 'XXXX 0000'),
    ('Auth code', 'SAMPLE'),
    ('', ''),
    ('Amount', '648.00'),
  ],
  _Bill.invoice when page == 0 => const [
    ('Invoice', 'SAMPLE-001'),
    ('Item one', '450.00'),
    ('Item two', '120.00'),
    ('Tax', '78.00'),
  ],
  _Bill.invoice => const [
    ('', ''),
    ('Total', '648.00'),
    ('Thank you', ''),
  ],
};

String _heading(_Bill bill) => switch (bill) {
  _Bill.food => 'SAMPLE KITCHEN',
  _Bill.slip => 'CARD SLIP (SAMPLE)',
  _Bill.invoice => 'SAMPLE STORE',
};

/// Drawings run one at a time (the web renderer reads images back in turn).
Future<void> _queue = Future.value();

/// Draws a bill [width] pixels wide, as PNG.
Future<Uint8List> _draw(_Bill bill, int page, int width) {
  final done = _queue.then((_) => _paint(bill, page, width));
  _queue = done.then((_) {}, onError: (_) {});
  return done;
}

Future<Uint8List> _paint(_Bill bill, int page, int width) async {
  final w = width.toDouble();
  final h = (w * 1.4).roundToDouble();
  final unit = w / 24;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, w, h));
  // The table under the paper, then the paper.
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = const ui.Color(0xFF6B6F76));
  // A PDF page is the paper itself; a photo shows the table around it.
  final paper = bill == _Bill.invoice ? ui.Rect.fromLTWH(0, 0, w, h) : ui.Rect.fromLTWH(unit * 2, unit, w - unit * 4, h - unit * 2);
  canvas.drawRect(paper, ui.Paint()..color = const ui.Color(0xFFF7F5EF));
  var y = paper.top + unit * 1.5;
  void text(String s, double x, {double size = 1, bool bold = false, bool right = false}) {
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: right ? ui.TextAlign.right : ui.TextAlign.left))
      ..pushStyle(
        ui.TextStyle(
          color: const ui.Color(0xDD000000),
          fontSize: unit * size,
          fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w400,
          fontFamily: 'monospace',
        ),
      )
      ..addText(s);
    final p = b.build()..layout(ui.ParagraphConstraints(width: paper.width - unit * 3));
    canvas.drawParagraph(p, ui.Offset(right ? paper.left + unit * 1.5 : x, y));
  }

  if (page == 0) {
    text(_heading(bill), paper.left + unit * 1.5, size: 1.4, bold: true);
    y += unit * 2.4;
    text('24 Nov 2026  19:42', paper.left + unit * 1.5, size: 0.9);
    y += unit * 2;
  }
  final rule = ui.Paint()
    ..color = const ui.Color(0x33000000)
    ..strokeWidth = unit * 0.08;
  canvas.drawLine(ui.Offset(paper.left + unit * 1.5, y), ui.Offset(paper.right - unit * 1.5, y), rule);
  y += unit;
  for (final (label, amount) in _lines(bill, page)) {
    final total = label == 'Total' || label == 'Amount';
    text(label, paper.left + unit * 1.5, bold: total);
    if (amount.isNotEmpty) text(amount, 0, bold: total, right: true);
    y += unit * 1.8;
  }
  // Faint lines standing for the small print.
  final faint = ui.Paint()..color = const ui.Color(0x1F000000);
  for (var i = 0; i < 6 && y < paper.bottom - unit * 2; i++) {
    canvas.drawRect(ui.Rect.fromLTWH(paper.left + unit * 1.5, y, paper.width * (0.4 + (i % 3) * 0.15), unit * 0.4), faint);
    y += unit * 1.1;
  }
  final image = await recorder.endRecording().toImage(w.round(), h.round());
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
