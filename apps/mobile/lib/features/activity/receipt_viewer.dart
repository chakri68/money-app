import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart' show PrivacyMode;
import '../../app/controls.dart';
import '../../app/receipts.dart';
import '../../app/theme.dart';
import '../../app/studio.dart';

/// What the owner asked for in the viewer.
sealed class ViewerAction {
  const ViewerAction();
}

/// Take [receipt] off the payment (the sheet does it, with Undo).
class ViewerRemove extends ViewerAction {
  const ViewerRemove(this.receipt);
  final ReceiptRef receipt;
}

/// The full-screen receipt viewer over a payment's sheet (T19): one page
/// per receipt on a dark scrim, pinch to zoom, a PDF's pages drawn by the
/// platform one by one. Share (on tap only) and Remove sit in its top bar.
/// While privacy mode is on a receipt stays covered (not even read) until
/// "Show" is tapped, for this viewer only.
Future<ViewerAction?> showReceiptViewer(
  BuildContext context, {
  required List<ReceiptRef> receipts,
  required int initial,
  required ReceiptActions actions,
  Future<Uint8List> Function(ReceiptRef)? read,
}) {
  final privacy = PrivacyMode.of(context);
  return Navigator.of(context).push<ViewerAction>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) {
        final viewer = ReceiptViewer(receipts: receipts, initial: initial, actions: actions, read: read);
        return privacy == null ? viewer : PrivacyMode(notifier: privacy, child: viewer);
      },
    ),
  );
}

class ReceiptViewer extends StatefulWidget {
  const ReceiptViewer({super.key, required this.receipts, required this.initial, required this.actions, this.read});
  final List<ReceiptRef> receipts;
  final int initial;
  final ReceiptActions actions;

  /// Reads a receipt's bytes (the sheet's, so thumbnails are not read twice).
  final Future<Uint8List> Function(ReceiptRef)? read;

  @override
  State<ReceiptViewer> createState() => _ReceiptViewerState();
}

class _ReceiptViewerState extends State<ReceiptViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late var _index = widget.initial;
  var _shown = false;
  var _sharing = false;
  String? _note;

  ReceiptRef get _current => widget.receipts[_index];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<Uint8List> _read(ReceiptRef r) => (widget.read ?? widget.actions.bytes)(r);

  Future<void> _share() async {
    setState(() {
      _sharing = true;
      _note = null;
    });
    try {
      await widget.actions.share(_current);
    } on Object catch (e) {
      debugPrint('Receipt not shared: ${e.runtimeType}');
      if (mounted) setState(() => _note = "Couldn't share it.");
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    final hidden = (PrivacyMode.of(context)?.value ?? false) && !_shown;
    final current = _current;
    final many = widget.receipts.length > 1;
    final onScrim = t.titleMedium?.copyWith(color: c.onScrim);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppColors.dark.systemBars,
      child: Scaffold(
        backgroundColor: c.scrim,
        appBar: AppBar(
          backgroundColor: c.scrim,
          surfaceTintColor: c.scrim,
          foregroundColor: c.onScrim,
          systemOverlayStyle: AppColors.dark.systemBars,
          leading: IconButton(
            key: const ValueKey('receipt-viewer-close'),
            tooltip: 'Close',
            color: c.onScrim,
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(many ? 'Receipt ${_index + 1} of ${widget.receipts.length}' : 'Receipt', style: onScrim),
          actions: [
            IconButton(
              key: const ValueKey('receipt-share'),
              tooltip: 'Share',
              color: c.onScrim,
              icon: const Icon(Icons.ios_share),
              onPressed: _sharing || current.missing || hidden ? null : _share,
            ),
            IconButton(
              key: const ValueKey('receipt-remove'),
              tooltip: 'Remove from this payment',
              color: c.onScrim,
              icon: const Icon(Icons.delete_outline),
              onPressed: () => Navigator.of(context).pop(ViewerRemove(current)),
            ),
            const SizedBox(width: Space.xs),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: widget.receipts.length,
                onPageChanged: (i) => setState(() {
                  _index = i;
                  _note = null;
                }),
                itemBuilder: (context, i) {
                  final r = widget.receipts[i];
                  if (r.missing) {
                    return const _Message(
                      icon: Icons.cloud_off_outlined,
                      title: 'Not on this phone',
                      detail: 'This receipt came from a backup made without receipts.',
                    );
                  }
                  if (hidden) {
                    return _Covered(onShow: () => setState(() => _shown = true));
                  }
                  if (r.isPdf) return _PdfPages(key: ValueKey('pdf-${r.hash}'), receipt: r, actions: widget.actions);
                  return _Photo(key: ValueKey('photo-${r.hash}'), bytes: _read(r));
                },
              ),
            ),
            if (_note case final note?)
              Padding(
                padding: const EdgeInsets.all(Space.lg),
                child: Text(note, style: t.bodySmall?.copyWith(color: c.onScrim)),
              ),
          ],
        ),
      ),
    );
  }
}

/// A receipt kept covered while privacy mode is on.
class _Covered extends StatelessWidget {
  const _Covered({required this.onShow});
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.visibility_off_outlined, color: c.onScrim, size: Sizes.control),
            const SizedBox(height: Space.lg),
            Text(
              'Hidden while privacy mode is on',
              style: t.titleMedium?.copyWith(color: c.onScrim),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Space.lg),
            TonalButton(
              key: const ValueKey('receipt-show'),
              onPressed: onShow,
              icon: Icons.visibility_outlined,
              label: 'Show',
            ),
          ],
        ),
      ),
    );
  }
}

/// A photo, zoomable.
class _Photo extends StatelessWidget {
  const _Photo({super.key, required this.bytes});
  final Future<Uint8List> bytes;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes,
    builder: (context, snap) {
      if (snap.hasError) return const _Unreadable();
      final data = snap.data;
      if (data == null) return const _Waiting();
      return LayoutBuilder(
        builder: (context, box) => InteractiveViewer(
          maxScale: Sizes.maxZoom,
          child: Center(
            child: Image.memory(
              data,
              fit: BoxFit.contain,
              // Decoded no wider than the screen draws it (zoom stays sharp
              // enough; a full-size photo is not held in memory).
              cacheWidth: (box.maxWidth * MediaQuery.devicePixelRatioOf(context) * receiptViewerDecodeFactor)
                  .round()
                  .clamp(1, receiptMaxPixels),
              errorBuilder: (_, _, _) => const _Unreadable(),
            ),
          ),
        ),
      );
    },
  );
}

/// A PDF's pages, drawn as they scroll into view, zoomable together.
class _PdfPages extends StatefulWidget {
  const _PdfPages({super.key, required this.receipt, required this.actions});
  final ReceiptRef receipt;
  final ReceiptActions actions;

  @override
  State<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends State<_PdfPages> {
  late final Future<ReceiptPdf> _pdf = widget.actions.openPdf(widget.receipt);
  final _drawn = <int, Future<Uint8List>>{};

  @override
  void dispose() {
    unawaited(_pdf.then((p) => p.close(), onError: (_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ReceiptPdf>(
    future: _pdf,
    builder: (context, snap) {
      if (snap.hasError) return const _Unreadable();
      final pdf = snap.data;
      if (pdf == null) return const _Waiting();
      return LayoutBuilder(
        builder: (context, box) {
          final width = (box.maxWidth * MediaQuery.devicePixelRatioOf(context)).round().clamp(
            receiptMinPagePixels,
            receiptMaxPixels,
          );
          return InteractiveViewer(
            maxScale: Sizes.maxZoom,
            child: ListView.separated(
              padding: const EdgeInsets.all(Space.lg),
              itemCount: pdf.pages,
              separatorBuilder: (_, _) => const SizedBox(height: Space.md),
              itemBuilder: (context, i) => FutureBuilder<Uint8List>(
                future: _drawn.putIfAbsent(i, () => pdf.page(i, width)),
                builder: (context, page) {
                  if (page.hasError) return const AspectRatio(aspectRatio: Sizes.pageAspect, child: _Unreadable());
                  final png = page.data;
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.bar),
                    child: png == null
                        ? const AspectRatio(aspectRatio: Sizes.pageAspect, child: _Waiting())
                        : Image.memory(png, fit: BoxFit.fitWidth),
                  );
                },
              ),
            ),
          );
        },
      );
    },
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Center(child: BreatheIndicator(ink: c.onScrim, surface: c.scrim));
  }
}

class _Unreadable extends StatelessWidget {
  const _Unreadable();

  @override
  Widget build(BuildContext context) => const _Message(
    icon: Icons.broken_image_outlined,
    title: "Can't show this receipt",
    detail: 'Its file is damaged or missing on this phone.',
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: c.onScrim, size: Sizes.control),
            const SizedBox(height: Space.lg),
            Text(
              title,
              style: t.titleMedium?.copyWith(color: c.onScrim),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Space.xs),
            Text(
              detail,
              style: t.bodyMedium?.copyWith(color: c.onScrimMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
