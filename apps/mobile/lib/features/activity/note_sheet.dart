import 'package:flutter/services.dart' show TextEditingValue, TextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../../app/settings_frame.dart' show DestructiveButton;
import '../../app/snapshot.dart' show maxNoteLength;
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// [text] trimmed, null when blank: the note as it is saved (F5).
String? cleanNote(String text) {
  final t = text.trim();
  return t.isEmpty ? null : t;
}

/// Keeps what is typed to at most [maxNoteLength] characters, counted as
/// the ledger counts them (code points: an emoji is one). An edit that
/// would go over is refused whole, so a paste never leaves half a word or
/// half an emoji; an edit that does not make the text longer is always
/// taken, so a note already longer (from before F5, or two joined) can be
/// kept and shortened.
class NoteLengthFormatter extends TextInputFormatter {
  const NoteLengthFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final n = newValue.text.runes.length;
    return n <= maxNoteLength || n <= oldValue.text.runes.length ? newValue : oldValue;
  }
}

/// "42 / 500" under a note field (the note sheet's and the entry sheet's),
/// read as "42 of 500 characters"; follows [controller].
class NoteCounter extends StatelessWidget {
  const NoteCounter(this.controller, {super.key});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final used = value.text.runes.length;
        return Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text(
            '$used / $maxNoteLength',
            style: t.bodySmall?.copyWith(color: used > maxNoteLength ? c.negative : c.muted),
            semanticsLabel: '$used of $maxNoteLength characters',
          ),
        );
      },
    );
  }
}

/// The sheet to add the owner's note to a payment, or change or remove
/// [note] (F5). Completes with the note as it will be saved in a record
/// (`(null,)`: remove it), or null when closed without saving.
Future<(String?,)?> showNoteSheet(BuildContext context, {String? note}) =>
    showAppSheet<(String?,)>(context, builder: (_) => NoteSheet(note: note));

class NoteSheet extends StatefulWidget {
  const NoteSheet({super.key, this.note});
  final String? note;

  @override
  State<NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<NoteSheet> {
  late final _text = TextEditingController(text: widget.note ?? '');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String? get _clean => cleanNote(_text.text);

  /// Saving changes something: a new or changed note (an emptied one is
  /// "Remove").
  bool get _ready => _clean != null && _clean != widget.note;

  @override
  Widget build(BuildContext context) {
    final editing = widget.note != null;
    // The actions stay pinned under the text, so Save is always in reach
    // (large text, the keyboard up); the rest scrolls.
    return SheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.sm),
              children: [
                SheetHeader(
                  title: editing ? 'Edit note' : 'Add note',
                  subtitle: const Text('Only you see it. It stays with this payment.'),
                ),
                TextField(
                  key: const ValueKey('note-text'),
                  controller: _text,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 8,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: const [NoteLengthFormatter()],
                  decoration: const InputDecoration(hintText: 'What was it for?'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Space.xs),
                NoteCounter(_text, key: const ValueKey('note-count')),
              ],
            ),
          ),
          Padding(
            key: const ValueKey('note-actions'),
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (editing)
                  DestructiveButton(
                    key: const ValueKey('note-remove'),
                    onPressed: () => Navigator.of(context).pop((null,)),
                    label: 'Remove note',
                  )
                else
                  const SizedBox.shrink(),
                FilledButton(
                  key: const ValueKey('note-save'),
                  onPressed: _ready ? () => Navigator.of(context).pop((_clean,)) : null,
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
