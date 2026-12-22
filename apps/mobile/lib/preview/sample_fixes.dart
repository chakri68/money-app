import 'package:material_ui/material_ui.dart';

import '../app/message_fixes.dart';
import '../app/model_notes.dart';

/// "Something wrong?" in the preview: notes for the model are the
/// preview's (a faked job); "Show it the right words" says what the phone
/// does and, on Save, answers as if a format of six messages was learned.
/// No capture, no stored messages.
class SampleMessageFixes implements MessageFixes {
  SampleMessageFixes({this.notes});

  @override
  final ModelNotes? notes;

  @override
  bool canFix(String messageId) => true;

  @override
  Future<FormatFixed?> fixFormat(BuildContext context, String messageId) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Show it the right words'),
        content: const Text(
          'On the phone this opens the message: you mark its amount, payee and account, and messages like it '
          'are read that way.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Save (sample)')),
        ],
      ),
    );
    return saved == true ? const FormatFixed(messages: 6) : null;
  }
}
