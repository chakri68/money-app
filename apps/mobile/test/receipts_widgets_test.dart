// All payments and receipts in this file are synthetic test data.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart' show PrivacyMode;
import 'package:money_app/app/item_split.dart';
import 'package:money_app/app/receipts.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/receipt_viewer.dart';
import 'package:money_app/features/activity/receipts_section.dart';

/// A 1×1 PNG (synthetic).
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Receipts in memory; records what the screens asked for.
class _Receipts extends ChangeNotifier implements ReceiptActions {
  var attached = <ReceiptRef>[];
  var imports = <ReceiptImport>[];
  final calls = <String>[];
  var pickResult = true;

  @override
  ItemSplits? items;

  @override
  Future<PaymentReceipts> receipts(String txnId) async =>
      PaymentReceipts(attached: [...attached], importing: [...imports]);

  @override
  Future<List<ReceiptImport>> importing(String txnId) async => [...imports];

  @override
  Future<bool> add(String txnId, ReceiptSource source) async {
    calls.add('add:$txnId:${source.name}');
    return pickResult;
  }

  @override
  Future<Uint8List> bytes(ReceiptRef receipt) async {
    calls.add('bytes:${receipt.hash}');
    return _png;
  }

  @override
  Future<ReceiptPdf> openPdf(ReceiptRef receipt) async => _Pdf(calls);

  @override
  Future<RemovedReceipt?> remove(String txnId, ReceiptRef receipt) async {
    calls.add('remove:${receipt.hash}');
    attached = [for (final r in attached) if (r != receipt) r];
    return RemovedReceipt(txnId: txnId, receipt: receipt, at: DateTime(2026, 12, 4));
  }

  @override
  Future<bool> undoRemove(RemovedReceipt removed) async {
    calls.add('undo:${removed.receipt.hash}');
    attached = [...attached, removed.receipt];
    return true;
  }

  @override
  Future<void> dismiss(ReceiptImport import) async {
    calls.add('dismiss:${import.id}');
    imports = [for (final i in imports) if (i.id != import.id) i];
  }

  @override
  Future<void> share(ReceiptRef receipt) async => calls.add('share:${receipt.hash}');
}

class _Pdf implements ReceiptPdf {
  _Pdf(this.calls);
  final List<String> calls;
  @override
  int get pages => 2;
  @override
  Future<Uint8List> page(int index, int width) async {
    calls.add('page:$index');
    return _png;
  }

  @override
  Future<void> close() async => calls.add('pdf-close');
}

const _photo = ReceiptRef(hash: 'h1', mime: 'image/jpeg', size: 200000);
const _pdf = ReceiptRef(hash: 'h2', mime: 'application/pdf', size: 90000);

ReceiptImport _import(String id, {ReceiptProblem? problem}) => ReceiptImport(
  id: id,
  txnId: 't1',
  uri: 'content://synthetic/$id',
  mime: 'image/jpeg',
  source: ReceiptSource.photos,
  at: DateTime(2026, 12, 4),
  problem: problem,
);

void main() {
  late _Receipts receipts;
  setUp(() => receipts = _Receipts());

  Future<void> pump(
    WidgetTester t, {
    bool privacy = false,
    Brightness theme = Brightness.dark,
    bool settle = true,
    void Function(List<ReceiptRef>)? onSplitByItems,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(theme),
        home: PrivacyMode(
          notifier: ValueNotifier(privacy),
          child: Scaffold(
            body: ListView(children: [ReceiptsSection(txnId: 't1', actions: receipts, onSplitByItems: onSplitByItems)]),
          ),
        ),
      ),
    );
    if (settle) {
      await t.pumpAndSettle();
    } else {
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }
  }

  testWidgets('none yet: one tap target to add, then the menu of sources', (t) async {
    await pump(t);
    expect(find.text('Add a receipt'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('receipt-empty')));
    await t.pumpAndSettle();
    for (final s in ReceiptSource.values) {
      expect(find.byKey(ValueKey('receipt-source-${s.name}')), findsOneWidget);
    }
    expect(find.textContaining('location is removed'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('receipt-source-camera')));
    await t.pumpAndSettle();
    expect(receipts.calls, ['add:t1:camera']);
  });

  testWidgets('thumbnails, one being added, a failure to dismiss', (t) async {
    receipts.attached = [_photo, _pdf];
    receipts.imports = [_import('w'), _import('f', problem: ReceiptProblem.tooLarge)];
    // A spinner while one waits: no settling.
    await pump(t, settle: false);
    expect(find.byKey(const ValueKey('receipt-thumb-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt-thumb-1')), findsOneWidget);
    expect(find.text('PDF\n88 KB'), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt-adding')), findsOneWidget);
    expect(find.text(ReceiptProblem.tooLarge.message), findsOneWidget);
    expect(receipts.calls, ['bytes:h1']);

    receipts.imports = [_import('f', problem: ReceiptProblem.tooLarge)];
    await t.tap(find.widgetWithText(TextButton, 'Dismiss'));
    await t.pumpAndSettle();
    expect(receipts.calls, contains('dismiss:f'));
    expect(find.text(ReceiptProblem.tooLarge.message), findsNothing);
    expect(find.byKey(const ValueKey('receipt-adding')), findsNothing);
  });

  testWidgets('covered and not even read while privacy mode is on (no blur layer)', (t) async {
    receipts.attached = [_photo];
    await pump(t, privacy: true);
    expect(find.text('Hidden'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    expect(receipts.calls, isEmpty, reason: 'nothing decrypted while it is hidden');
    await pump(t);
    expect(find.text('Hidden'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(receipts.calls, ['bytes:h1']);
  });

  testWidgets('"Split by items" (F2): offered with receipts on this phone, given those', (t) async {
    const missing = ReceiptRef(hash: 'h3', mime: 'image/jpeg', size: 1, missing: true);
    receipts.attached = [missing, const ReceiptRef(hash: 'h4', mime: 'application/pdf', size: 1)];
    List<ReceiptRef>? given;
    await pump(t, onSplitByItems: (l) => given = l);
    await t.tap(find.byKey(const ValueKey('receipt-split-items')));
    expect([for (final r in given!) r.hash], ['h4']);
    expect(t.getSize(find.byKey(const ValueKey('receipt-split-items'))).height, greaterThanOrEqualTo(48));
    // Not offered without the callback (a credit, no splits), nor when none is here.
    await pump(t);
    expect(find.byKey(const ValueKey('receipt-split-items')), findsNothing);
    receipts.attached = [missing];
    await t.pumpWidget(const SizedBox());
    await pump(t, onSplitByItems: (l) => given = l);
    expect(find.byKey(const ValueKey('receipt-split-items')), findsNothing);
  });

  testWidgets('a receipt not on this phone says so', (t) async {
    receipts.attached = [const ReceiptRef(hash: 'h3', mime: 'image/jpeg', size: 1, missing: true)];
    await pump(t);
    expect(find.text('Not on\nthis phone'), findsOneWidget);
    expect(receipts.calls, isEmpty);
  });

  testWidgets('the viewer: count, share on tap, remove with Undo on the sheet', (t) async {
    receipts.attached = [_photo, _pdf];
    await pump(t, theme: Brightness.light);
    await t.tap(find.byKey(const ValueKey('receipt-thumb-0')));
    await t.pumpAndSettle();
    expect(find.text('Receipt 1 of 2'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(receipts.calls.where((c) => c.startsWith('share')), isEmpty);
    await t.tap(find.byKey(const ValueKey('receipt-share')));
    await t.pumpAndSettle();
    expect(receipts.calls, contains('share:h1'));

    await t.tap(find.byKey(const ValueKey('receipt-remove')));
    await t.pumpAndSettle();
    expect(receipts.calls, contains('remove:h1'));
    expect(find.byKey(const ValueKey('receipt-removed')), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt-thumb-1')), findsNothing);
    await t.tap(find.widgetWithText(TextButton, 'Undo'));
    await t.pumpAndSettle();
    expect(receipts.calls, contains('undo:h1'));
    expect(find.byKey(const ValueKey('receipt-thumb-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt-removed')), findsNothing);
  });

  testWidgets("a PDF's pages are drawn in the viewer and it is closed after", (t) async {
    receipts.attached = [_pdf];
    await pump(t);
    await t.tap(find.byKey(const ValueKey('receipt-thumb-0')));
    await t.pumpAndSettle();
    expect(find.text('Receipt'), findsOneWidget);
    expect(receipts.calls, contains('page:0'));
    await t.tap(find.byKey(const ValueKey('receipt-viewer-close')));
    await t.pumpAndSettle();
    expect(receipts.calls.last, 'pdf-close');
  });

  testWidgets('the viewer stays covered in privacy mode until Show; no share while covered', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: PrivacyMode(
          notifier: ValueNotifier(true),
          child: ReceiptViewer(receipts: const [_photo], initial: 0, actions: receipts),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Hidden while privacy mode is on'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(t.widget<IconButton>(find.byKey(const ValueKey('receipt-share'))).onPressed, isNull);
    expect(receipts.calls, isEmpty);
    await t.tap(find.byKey(const ValueKey('receipt-show')));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(receipts.calls, ['bytes:h1']);
  });

  testWidgets('a waiting import is watched through its saved record, then the receipts load again', (t) async {
    receipts.imports = [_import('w')];
    await pump(t, settle: false);
    expect(find.byKey(const ValueKey('receipt-adding')), findsOneWidget);
    receipts.imports = [];
    receipts.attached = [_photo];
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('receipt-adding')), findsNothing);
    expect(find.byKey(const ValueKey('receipt-thumb-0')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('large text: the section and the add menu still fit', (t) async {
    receipts.attached = [_photo, _pdf];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(body: ListView(children: [ReceiptsSection(txnId: 't1', actions: receipts)])),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const ValueKey('receipt-add')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('receipt-source-file')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a receipt not on this phone can still be removed from the payment', (t) async {
    receipts.attached = [const ReceiptRef(hash: 'h3', mime: 'image/jpeg', size: 1, missing: true)];
    await pump(t);
    await t.tap(find.byKey(const ValueKey('receipt-thumb-0')));
    await t.pumpAndSettle();
    expect(find.text('Not on this phone'), findsOneWidget);
    expect(t.widget<IconButton>(find.byKey(const ValueKey('receipt-share'))).onPressed, isNull);
    await t.tap(find.byKey(const ValueKey('receipt-remove')));
    await t.pumpAndSettle();
    expect(receipts.calls, ['remove:h3'], reason: 'nothing read; taken off, so the clean-up drops it');
  });

  group('thumbnail decode size', () {
    /// A synthetic JPEG header: JFIF, a table, then a baseline frame of [w] x [h].
    Uint8List header(int w, int h) => Uint8List.fromList([
      0xff, 0xd8, //
      0xff, 0xe0, 0, 16, ...'JFIF'.codeUnits, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0,
      0xff, 0xc4, 0, 4, 0, 0, // a Huffman table (not a frame)
      0xff, 0xc0, 0, 11, 8, h >> 8, h & 0xff, w >> 8, w & 0xff, 1, 1, 0x11, 0,
      0xff, 0xda, 0, 8, 1, 1, 0, 0, 0x3f, 0,
    ]);

    test('the frame header gives the size; not a JPEG: null', () {
      expect(jpegSize(header(2048, 1536)), (2048, 1536));
      expect(jpegSize(header(600, 1800)), (600, 1800));
      expect(jpegSize(_png), isNull);
      expect(jpegSize(Uint8List.fromList([0xff, 0xd8])), isNull);
    });

    test('decoded by the side that fills the tile, never above the photo', () {
      // A landscape photo in an 84 x 108 tile at 3x: its height decides
      // (324 px tall means 432 px wide), not the tile's width (252).
      expect(coverDecodeWidth((2048, 1536), 84, 108, 3), 432);
      // A tall till slip: the width decides.
      expect(coverDecodeWidth((600, 1800), 84, 108, 3), 252);
      // A small photo is never enlarged in decoding.
      expect(coverDecodeWidth((200, 100), 84, 108, 3), 200);
      // Unknown: the tile's longer side.
      expect(coverDecodeWidth(null, 84, 108, 3), 324);
    });
  });
}
