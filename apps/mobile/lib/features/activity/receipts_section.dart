import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart' show PrivacyMode;
import '../../app/backup/backup_service.dart' show sizeLabel;
import '../../app/controls.dart';
import '../../app/motion.dart';
import '../../app/receipts.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import 'receipt_viewer.dart';

/// Receipts on a payment's sheet (T19): thumbnails (decrypted in memory,
/// drawn small; covered in privacy mode), those being added (from the
/// `receipts` job's saved state), those that could not be added, and "Add"
/// (camera, photos, a file). A tap opens the viewer; Remove there takes one
/// off, with Undo here while the sheet is open (a snackbar would sit under
/// the sheet).
class ReceiptsSection extends StatefulWidget {
  const ReceiptsSection({super.key, required this.txnId, required this.actions, this.onSplitByItems});
  final String txnId;
  final ReceiptActions actions;

  /// "Split by items" (F2) with the receipts on this phone; null: not
  /// offered (no splits here, a credit or transfer).
  final void Function(List<ReceiptRef> receipts)? onSplitByItems;

  @override
  State<ReceiptsSection> createState() => _ReceiptsSectionState();
}

class _ReceiptsSectionState extends State<ReceiptsSection> {
  PaymentReceipts? _state;
  var _failed = false;
  var _busy = false;
  String? _note;
  RemovedReceipt? _removed;
  Timer? _poll;

  /// Thumbnails' bytes, read once per sheet (in memory only). The sheet
  /// looks at the `receipts` job's saved records every [Motion.poll] while
  /// one is being added (the ledger only once one is done).
  final _bytes = <String, Future<Uint8List>>{};

  ReceiptActions get _a => widget.actions;

  @override
  void initState() {
    super.initState();
    _a.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(ReceiptsSection old) {
    super.didUpdateWidget(old);
    if (old.actions != widget.actions) {
      old.actions.removeListener(_load);
      widget.actions.addListener(_load);
    }
  }

  @override
  void dispose() {
    _a.removeListener(_load);
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await _a.receipts(widget.txnId);
      if (!mounted) return;
      setState(() {
        _state = s;
        _failed = false;
      });
      if (s.waiting.isNotEmpty) {
        _poll ??= Timer.periodic(Motion.poll, (_) => _check());
      } else {
        _poll?.cancel();
        _poll = null;
      }
    } on Object catch (e) {
      debugPrint('Receipts not loaded: ${e.runtimeType}');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// While one is being added: the saved imports only; all again once the
  /// job moved on.
  Future<void> _check() async {
    final before = _state?.importing ?? const <ReceiptImport>[];
    try {
      final now = await _a.importing(widget.txnId);
      String sig(List<ReceiptImport> l) => [for (final i in l) '${i.id}:${i.problem?.name}'].join(',');
      if (sig(now) != sig(before)) await _load();
    } on Object catch (e) {
      debugPrint('Receipt imports not read: ${e.runtimeType}');
    }
  }

  Future<Uint8List> _read(ReceiptRef r) => _bytes.putIfAbsent(r.hash, () => _a.bytes(r));

  Future<void> _add() async {
    final source = await showAddReceiptSheet(context);
    if (source == null || !mounted) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await _a.add(widget.txnId, source);
    } on ReceiptPickFailed catch (e) {
      if (mounted) {
        setState(
          () => _note = e.source == ReceiptSource.camera ? 'No camera app to take it with.' : 'No app to pick it with.',
        );
      }
    } on Object catch (e) {
      debugPrint('Receipt pick failed: ${e.runtimeType}');
      if (mounted) setState(() => _note = "Couldn't add the receipt. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<void> _open(int index) async {
    final attached = _state?.attached ?? const <ReceiptRef>[];
    final action = await showReceiptViewer(context, receipts: attached, initial: index, actions: _a, read: _read);
    if (action case ViewerRemove(:final receipt)) await _remove(receipt);
  }

  Future<void> _remove(ReceiptRef r) async {
    setState(() => _busy = true);
    try {
      final removed = await _a.remove(widget.txnId, r);
      if (mounted) setState(() => _removed = removed);
    } on Object catch (e) {
      debugPrint('Receipt not removed: ${e.runtimeType}');
      if (mounted) setState(() => _note = "Couldn't remove it. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<void> _undo() async {
    final removed = _removed;
    if (removed == null) return;
    setState(() => _busy = true);
    try {
      final ok = await _a.undoRemove(removed);
      if (mounted) setState(() => _note = ok ? null : "Couldn't put it back: it changed since.");
    } on Object catch (e) {
      debugPrint('Receipt undo failed: ${e.runtimeType}');
      if (mounted) setState(() => _note = "Couldn't put it back. Try again.");
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _removed = null;
        });
      }
      await _load();
    }
  }

  Future<void> _dismiss(ReceiptImport i) async {
    try {
      await _a.dismiss(i);
    } on Object catch (e) {
      debugPrint('Receipt import not dismissed: ${e.runtimeType}');
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final s = _state;
    final notices = <Widget>[
      for (final f in s?.failed ?? const <ReceiptImport>[])
        ListRow(
          key: ValueKey('receipt-failed-${f.id}'),
          leading: Icon(Icons.error_outline, size: Sizes.icon, color: c.negative),
          title: f.problem!.message,
          trailing: TextButton(onPressed: () => _dismiss(f), child: const Text('Dismiss')),
        ),
      if (_removed != null)
        ListRow(
          key: const ValueKey('receipt-removed'),
          leading: Icon(Icons.delete_outline, size: Sizes.icon, color: c.muted),
          title: 'Receipt removed',
          subtitle: 'Kept for a week in case you change your mind.',
          trailing: TextButton(onPressed: _busy ? null : _undo, child: const Text('Undo')),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Receipts',
          action: s == null || s.isEmpty
              ? null
              : TextButton.icon(
                  key: const ValueKey('receipt-add'),
                  onPressed: _busy ? null : _add,
                  icon: const Icon(Icons.add_a_photo_outlined, size: Sizes.iconSmall),
                  label: const Text('Add'),
                ),
        ),
        if (_failed && s == null)
          GroupedRows(
            children: [
              ListRow(
                title: "Couldn't load the receipts.",
                trailing: TextButton(onPressed: _load, child: const Text('Retry')),
              ),
            ],
          )
        else if (s == null)
          const SizedBox(height: Sizes.receiptThumbHeight)
        else if (s.isEmpty)
          GroupedRows(
            children: [
              ListRow(
                key: const ValueKey('receipt-empty'),
                leading: IconDisc(Icons.receipt_long_outlined, size: Sizes.discSmall),
                title: 'Add a receipt',
                subtitle: 'A photo or PDF of the bill, kept encrypted on this phone.',
                trailing: Icon(Icons.add, color: c.accent),
                onTap: _busy ? null : _add,
              ),
            ],
          )
        else if (s.attached.isNotEmpty || s.waiting.isNotEmpty)
          Surface(
            radius: Radii.card,
            padding: const EdgeInsets.all(Space.md),
            child: SizedBox(
              height: Sizes.receiptThumbHeight,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final (i, r) in s.attached.indexed) ...[
                    if (i > 0) const SizedBox(width: Space.sm),
                    ReceiptThumb(key: ValueKey('receipt-thumb-$i'), receipt: r, read: _read, onTap: () => _open(i)),
                  ],
                  for (final (i, _) in s.waiting.indexed) ...[
                    if (s.attached.isNotEmpty || i > 0) const SizedBox(width: Space.sm),
                    const _Adding(),
                  ],
                ],
              ),
            ),
          ),
        if ((widget.onSplitByItems, s?.attached.where((r) => !r.missing).toList()) case (final split?, final here?)
            when here.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TonalButton(
              key: const ValueKey('receipt-split-items'),
              onPressed: () => split(here),
              icon: Icons.receipt_long_outlined,
              label: 'Split by items',
            ),
          ),
        ],
        if (notices.isNotEmpty) ...[
          if (s != null && !s.isEmpty && (s.attached.isNotEmpty || s.waiting.isNotEmpty))
            const SizedBox(height: Space.sm),
          GroupedRows(children: notices),
        ],
        if (_note case final note?) ...[
          const SizedBox(height: Space.sm),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xs),
            child: Text(
              note,
              key: const ValueKey('receipt-note'),
              style: t.bodySmall?.copyWith(color: c.negative),
            ),
          ),
        ],
      ],
    );
  }
}

/// One receipt's thumbnail: the photo (decrypted in memory, decoded at the
/// thumbnail's size), a PDF's mark, or "not on this phone". While privacy
/// mode is on it is covered and not even read (no blur layer: PERF-1).
class ReceiptThumb extends StatelessWidget {
  const ReceiptThumb({
    super.key,
    required this.receipt,
    required this.read,
    this.onTap,
    this.width = Sizes.receiptThumbWidth,
    this.height = Sizes.receiptThumbHeight,
  });
  final ReceiptRef receipt;
  final Future<Uint8List> Function(ReceiptRef) read;
  final VoidCallback? onTap;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    final hidden = PrivacyMode.of(context)?.value ?? false;
    Widget label(IconData icon, String text) => Padding(
      padding: const EdgeInsets.all(Space.xs),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: c.muted, size: Sizes.icon),
          const SizedBox(height: Space.xs),
          Flexible(
            child: Text(
              text,
              style: t.labelSmall?.copyWith(color: c.muted),
              textAlign: TextAlign.center,
              overflow: TextOverflow.fade,
            ),
          ),
        ],
      ),
    );
    final Widget content;
    var fill = fillOn(context);
    if (receipt.missing) {
      content = label(Icons.cloud_off_outlined, 'Not on\nthis phone');
    } else if (hidden) {
      fill = c.coverFill(c.muted);
      content = label(Icons.visibility_off_outlined, 'Hidden');
    } else if (receipt.isPdf) {
      content = label(Icons.picture_as_pdf_outlined, 'PDF\n${sizeLabel(receipt.size)}');
    } else {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      content = FutureBuilder<Uint8List>(
        future: read(receipt),
        builder: (context, snap) {
          if (snap.hasError) return label(Icons.broken_image_outlined, "Can't\nshow it");
          final bytes = snap.data;
          // Still being decrypted: a still mark (no spinner on every thumbnail).
          if (bytes == null) {
            return Center(child: Icon(Icons.image_outlined, color: c.faint, size: Sizes.icon));
          }
          return Image.memory(
            bytes,
            fit: BoxFit.cover,
            // Decoded at the thumbnail's size (not the photo's 2048 px), by
            // the side that fills the tile, so `cover` never enlarges it.
            cacheWidth: coverDecodeWidth(jpegSize(bytes), width, height, dpr),
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => label(Icons.broken_image_outlined, "Can't\nshow it"),
          );
        },
      );
    }
    return Semantics(
      button: onTap != null,
      label: hidden ? 'Receipt, hidden' : (receipt.isPdf ? 'PDF receipt' : 'Receipt photo'),
      child: SizedBox(
        width: width,
        height: height,
        child: Material(
          color: fill,
          borderRadius: BorderRadius.circular(Radii.tile),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, child: content),
        ),
      ),
    );
  }
}

/// A receipt being added (the job runs).
class _Adding extends StatelessWidget {
  const _Adding();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      key: const ValueKey('receipt-adding'),
      width: Sizes.receiptThumbWidth,
      height: Sizes.receiptThumbHeight,
      child: Material(
        color: fillOn(context),
        borderRadius: BorderRadius.circular(Radii.tile),
        child: Padding(
          padding: const EdgeInsets.all(Space.sm),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox.square(dimension: Sizes.icon, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(height: Space.sm),
              Flexible(
                child: Text(
                  'Adding…',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.muted),
                  overflow: TextOverflow.fade,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Add a receipt": where to take it from. Null when closed.
Future<ReceiptSource?> showAddReceiptSheet(BuildContext context) =>
    showAppSheet<ReceiptSource>(context, builder: (context) => const AddReceiptSheet());

/// The choices of "Add a receipt" (also shown by the preview).
class AddReceiptSheet extends StatelessWidget {
  const AddReceiptSheet({super.key});

  static const _icons = {
    ReceiptSource.camera: Icons.photo_camera_outlined,
    ReceiptSource.photos: Icons.photo_library_outlined,
    ReceiptSource.file: Icons.description_outlined,
  };

  @override
  Widget build(BuildContext context) => SheetFrame(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeader(
            title: 'Add a receipt',
            subtitle: Text(
              'Photos are made smaller and their location is removed. Everything is kept encrypted on this phone.',
            ),
          ),
          GroupedRows(
            indent: Sizes.discSmall + Space.md,
            children: [
              for (final s in ReceiptSource.values)
                ListRow(
                  key: ValueKey('receipt-source-${s.name}'),
                  leading: IconDisc(_icons[s]!, size: Sizes.discSmall),
                  title: s.label,
                  subtitle: s.detail,
                  trailing: Icon(Icons.chevron_right, color: AppColors.of(context).faint),
                  onTap: () => Navigator.of(context).pop(s),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
