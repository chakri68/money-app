import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/message_fixes.dart';
import '../../app/model_notes.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../model_notes/model_notes_page.dart' show showModelNoteSheet;

/// "What's off?" (or, from Delete, "Why delete it?"): the plain choices for
/// fixing a payment or a message, one vocabulary on the payment sheet and
/// Review. Completes with the choice, or null when closed; the caller acts
/// on it.
Future<OffChoice?> showWhatsOffSheet(BuildContext context, {required List<OffChoice> choices, bool deleting = false}) =>
    showAppSheet<OffChoice>(
      context,
      builder: (_) => WhatsOffSheet(choices: choices, deleting: deleting),
    );

class WhatsOffSheet extends StatelessWidget {
  const WhatsOffSheet({super.key, required this.choices, this.deleting = false});
  final List<OffChoice> choices;

  /// Opened from Delete: "Why delete it?", and wrong details go to fixing.
  final bool deleting;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return SheetFrame(
      child: ListView(
        key: const ValueKey('whats-off'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xxl),
        children: [
          SheetHeader(
            title: deleting ? 'Why delete it?' : "What's off?",
            subtitle: Text(deleting ? 'Pick a reason.' : 'Pick what needs fixing.'),
          ),
          GroupedRows(
            indent: Sizes.icon + Space.md,
            children: [
              for (final choice in choices)
                OffChoiceRow(
                  key: ValueKey('off-${choice.name}'),
                  icon: choice.icon,
                  title: deleting && choice == OffChoice.wrongDetails ? 'Wrong details' : choice.label,
                  detail: deleting && choice == OffChoice.wrongDetails ? 'Fix it instead of deleting it' : choice.detail,
                  onTap: () => Navigator.of(context).pop(choice),
                ),
            ],
          ),
          if (deleting)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xs, Space.md, Space.xs, 0),
              child: Text(
                'The payment is hidden, not erased. You can undo it right after.',
                style: t.bodySmall?.copyWith(color: c.muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// Which payments a change is for (tester feedback wave 2): this one,
/// every payment with its payee (earlier and new), or new ones only.
enum FixScope { thisOne, all, future }

/// After a change is picked (a name, a category, "Not a payment"): which
/// payments it is for. [change] says what was picked ("Category: Food");
/// [payee] is who they are with. Completes with the scope, or null when
/// closed (nothing changes).
Future<FixScope?> showScopeSheet(
  BuildContext context, {
  required String change,
  required String payee,
  required bool credit,
}) => showAppSheet<FixScope>(
  context,
  builder: (context) {
    final toThem = credit ? 'from' : 'to';
    return SheetFrame(
      child: ListView(
        key: const ValueKey('scope-sheet'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xxl),
        children: [
          SheetHeader(title: 'Which payments?', subtitle: Text(change)),
          GroupedRows(
            indent: Sizes.icon + Space.md,
            children: [
              OffChoiceRow(
                key: const ValueKey('scope-thisOne'),
                icon: Icons.looks_one_outlined,
                title: 'Only this payment',
                detail: 'Other payments $toThem $payee stay as they are',
                onTap: () => Navigator.of(context).pop(FixScope.thisOne),
              ),
              OffChoiceRow(
                key: const ValueKey('scope-all'),
                icon: Icons.select_all,
                title: 'All payments $toThem $payee',
                detail: 'Earlier ones and new ones',
                onTap: () => Navigator.of(context).pop(FixScope.all),
              ),
              OffChoiceRow(
                key: const ValueKey('scope-future'),
                icon: Icons.update,
                title: 'This one and new ones',
                detail: 'Earlier payments $toThem $payee stay as they are',
                onTap: () => Navigator.of(context).pop(FixScope.future),
              ),
            ],
          ),
        ],
      ),
    );
  },
);

/// One choice: an icon, what it is and what it does. The whole row is the
/// button ([PressableRow]).
class OffChoiceRow extends StatelessWidget {
  const OffChoiceRow({super.key, required this.icon, required this.title, required this.detail, required this.onTap});
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return PressableRow(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: Sizes.icon, color: c.accent),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                Text(detail, style: t.bodySmall?.copyWith(color: c.muted)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, size: Sizes.icon, color: c.muted),
        ],
      ),
    );
  }
}

/// "Same payment as…": the payments [txn] may duplicate. Completes with
/// `(that payment,)`, `(null,)` for "None of these: hide it", or null when
/// closed.
Future<(Txn?,)?> showDuplicatePicker(BuildContext context, List<Txn> candidates) => showAppSheet<(Txn?,)>(
  context,
  builder: (context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return SheetFrame(
      child: ListView(
        key: const ValueKey('duplicate-picker'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xxl),
        children: [
          SheetHeader(
            title: 'Same payment as…',
            subtitle: Text(
              candidates.isEmpty
                  ? 'No other payment with this amount around this date.'
                  : 'Pick the payment this one repeats. Only one of them is counted.',
            ),
          ),
          if (candidates.isNotEmpty)
            GroupedRows(
              children: [
                for (final x in candidates)
                  _CandidateRow(x, key: ValueKey('dup-${x.id}'), onTap: () => Navigator.of(context).pop((x,))),
              ],
            ),
          const SizedBox(height: Space.lg),
          TonalButton(
            key: const ValueKey('dup-hide'),
            expand: true,
            icon: Icons.visibility_off_outlined,
            label: candidates.isEmpty ? 'Hide it' : 'None of these: hide it',
            onPressed: () => Navigator.of(context).pop((null,)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, 0),
            child: Text(
              "Hidden payments don't come back when messages are read again.",
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ),
        ],
      ),
    );
  },
);

class _CandidateRow extends StatelessWidget {
  const _CandidateRow(this.txn, {super.key, required this.onTap});
  final Txn txn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final when = '${txn.at.day}/${txn.at.month} ${txn.at.hour.toString().padLeft(2, '0')}:${txn.at.minute.toString().padLeft(2, '0')}';
    return PressableRow(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txn.title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text([when, ?txn.account].join(' · '), style: t.bodySmall?.copyWith(color: c.muted)),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          Amount(txn.amountMinor, credit: txn.credit, signed: txn.credit, style: t.bodyMedium),
        ],
      ),
    );
  }
}

/// A row that is a button: at least [Sizes.target] tall, no ripple or
/// highlight ([Pressable]: it dims while pressed).
class PressableRow extends StatelessWidget {
  const PressableRow({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.target + Space.sm),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: Space.md), child: child),
    ),
  );
}

/// "Tell the AI": a note for the model (F3) started from [prefill], added
/// to the saved notes, then recent messages read again with them (the
/// read job, ADR-002): only those that mention [about] (the payee's names;
/// [aboutName] says whose), else every one. Completes with what to tell the
/// owner, or null when they closed the note.
Future<String?> tellTheAi(
  BuildContext context,
  ModelNotes notes, {
  String prefill = '',
  Iterable<String?> about = const [],
  String? aboutName,
}) async {
  final List<String> saved;
  try {
    saved = await notes.saved();
  } on Object catch (e) {
    debugPrint('Notes unreadable: ${e.runtimeType}');
    return "Couldn't read your notes. Try again.";
  }
  if (!context.mounted) return null;
  final picked = await showModelNoteSheet(context, others: saved, prefill: prefill);
  final note = picked?.$1;
  if (note == null) return null;
  try {
    final kept = await notes.save([...saved, note]);
    if (!kept.any((k) => k.toLowerCase() == note.toLowerCase())) {
      return "Your notes are full. Make room under Settings → Notes for the model.";
    }
    final scoped = NotesReread.termsOf(about).isNotEmpty;
    return noteSaidFor(await notes.rereadRecent(about: about), about: scoped ? aboutName : null);
  } on Object catch (e) {
    debugPrint('Note not saved: ${e.runtimeType}');
    return "Couldn't save your note. Try again.";
  }
}

/// "Show it the right words" for [messageId]: what to tell the owner once
/// a format was saved, or null when nothing was.
Future<String?> fixTheFormat(BuildContext context, MessageFixes fixes, String messageId) async {
  try {
    return (await fixes.fixFormat(context, messageId))?.said;
  } on Object catch (e) {
    debugPrint('Format fix failed: ${e.runtimeType}');
    return "Couldn't open the message. Try again.";
  }
}
