import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/paybacks.dart';
import '../../app/people.dart';
import '../../app/person_sheet.dart';
import '../../app/prefs.dart';
import '../../app/reminders.dart';
import '../../app/share.dart';
import '../../app/shell.dart' show keepOnLink;
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import 'paybacks_card.dart';

/// A person's sheet from the Splits tab (their row, or
/// `money://splits/<id>`): the people sheet (F7) with their balance on top
/// and, when they owe the owner, Remind ([showRemindSheet]); under it what
/// their payments settled and their payments to settle ([PaybacksCard], T13).
Future<PersonChange?> showSplitsPerson(
  BuildContext context, {
  required People people,
  required String name,
  PersonBalance? balance,
  Reminders? reminders,
  Paybacks? paybacks,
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
          ],
        ),
);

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
            FilledButton.icon(
              key: const ValueKey('remind'),
              onPressed: _remind,
              icon: const Icon(Icons.notifications_active_outlined, size: 18),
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
}) => showModalBottomSheet<DateTime>(
  context: context,
  routeSettings: keepOnLink,
  isScrollControlled: true,
  useSafeArea: true,
  elevation: 0,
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
    try {
      payTo = await widget.reminders.payTo();
    } on Object catch (e) {
      debugPrint('Pay-to not read: ${e.runtimeType}');
    }
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _payTo = payTo;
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
      final reminder = SplitReminder.build(to: widget.person.name, what: what, payTo: payTo);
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
        padding: EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text('Remind $first', style: t.titleLarge),
            if (!_loaded)
              const Padding(
                padding: EdgeInsets.all(Space.xl),
                child: Center(child: CircularProgressIndicator()),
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
                  SplitReminder.build(to: widget.person.name, what: what, payTo: payTo).text,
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
                OutlinedButton.icon(
                  key: const ValueKey('remind-share'),
                  onPressed: _busy ? null : () => _send(whatsApp: false),
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('Other apps'),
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
              TextButton(
                key: const ValueKey('payto-remove'),
                onPressed: _busy ? null : _remove,
                style: TextButton.styleFrom(foregroundColor: c.negative),
                child: const Text('Remove'),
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
        future: Future.wait([prefs.read(Prefs.ownerUpiId), prefs.read(Prefs.ownerName), prefs.read(Prefs.autoSettle)]),
        builder: (context, snap) {
          final vpa = snap.data?[0] as String?;
          final name = snap.data?[1] as String?;
          final auto = snap.data?[2] as bool? ?? Prefs.autoSettle.defaultValue;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Reminders'),
              Surface(
                key: const ValueKey('settings-payto'),
                onTap: () => _edit(context, vpa == null ? null : PayTo(vpa, name: name)),
                padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Your UPI ID', style: t.titleSmall),
                          const SizedBox(height: Space.xxs),
                          Text(
                            vpa == null
                                ? 'Not set. Asked the first time you remind someone.'
                                : [vpa, ?name].join(' · '),
                            style: t.bodySmall?.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: c.muted),
                  ],
                ),
              ),
              const SizedBox(height: Space.md),
              Surface(
                padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.xs),
                child: SwitchListTile(
                  key: const ValueKey('settings-autosettle'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('Settle automatically when a friend pays back', style: t.titleSmall),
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
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _edit(BuildContext context, PayTo? current) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    elevation: 0,
    builder: (context) => SheetFrame(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text('Your UPI ID', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Space.lg),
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
