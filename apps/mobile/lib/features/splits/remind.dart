import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/paybacks.dart';
import '../../app/people.dart';
import '../../app/person_sheet.dart';
import '../../app/prefs.dart';
import '../../app/reminders.dart';
import '../../app/share.dart';
import '../../app/settings_frame.dart';
import '../../app/shell.dart' show keepOnLink;
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import 'paybacks_card.dart';
import '../../app/studio.dart';

/// A person's sheet from the Splits tab (their row, or
/// `money://splits/<id>`): the people sheet (F7) with their balance on top
/// and, when they owe the owner, Remind ([showRemindSheet]); under it what
/// their payments settled and their payments to settle ([PaybacksCard], T13),
/// then [splits]: their group lines and split payments, each with Settle
/// (the Spaces tab's rows; owner 2026-12-24: the tab lists people only).
Future<PersonChange?> showSplitsPerson(
  BuildContext context, {
  required People people,
  required String name,
  PersonBalance? balance,
  Reminders? reminders,
  Paybacks? paybacks,
  List<Widget> splits = const [],
}) => showPersonSheet(
  context,
  people: people,
  name: name,
  lead: balance == null
      ? null
      : (context, person) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BalanceCard(balance: balance, person: person, reminders: reminders),
            if (paybacks != null && PaybacksCard.shows(balance)) ...[
              const SizedBox(height: Space.md),
              PaybacksCard(balance: balance, paybacks: paybacks),
            ],
            if (splits.isNotEmpty) PersonSplits(rows: splits),
          ],
        ),
);

/// A person's split payments and group lines on their sheet: "Splits",
/// then the rows on a raised card.
class PersonSplits extends StatelessWidget {
  const PersonSplits({super.key, required this.rows});
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('person-splits'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: Space.lg),
      const SectionTitle('Splits'),
      Surface(
        level: SurfaceLevel.raised,
        radius: Radii.tile,
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
        child: RowGroup(children: rows),
      ),
    ],
  );
}

/// A person's balance with the owner and, when they owe, Remind; under it,
/// when they were last reminded.
class BalanceCard extends StatefulWidget {
  const BalanceCard({super.key, required this.balance, required this.person, this.reminders});
  final PersonBalance balance;
  final KnownPerson person;

  /// Null: no Remind (the balance only).
  final Reminders? reminders;

  @override
  State<BalanceCard> createState() => _BalanceCardState();
}

class _BalanceCardState extends State<BalanceCard> {
  /// Reminded from this card (the snapshot catches up on reload).
  DateTime? _sent;

  Future<void> _remind() async {
    final reminders = widget.reminders!;
    final at = await showRemindSheet(context, reminders: reminders, balance: widget.balance, person: widget.person);
    if (at != null && mounted) setState(() => _sent = at);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final b = widget.balance;
    final owes = b.amountMinor > 0;
    final reminded = _sent ?? b.remindedAt;
    final now = widget.reminders?.now() ?? DateTime.now();
    return Surface(
      key: const ValueKey('person-balance'),
      level: SurfaceLevel.raised,
      radius: Radii.tile,
      padding: const EdgeInsets.all(Space.lg),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  owes
                      ? 'Owes you'
                      : b.amountMinor < 0
                      ? 'You owe'
                      : 'Settled up',
                  style: labelStyle(context),
                ),
                const SizedBox(height: Space.xxs),
                Amount(b.amountMinor.abs(), credit: owes, style: t.titleLarge),
                if (reminded != null && owes) ...[
                  const SizedBox(height: Space.xxs),
                  Text(remindedLabel(reminded, now), style: t.bodySmall?.copyWith(color: c.muted)),
                ],
              ],
            ),
          ),
          if (owes && widget.reminders != null)
            // The card's next step: primary (row actions elsewhere stay tonal).
            FilledButton.icon(
              key: const ValueKey('remind'),
              onPressed: _remind,
              icon: const Icon(Icons.notifications_active_outlined, size: Sizes.iconSmall),
              label: const Text('Remind'),
            ),
        ],
      ),
    );
  }
}

/// Composes a reminder for [person] ([balance]'s) and hands it to WhatsApp or
/// the share sheet. The first time, it asks for the owner's UPI id inline
/// ([PayToForm]). Completes with when the reminder was shared (null: not).
/// [choices], when given, are what it may ask for instead of [balance]'s
/// ([reminderChoices]): a group's settle-up line (T14).
Future<DateTime?> showRemindSheet(
  BuildContext context, {
  required Reminders reminders,
  required PersonBalance balance,
  required KnownPerson person,
  List<ReminderFor>? choices,
}) => showAppSheet<DateTime>(
  context,
  routeSettings: keepOnLink,
  builder: (_) => RemindSheet(reminders: reminders, balance: balance, person: person, choices: choices),
);

/// The reminder sheet ([showRemindSheet]).
class RemindSheet extends StatefulWidget {
  const RemindSheet({super.key, required this.reminders, required this.balance, required this.person, this.choices});
  final Reminders reminders;
  final PersonBalance balance;
  final KnownPerson person;

  /// What it may ask for; null: [reminderChoices] of [balance].
  final List<ReminderFor>? choices;

  @override
  State<RemindSheet> createState() => _RemindSheetState();
}

class _RemindSheetState extends State<RemindSheet> {
  var _loaded = false;
  PayTo? _payTo;

  /// The pay-link page (F6); null: `upi://` links.
  String? _page;

  /// Changing the UPI id ("Change"), or giving it the first time.
  var _editing = false;
  late final List<ReminderFor> _choices = widget.choices ?? reminderChoices(widget.balance);
  late ReminderFor? _chosen = _choices.firstOrNull;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    PayTo? payTo;
    String? page;
    try {
      payTo = await widget.reminders.payTo();
      page = await widget.reminders.payPage();
    } on Object catch (e) {
      debugPrint('Pay-to not read: ${e.runtimeType}');
    }
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _payTo = payTo;
      _page = page;
      _editing = payTo == null;
    });
  }

  Future<void> _send({required bool whatsApp}) async {
    final payTo = _payTo;
    final what = _chosen;
    if (payTo == null || what == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reminder = SplitReminder.build(to: widget.person.name, what: what, payTo: payTo, page: _page);
      final messenger = ScaffoldMessenger.maybeOf(context);
      final (via, at) = await widget.reminders.send(reminder, person: widget.person, whatsApp: whatsApp);
      if (whatsApp && via == SharedVia.shareSheet) {
        messenger?.showSnackBar(const SnackBar(content: Text("WhatsApp isn't installed. Pick an app to send it.")));
      }
      if (mounted) Navigator.of(context).pop(at);
    } on ShareUnavailable {
      if (mounted) setState(() => _error = "Couldn't open an app to send it from.");
    } on Object catch (e) {
      // The type only: never the text, the number or the UPI id.
      debugPrint('Reminder not shared: ${e.runtimeType}');
      if (mounted) setState(() => _error = "Couldn't share that. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final payTo = _payTo;
    final what = _chosen;
    final first = widget.person.name.trim().split(RegExp(r'\s+')).first;
    return SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(title: 'Remind $first'),
            if (!_loaded)
              Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: Center(child: StudioLoader(surface: AppColors.of(context).sheet)),
              )
            else if (_editing) ...[
              const SizedBox(height: Space.lg),
              PayToForm(
                initial: payTo,
                firstTime: payTo == null,
                save: (vpa, name) => widget.reminders.setPayTo(vpa, name: name),
                onSaved: (p) => setState(() {
                  _payTo = p;
                  _editing = false;
                }),
                onCancel: payTo == null ? null : () => setState(() => _editing = false),
              ),
            ] else if (payTo != null && what != null) ...[
              if (_choices.length > 1) ...[
                const SectionTitle('For'),
                Surface(
                  level: SurfaceLevel.raised,
                  radius: Radii.tile,
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: RowGroup(indent: Space.lg, children: [for (final ch in _choices) _choice(context, ch)]),
                ),
              ],
              const SectionTitle('Message'),
              Surface(
                key: const ValueKey('remind-message'),
                level: SurfaceLevel.raised,
                radius: Radii.tile,
                padding: const EdgeInsets.all(Space.lg),
                child: SelectableText(
                  SplitReminder.build(to: widget.person.name, what: what, payTo: payTo, page: _page).text,
                  style: t.bodyMedium,
                ),
              ),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Icon(Icons.account_balance_wallet_outlined, size: 16, color: c.muted),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      'Paid to ${payTo.vpa}',
                      style: t.bodySmall?.copyWith(color: c.muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => setState(() => _editing = true),
                    child: const Text('Change'),
                  ),
                ],
              ),
              if (_error case final e?) ...[
                const SizedBox(height: Space.xs),
                Text(e, style: t.bodySmall?.copyWith(color: c.negative)),
              ],
              const SizedBox(height: Space.md),
              if (widget.person.phone != null) ...[
                FilledButton.icon(
                  key: const ValueKey('remind-whatsapp'),
                  onPressed: _busy ? null : () => _send(whatsApp: true),
                  icon: const Icon(Icons.chat_outlined, size: 18),
                  label: const Text('Send on WhatsApp'),
                ),
                const SizedBox(height: Space.sm),
                TonalButton(
                  key: const ValueKey('remind-share'),
                  expand: true,
                  onPressed: _busy ? null : () => _send(whatsApp: false),
                  icon: Icons.share_outlined,
                  label: 'Other apps',
                ),
              ] else
                FilledButton.icon(
                  key: const ValueKey('remind-share'),
                  onPressed: _busy ? null : () => _send(whatsApp: false),
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('Share'),
                ),
              const SizedBox(height: Space.md),
              Text(
                'Nothing is sent until you send it from the app you pick.',
                style: t.bodySmall?.copyWith(color: c.muted),
                textAlign: TextAlign.center,
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Text('$first owes you nothing now.', style: t.bodyMedium?.copyWith(color: c.muted)),
              ),
          ],
        ),
      ),
    );
  }

  /// One thing to ask for: the whole balance or one payment's part.
  Widget _choice(BuildContext context, ReminderFor ch) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final on = ch == _chosen;
    return InkWell(
      key: ValueKey('remind-for-${ch.txnId ?? 'all'}'),
      onTap: _busy ? null : () => setState(() => _chosen = ch),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        child: Row(
          children: [
            Icon(
              on ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              size: 20,
              color: on ? c.accent : c.muted,
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                ch.whole ? 'Everything they owe' : ch.about,
                style: t.bodyMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: Space.sm),
            Amount(ch.amountMinor, paiseIfAny: true, style: t.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// Reminds everyone in [group] who owes the owner ([asks],
/// `Groups.asks`) in one message (F6, [GroupReminder]): each member's own
/// amount and pay link, handed to WhatsApp's chat picker (the owner picks
/// the group's chat; apps cannot name a group) or the share sheet. The
/// first time, it asks for the owner's UPI id inline ([PayToForm]).
/// Completes with when it was shared (null: not); each member is then
/// remembered as reminded. Members whose amount is netted against other
/// dealings with the owner are not in the message (the group would learn
/// of them, F6 review I4): they are listed with [remindOne], which reminds
/// them on their own.
Future<DateTime?> showGroupRemindSheet(
  BuildContext context, {
  required Reminders reminders,
  required String group,
  required List<GroupAsk> asks,
  Future<void> Function(GroupAsk ask)? remindOne,
}) => showAppSheet<DateTime>(
  context,
  routeSettings: keepOnLink,
  builder: (_) => GroupRemindSheet(reminders: reminders, group: group, asks: asks, remindOne: remindOne),
);

/// The group reminder sheet ([showGroupRemindSheet]).
class GroupRemindSheet extends StatefulWidget {
  const GroupRemindSheet({super.key, required this.reminders, required this.group, required this.asks, this.remindOne});
  final Reminders reminders;
  final String group;
  final List<GroupAsk> asks;

  /// Reminds one member on their own (their per-person Remind); null: the
  /// members left out are only named.
  final Future<void> Function(GroupAsk ask)? remindOne;

  @override
  State<GroupRemindSheet> createState() => _GroupRemindSheetState();
}

class _GroupRemindSheetState extends State<GroupRemindSheet> {
  var _loaded = false;
  PayTo? _payTo;
  String? _page;
  var _editing = false;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    PayTo? payTo;
    String? page;
    try {
      payTo = await widget.reminders.payTo();
      page = await widget.reminders.payPage();
    } on Object catch (e) {
      debugPrint('Pay-to not read: ${e.runtimeType}');
    }
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _payTo = payTo;
      _page = page;
      _editing = payTo == null;
    });
  }

  GroupReminder? _reminder(PayTo payTo) =>
      GroupReminder.build(group: widget.group, asks: widget.asks, payTo: payTo, page: _page);

  Future<void> _send({required bool whatsApp}) async {
    final payTo = _payTo;
    final reminder = payTo == null ? null : _reminder(payTo);
    if (reminder == null || reminder.tooLong) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final (via, at) = await widget.reminders.sendGroup(reminder, whatsApp: whatsApp);
      if (whatsApp && via == SharedVia.shareSheet) {
        messenger?.showSnackBar(const SnackBar(content: Text("WhatsApp isn't installed. Pick an app to send it.")));
      }
      if (mounted) Navigator.of(context).pop(at);
    } on ShareUnavailable {
      if (mounted) setState(() => _error = "Couldn't open an app to send it from.");
    } on Object catch (e) {
      // The type only: never the text, the names or the UPI id.
      debugPrint('Group reminder not shared: ${e.runtimeType}');
      if (mounted) setState(() => _error = "Couldn't share that. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final payTo = _payTo;
    final reminder = payTo == null ? null : _reminder(payTo);
    final apart = GroupReminder.apart(widget.asks);
    final tooLong = reminder?.tooLong ?? false;
    return SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(title: 'Remind the group'),
            if (!_loaded)
              Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: Center(child: StudioLoader(surface: AppColors.of(context).sheet)),
              )
            else if (_editing) ...[
              const SizedBox(height: Space.lg),
              PayToForm(
                initial: payTo,
                firstTime: payTo == null,
                save: (vpa, name) => widget.reminders.setPayTo(vpa, name: name),
                onSaved: (p) => setState(() {
                  _payTo = p;
                  _editing = false;
                }),
                onCancel: payTo == null ? null : () => setState(() => _editing = false),
              ),
            ] else if (payTo != null && reminder != null) ...[
              ..._apart(context, apart),
              const SectionTitle('Message'),
              Surface(
                key: const ValueKey('group-remind-message'),
                level: SurfaceLevel.raised,
                radius: Radii.tile,
                padding: const EdgeInsets.all(Space.lg),
                child: SelectableText(reminder.text, style: t.bodyMedium),
              ),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Icon(Icons.account_balance_wallet_outlined, size: Sizes.iconSmall, color: c.muted),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      'Paid to ${payTo.vpa}',
                      style: t.bodySmall?.copyWith(color: c.muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => setState(() => _editing = true),
                    child: const Text('Change'),
                  ),
                ],
              ),
              if (tooLong) ...[
                const SizedBox(height: Space.xs),
                Text(
                  'Too long for one message (${reminder.text.length} characters, '
                  '${GroupReminder.maxText} at most). Remind some of them on their own.',
                  key: const ValueKey('group-remind-too-long'),
                  style: t.bodySmall?.copyWith(color: c.negative),
                ),
              ],
              if (_error case final e?) ...[
                const SizedBox(height: Space.xs),
                Text(e, style: t.bodySmall?.copyWith(color: c.negative)),
              ],
              const SizedBox(height: Space.md),
              FilledButton.icon(
                key: const ValueKey('group-remind-whatsapp'),
                onPressed: _busy || tooLong ? null : () => _send(whatsApp: true),
                icon: const Icon(Icons.chat_outlined, size: Sizes.iconSmall),
                label: const Text('Send on WhatsApp'),
              ),
              const SizedBox(height: Space.sm),
              TonalButton(
                key: const ValueKey('group-remind-share'),
                expand: true,
                onPressed: _busy || tooLong ? null : () => _send(whatsApp: false),
                icon: Icons.share_outlined,
                label: 'Other apps',
              ),
              const SizedBox(height: Space.md),
              Text(
                "Pick the group's chat in WhatsApp. Nothing is sent until you send it from there.",
                style: t.bodySmall?.copyWith(color: c.muted),
                textAlign: TextAlign.center,
              ),
            ] else if (payTo != null && apart.isNotEmpty)
              ..._apart(context, apart)
            else
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Text('Nobody in ${widget.group} owes you now.', style: t.bodyMedium?.copyWith(color: c.muted)),
              ),
          ],
        ),
      ),
    );
  }

  /// The members left out of the message, each with Remind (on their own).
  List<Widget> _apart(BuildContext context, List<GroupAsk> apart) {
    if (apart.isEmpty) return const [];
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final one = widget.remindOne;
    return [
      const SectionTitle('Not in this message'),
      Surface(
        key: const ValueKey('group-remind-apart'),
        level: SurfaceLevel.raised,
        radius: Radii.tile,
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
        child: RowGroup(
          children: [
            for (final a in apart)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${a.name.trim()}: you owe each other elsewhere. Remind them on their own.',
                        style: t.bodyMedium,
                      ),
                    ),
                    if (one != null) ...[
                      const SizedBox(width: Space.sm),
                      TextButton(
                        key: ValueKey('group-remind-one-${a.personId}'),
                        onPressed: _busy ? null : () => one(a),
                        child: const Text('Remind'),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, 0),
        child: Text(
          'Their amount counts what you owe them outside this group, so the group does not see it.',
          style: t.bodySmall?.copyWith(color: c.muted),
        ),
      ),
    ];
  }
}

/// The owner's UPI id (and the name a payer sees), asked inline the first
/// time a reminder is sent ([firstTime]) and changed in Settings. Checked
/// with F7's UPI id rule before anything is saved.
class PayToForm extends StatefulWidget {
  const PayToForm({
    super.key,
    this.initial,
    this.firstTime = false,
    required this.save,
    this.onSaved,
    this.onCancel,
    this.onRemove,
  });
  final PayTo? initial;
  final bool firstTime;

  /// Saves the UPI id as typed and the name; throws [ArgumentError] when
  /// either is refused (`Prefs.setOwnerUpi`).
  final Future<PayTo> Function(String vpa, String? name) save;
  final ValueChanged<PayTo>? onSaved;

  /// Null: no Cancel (it must be given first).
  final VoidCallback? onCancel;

  /// Forgets the UPI id (Settings, once one is set); null: no Remove.
  final Future<void> Function()? onRemove;

  @override
  State<PayToForm> createState() => _PayToFormState();
}

class _PayToFormState extends State<PayToForm> {
  late final _vpa = TextEditingController(text: widget.initial?.vpa ?? '');
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _vpa.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final saved = await widget.save(_vpa.text, _name.text);
      widget.onSaved?.call(saved);
    } on ArgumentError catch (e) {
      error = e.name == 'name'
          ? 'Keep the name under ${Prefs.ownerNameMax} characters.'
          : "That isn't a UPI ID. It looks like name@bank.";
    } on Object catch (e) {
      debugPrint('UPI ID not saved: ${e.runtimeType}');
      error = "Couldn't save that. Try again.";
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  /// Forgets the UPI id, once the owner confirms; busy meanwhile.
  Future<void> _remove() async {
    final remove = widget.onRemove;
    if (remove == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove your UPI ID?'),
        content: const Text('Reminders will ask for it again the next time you send one.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(
            key: const ValueKey('payto-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await remove();
    } on Object catch (e) {
      debugPrint('UPI ID not removed: ${e.runtimeType}');
      if (mounted) setState(() => _error = "Couldn't remove it. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Surface(
          level: SurfaceLevel.raised,
          radius: Radii.tile,
          padding: const EdgeInsets.all(Space.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconDisc(Icons.account_balance_wallet_outlined, color: c.accent, size: 36),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your UPI ID, so friends can pay you', style: t.titleSmall),
                    const SizedBox(height: Space.xxs),
                    Text(
                      widget.firstTime
                          ? 'Reminders carry a pay link to this ID. Asked once; change it in Settings.'
                          : 'Reminders carry a pay link to this ID.',
                      style: t.bodySmall?.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        TextField(
          key: const ValueKey('payto-vpa'),
          controller: _vpa,
          autofocus: widget.initial == null,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() => _error = null),
          decoration: const InputDecoration(labelText: 'UPI ID', hintText: 'name@bank'),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('payto-name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Your name (optional)',
            helperText: 'Shown to them in their UPI app',
          ),
        ),
        if (_error case final e?) ...[
          const SizedBox(height: Space.sm),
          Text(e, style: t.bodySmall?.copyWith(color: c.negative)),
        ],
        const SizedBox(height: Space.lg),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (widget.onRemove != null)
              DestructiveButton(
                key: const ValueKey('payto-remove'),
                onPressed: _busy ? null : _remove,
                label: 'Remove',
              ),
            const Spacer(),
            if (widget.onCancel case final cancel?)
              TextButton(onPressed: _busy ? null : cancel, child: const Text('Cancel')),
            const SizedBox(width: Space.sm),
            FilledButton(
              key: const ValueKey('payto-save'),
              onPressed: _busy || _vpa.text.trim().isEmpty ? null : _save,
              child: const Text('Save'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Settings → "Reminders": the owner's UPI id for reminders (T12), set or
/// changed in a sheet, and whether a friend's payment settles their split
/// by itself (T13, `Prefs.autoSettle`).
class PayToSettingsSection extends StatelessWidget {
  const PayToSettingsSection({super.key, required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => FutureBuilder(
        future: Future.wait([
          prefs.read(Prefs.ownerUpiId),
          prefs.read(Prefs.ownerName),
          prefs.read(Prefs.autoSettle),
          prefs.read(Prefs.payPage),
        ]),
        builder: (context, snap) {
          final vpa = snap.data?[0] as String?;
          final name = snap.data?[1] as String?;
          final auto = snap.data?[2] as bool? ?? Prefs.autoSettle.defaultValue;
          final page = snap.data?[3] as String?;
          return SettingsSection(
            'Reminders',
            children: [
              ListRow(
                key: const ValueKey('settings-payto'),
                onTap: () => _edit(context, vpa == null ? null : PayTo(vpa, name: name)),
                title: 'Your UPI ID',
                subtitle: vpa == null ? 'Not set. Asked the first time you remind someone.' : [vpa, ?name].join(' · '),
                trailing: Icon(Icons.chevron_right, color: c.muted),
              ),
              const Divider(height: 1),
              ListRow(
                key: const ValueKey('settings-paypage'),
                onTap: snap.hasData ? () => _editPage(context, page) : null,
                title: 'Tappable pay links',
                subtitle: page ?? 'Off. Reminders carry a upi:// link, which WhatsApp shows as plain text.',
                trailing: Icon(Icons.chevron_right, color: c.muted),
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const ValueKey('settings-autosettle'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Settle automatically when a friend pays back'),
                subtitle: Text(
                  auto
                      ? 'A payment from their UPI ID that matches one split exactly settles it, with Undo. '
                            'Anything else is only suggested on their page.'
                      : 'Off: their payments are only suggested on their page.',
                  style: t.bodySmall?.copyWith(color: c.muted),
                ),
                value: auto,
                onChanged: snap.hasData ? (on) => prefs.write(Prefs.autoSettle, on) : null,
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editPage(BuildContext context, String? current) => showAppSheet<void>(
    context,
    builder: (context) => SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(title: 'Tappable pay links'),
            PayPageForm(
              initial: current,
              save: prefs.setPayPage,
              onDone: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _edit(BuildContext context, PayTo? current) => showAppSheet<void>(
    context,
    builder: (context) => SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(title: 'Your UPI ID'),
            PayToForm(
              initial: current,
              save: (vpa, name) => Reminders.savePayTo(prefs, vpa, name: name),
              onSaved: (_) => Navigator.of(context).pop(),
              onCancel: () => Navigator.of(context).pop(),
              onRemove: current == null
                  ? null
                  : () async {
                      final nav = Navigator.of(context);
                      await Reminders.clearPayTo(prefs);
                      nav.pop();
                    },
            ),
          ],
        ),
      ),
    ),
  );
}

/// The pay-link page's address (F6, `Prefs.payPage`): reminders then link
/// to it so the link is tappable in WhatsApp; blank or "Turn off" goes back
/// to `upi://` links. Checked (`PayPage.normalise`) before it is saved.
class PayPageForm extends StatefulWidget {
  const PayPageForm({super.key, this.initial, required this.save, this.onDone});
  final String? initial;

  /// Saves the address as typed (blank: off); throws [ArgumentError] when
  /// it is not an `https://` page (`Prefs.setPayPage`).
  final Future<String?> Function(String raw) save;
  final VoidCallback? onDone;

  @override
  State<PayPageForm> createState() => _PayPageFormState();
}

class _PayPageFormState extends State<PayPageForm> {
  late final _url = TextEditingController(text: widget.initial ?? '');
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _save(String raw) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await widget.save(raw);
      widget.onDone?.call();
    } on ArgumentError {
      error = 'Use the page\'s https:// address, like https://example.com/pay/';
    } on Object catch (e) {
      debugPrint('Pay page not saved: ${e.runtimeType}');
      error = "Couldn't save that. Try again.";
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'WhatsApp shows upi:// links as plain text. With a pay page, reminders link to it instead: '
          'tapping the link opens the page, and the page opens their UPI app with your UPI ID and the amount.',
          style: t.bodyMedium,
        ),
        const SizedBox(height: Space.sm),
        Text(
          'The payment rides after the # in the link, which browsers never send to the page\'s server. '
          'Your UPI ID stays in the message as text too.',
          style: t.bodySmall?.copyWith(color: c.muted),
        ),
        const SizedBox(height: Space.lg),
        TextField(
          key: const ValueKey('paypage-url'),
          controller: _url,
          autofocus: widget.initial == null,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() => _error = null),
          decoration: const InputDecoration(labelText: 'Pay page address', hintText: 'https://…'),
        ),
        if (_error case final e?) ...[
          const SizedBox(height: Space.sm),
          Text(e, style: t.bodySmall?.copyWith(color: c.negative)),
        ],
        const SizedBox(height: Space.lg),
        Row(
          children: [
            if (widget.initial != null)
              DestructiveButton(
                key: const ValueKey('paypage-off'),
                onPressed: _busy ? null : () => _save(''),
                label: 'Turn off',
              ),
            const Spacer(),
            TextButton(onPressed: _busy ? null : widget.onDone, child: const Text('Cancel')),
            const SizedBox(width: Space.sm),
            FilledButton(
              key: const ValueKey('paypage-save'),
              onPressed: _busy || _url.text.trim().isEmpty ? null : () => _save(_url.text),
              child: const Text('Save'),
            ),
          ],
        ),
      ],
    );
  }
}
