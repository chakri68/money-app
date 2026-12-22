import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// The longest name the owner gives a payee.
const maxPayeeName = 60;

/// The sheet to name a payee: every payment [to or from] them shows the
/// name. [name] is the name shown now; [given] the one the owner gave, if
/// any ("Use the app's name" forgets it). Completes with the name to save
/// (`(null,)`: forget the given one), or null when closed without saving.
Future<(String?,)?> showRenameSheet(
  BuildContext context, {
  required String name,
  String? given,
  required String about,
}) => showAppSheet<(String?,)>(
  context,
  builder: (_) => RenameSheet(name: name, given: given, about: about),
);

class RenameSheet extends StatefulWidget {
  const RenameSheet({super.key, required this.name, this.given, required this.about});
  final String name;
  final String? given;

  /// Which payments show the name ("Every payment to them shows this name.").
  final String about;

  @override
  State<RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<RenameSheet> {
  late final _text = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _clean => _text.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Saving changes something: a name, not the one shown now.
  bool get _ready => _clean.isNotEmpty && _clean != widget.name;

  @override
  Widget build(BuildContext context) {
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
                  title: 'Name',
                  subtitle: Text(widget.about),
                ),
                TextField(
                  key: const ValueKey('rename-text'),
                  controller: _text,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [LengthLimitingTextInputFormatter(maxPayeeName)],
                  decoration: const InputDecoration(labelText: 'Name'),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) {
                    if (_ready) Navigator.of(context).pop((_clean,));
                  },
                ),
              ],
            ),
          ),
          Padding(
            key: const ValueKey('rename-actions'),
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (widget.given != null)
                  TextButton(
                    key: const ValueKey('rename-reset'),
                    onPressed: () => Navigator.of(context).pop((null,)),
                    child: const Text("Use the app's name"),
                  )
                else
                  const SizedBox.shrink(),
                FilledButton(
                  key: const ValueKey('rename-save'),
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
