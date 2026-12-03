import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart' show formatInr;

import 'people.dart';
import 'shell.dart' show keepOnLink;
import 'surfaces.dart';
import 'theme.dart';

/// Opens the sheet of the person named [name] (foundation F7): rename them,
/// change or clear their phone, remove a UPI id that is not theirs, or merge
/// them into someone else (one person entered twice); a refused merge names
/// the payments it waits on. Opened from the Splits tab and the person
/// chooser; reused by groups and reminders. Each change is one small write
/// through [People.actions] (the screens reload after it). Completes with
/// what changed (null: nothing), so a screen holding the person (the split
/// editor's rows) follows them. A feature puts its own card at the top with
/// [lead] (the Splits tab: their balance and Remind), given the person as
/// they are now.
Future<PersonChange?> showPersonSheet(
  BuildContext context, {
  required People people,
  required String name,
  PersonLead? lead,
}) async {
  final change = _Change();
  await showModalBottomSheet<void>(
    context: context,
    routeSettings: keepOnLink,
    isScrollControlled: true,
    useSafeArea: true,
    elevation: 0,
    builder: (_) => PersonSheet(people: people, name: name, onChanged: change.set, lead: lead),
  );
  return change.value;
}

/// A feature's card at the top of a person's sheet, for [person] as they
/// are now.
typedef PersonLead = Widget Function(BuildContext context, KnownPerson person);

/// A person the sheet changed: [id] and [name] as they were when it opened,
/// [now] who they are after (renamed, or the person they were merged into:
/// then `now.id != id`).
final class PersonChange {
  const PersonChange({required this.id, required this.name, required this.now});
  final int id;
  final String name;
  final KnownPerson now;

  /// They were merged into [now].
  bool get merged => now.id != id;
}

class _Change {
  PersonChange? value;
  void set(PersonChange c) => value = c;
}

/// The person sheet ([showPersonSheet]).
class PersonSheet extends StatefulWidget {
  const PersonSheet({super.key, required this.people, required this.name, this.onChanged, this.lead});
  final People people;
  final String name;

  /// A feature's card under the name ([showPersonSheet]).
  final PersonLead? lead;

  /// After each change: who the person opened is now.
  final ValueChanged<PersonChange>? onChanged;

  @override
  State<PersonSheet> createState() => _PersonSheetState();
}

String _key(String name) => name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

class _PersonSheetState extends State<PersonSheet> {
  KnownPerson? _person;

  /// The person as the sheet opened on them.
  KnownPerson? _opened;
  List<KnownPerson> _others = const [];
  var _loaded = false;
  var _busy = false;
  String? _error;
  final _name = TextEditingController();
  final _phone = TextEditingController();

  PeopleActions get _actions => widget.people.actions;

  @override
  void initState() {
    super.initState();
    _load(widget.name);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load(String name) async {
    try {
      final all = await _actions.allPeople();
      final me = all.where((p) => _key(p.name) == _key(name)).firstOrNull;
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _show(me);
        _others = [
          for (final p in all)
            if (p.id != me?.id) p,
        ];
      });
    } on Object catch (e) {
      debugPrint('People not read: ${e.runtimeType}');
      if (mounted) setState(() => _loaded = true);
    }
  }

  void _show(KnownPerson? p) {
    _person = p;
    _name.text = p?.name ?? '';
    _phone.text = p?.phone ?? '';
  }

  /// Runs one write; its outcome shows the person again, or why it failed.
  Future<void> _write(Future<KnownPerson> Function(KnownPerson p) write, {String? done}) async {
    final p = _person;
    if (p == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      final now = await write(p);
      final first = _opened ??= p;
      widget.onChanged?.call(PersonChange(id: first.id, name: first.name, now: now));
      if (mounted) setState(() => _show(now));
      if (done != null && mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(done)));
    } on PeopleConflict catch (e) {
      error = _conflict(e);
    } on ArgumentError {
      error = "That isn't a phone number.";
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Person not saved: ${e.runtimeType}');
      error = "Couldn't save that. Try again.";
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  static String _conflict(PeopleConflict e) => switch (e.kind) {
    PeopleConflictKind.nameTaken => 'Someone else is called that. Merge them instead.',
    PeopleConflictKind.numberTaken => 'Someone else has that number. Merge them instead.',
    PeopleConflictKind.splitsDiffer =>
      'Both are in ${_list([for (final p in e.payments) _payment(p)])}, one settled and one not. '
          'Settle or reopen one first.',
  };

  /// "Dinner Place · 14 Dec · ₹10.00".
  static String _payment(BlockingPayment p) => [
    p.title,
    if (p.at case final at?) '${at.day} ${_months[at.month - 1]}',
    if (p.amountMinor case final a?) formatInr(a),
  ].join(' · ');

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String _list(List<String> xs) => xs.isEmpty
      ? 'a split'
      : xs.length == 1
      ? xs.single
      : '${xs.sublist(0, xs.length - 1).join(', ')} and ${xs.last}';

  Future<void> _merge(KnownPerson into) async {
    final me = _person;
    if (me == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Merge ${me.name} into ${into.name}?'),
        content: Text(
          "${me.name}'s splits, phone and UPI ids move to ${into.name}, and ${me.name} is forgotten. "
          'Parts of one payment are added up.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Merge')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _write((p) => _actions.mergePeople(p.id, into: into.id), done: 'Merged into ${into.name}.');
    if (mounted && _error == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final p = _person;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => SheetFrame(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
            children: [
              const SheetHandle(),
              Text(p?.name ?? widget.name, style: t.titleLarge),
              if (!_loaded)
                const Padding(
                  padding: EdgeInsets.all(Space.xl),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (p == null)
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text('Not remembered yet.', style: t.bodyMedium?.copyWith(color: c.muted)),
                )
              else ...[
                if (_error case final e?) ...[
                  const SizedBox(height: Space.sm),
                  Text(e, style: t.bodySmall?.copyWith(color: c.negative)),
                ],
                if (widget.lead case final lead?) ...[const SizedBox(height: Space.lg), lead(context, p)],
                const SectionTitle('Name'),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('person-name'),
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(hintText: 'Name', isDense: true),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    TextButton(
                      onPressed: _busy || _name.text.trim().isEmpty || _name.text.trim() == p.name
                          ? null
                          : () => _write((p) => _actions.renamePerson(p.id, _name.text), done: 'Renamed.'),
                      child: const Text('Rename'),
                    ),
                  ],
                ),
                const SectionTitle('Phone'),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('person-phone'),
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'No number',
                          isDense: true,
                          suffixIcon: _phone.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear',
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () => setState(_phone.clear),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    TextButton(
                      onPressed: _busy || _phone.text.trim() == (p.phone ?? '')
                          ? null
                          : () => _write(
                              (p) => _actions.setPersonPhone(p.id, _phone.text),
                              done: _phone.text.trim().isEmpty ? 'Number cleared.' : 'Number saved.',
                            ),
                      child: const Text('Save'),
                    ),
                  ],
                ),
                const SectionTitle('UPI ids'),
                if (p.vpas.isEmpty)
                  Text('None yet. Payments from their number teach them.', style: t.bodySmall?.copyWith(color: c.muted))
                else
                  Surface(
                    level: SurfaceLevel.raised,
                    radius: Radii.tile + 4,
                    padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
                    child: RowGroup(
                      children: [
                        for (final v in p.vpas.toList()..sort())
                          Row(
                            children: [
                              Expanded(child: Text(v, style: t.bodyMedium)),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _write((p) => _actions.removeVpa(p.id, v), done: 'Removed $v.'),
                                child: const Text('Not theirs'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                if (_others.isNotEmpty) ...[
                  const SectionTitle('Same person as'),
                  Text('Entered twice? Merge ${p.name} into them.', style: t.bodySmall?.copyWith(color: c.muted)),
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      for (final o in _others)
                        ActionChip(
                          avatar: const Icon(Icons.merge, size: 16),
                          label: Text(o.name),
                          onPressed: _busy ? null : () => _merge(o),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
