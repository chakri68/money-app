import 'package:material_ui/material_ui.dart';

import 'people.dart';
import 'person_sheet.dart';
import 'surfaces.dart';
import 'theme.dart';

/// Someone was chosen: by [name], and the remembered [person] when known
/// (picked from contacts; null for a name typed or tapped, remembered when
/// the feature saves it).
typedef PersonChosen = void Function(String name, KnownPerson? person);

/// Choosing a person (foundation F7): type a name, tap someone remembered,
/// or pick from the phone's contacts. The one chooser for the split editor,
/// and for groups and reminders later. A contact is found or remembered by
/// its number; when it may be someone typed before by a shorter name and no
/// number ("Asha" for the contact "Asha Rao"), the chooser asks first. A
/// long press on a remembered person opens their sheet ([showPersonSheet]).
class PersonChooser extends StatefulWidget {
  const PersonChooser({
    super.key,
    required this.onChosen,
    this.known = const [],
    this.chosen = const [],
    this.people,
    this.hint = 'Add a person by name',
    this.question,
    this.onChanged,
  });

  final PersonChosen onChosen;

  /// Remembered people, offered as suggestions.
  final List<String> known;

  /// Already chosen: not suggested again.
  final List<String> chosen;

  /// Without it there is no "From contacts" and no person sheet (typing a
  /// name still works).
  final People? people;

  final String hint;

  /// A contact picked earlier, asked about at once (preview screenshots).
  final ContactPick? question;

  /// A person sheet opened here renamed or merged someone: a screen holding
  /// them (the split editor's rows) follows.
  final ValueChanged<PersonChange>? onChanged;

  @override
  State<PersonChooser> createState() => _PersonChooserState();
}

class _PersonChooserState extends State<PersonChooser> {
  final _name = TextEditingController();
  var _picking = false;
  String? _error;

  /// A contact waiting for "Is … the … you split with?".
  late ContactPick? _question = widget.question;

  /// The remembered people suggested: [PersonChooser.known], read again
  /// after a person sheet changed someone (a renamed or merged person's old
  /// name is gone, so it cannot be chosen and remembered again).
  late List<String> _known = widget.known;

  @override
  void didUpdateWidget(PersonChooser old) {
    super.didUpdateWidget(old);
    if (old.known != widget.known) _known = widget.known;
  }

  Future<void> _openSheet(People people, String name) async {
    final change = await showPersonSheet(context, people: people, name: name);
    if (change != null) widget.onChanged?.call(change);
    try {
      final all = await people.actions.allPeople();
      if (mounted) setState(() => _known = [for (final p in all) p.name]);
    } on Object catch (e) {
      debugPrint('People not read: ${e.runtimeType}');
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// A name typed or tapped: given with the remembered person of that name
  /// when there is one (read only; someone new is remembered when the
  /// feature saves).
  Future<void> _add(String raw) async {
    final name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) return;
    setState(() {
      _name.clear();
      _error = null;
    });
    KnownPerson? person;
    if (widget.people case final people?) {
      try {
        final key = name.toLowerCase();
        person = (await people.actions.allPeople()).where((p) => p.name.toLowerCase() == key).firstOrNull;
      } on Object catch (e) {
        debugPrint('People not read: ${e.runtimeType}');
      }
    }
    if (mounted) widget.onChosen(person?.name ?? name, person);
  }

  Future<void> _fromContacts(People people) async {
    setState(() {
      _picking = true;
      _error = null;
      _question = null;
    });
    String? error;
    try {
      final pick = await people.pickContact();
      if (pick != null && mounted) {
        if (pick.candidates.isEmpty) {
          final person = await people.addContact(pick);
          if (mounted) widget.onChosen(person.name, person);
        } else {
          setState(() => _question = pick);
        }
      }
    } on ContactsUnavailable {
      error = 'No contacts app to pick from. Type their name instead.';
    } on ContactWithoutNumber {
      error = 'That contact has no number. Type their name instead.';
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Contact not added: ${e.runtimeType}');
      error = "Couldn't add that contact. Try again.";
    }
    if (mounted) {
      setState(() {
        _picking = false;
        _error = error;
      });
    }
  }

  /// The answer to the question: [same] is the contact (null: someone new).
  Future<void> _answer(People people, ContactPick pick, KnownPerson? same) async {
    setState(() {
      _picking = true;
      _question = null;
    });
    String? error;
    try {
      final person = await people.addContact(pick, same: same);
      if (mounted) widget.onChosen(person.name, person);
    } on Object catch (e) {
      debugPrint('Contact not added: ${e.runtimeType}');
      error = "Couldn't add that contact. Try again.";
    }
    if (mounted) {
      setState(() {
        _picking = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final typed = _name.text.trim().toLowerCase();
    final taken = {for (final n in widget.chosen) n.toLowerCase()};
    final suggestions = [
      for (final n in _known)
        if (!taken.contains(n.toLowerCase()) && (typed.isEmpty || n.toLowerCase().contains(typed))) n,
    ].take(8).toList();
    final people = widget.people;
    final question = _question;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          onSubmitted: _add,
          decoration: InputDecoration(
            hintText: widget.hint,
            prefixIcon: Icon(Icons.person_add_alt, color: c.muted),
            suffixIcon: _name.text.trim().isEmpty
                ? null
                : IconButton(tooltip: 'Add', icon: const Icon(Icons.add), onPressed: () => _add(_name.text)),
          ),
        ),
        if (people != null && question != null) ...[
          const SizedBox(height: Space.sm),
          _Question(
            pick: question,
            onSame: (p) => _answer(people, question, p),
            onNew: () => _answer(people, question, null),
          ),
        ],
        if (people != null || suggestions.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (people != null)
                ActionChip(
                  avatar: _picking
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(Icons.contacts_outlined, size: 16, color: c.accent),
                  label: const Text('From contacts'),
                  onPressed: _picking ? null : () => _fromContacts(people),
                ),
              for (final n in suggestions)
                GestureDetector(
                  // Their sheet: rename, phone, UPI ids, merge.
                  onLongPress: people == null ? null : () => _openSheet(people, n),
                  child: ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(n), onPressed: () => _add(n)),
                ),
            ],
          ),
        ],
        if (_error case final e?) ...[
          const SizedBox(height: Space.sm),
          Text(e, style: t.bodySmall?.copyWith(color: c.negative)),
        ],
      ],
    );
  }
}

/// "Is Asha Rao the Asha you split with?" [Asha] [New person].
class _Question extends StatelessWidget {
  const _Question({required this.pick, required this.onSame, required this.onNew});
  final ContactPick pick;
  final ValueChanged<KnownPerson> onSame;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final name = pick.contact.name.trim().isEmpty ? pick.contact.number : pick.contact.name.trim();
    final only = pick.candidates.length == 1 ? pick.candidates.single : null;
    return Surface(
      level: SurfaceLevel.raised,
      radius: Radii.tile + 4,
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            only != null ? 'Is $name the ${only.name} you split with?' : 'Is $name someone you split with?',
            style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: Space.xs),
          Text('Their number is added to the one you choose.', style: t.bodySmall?.copyWith(color: c.muted)),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              for (final p in pick.candidates) FilledButton.tonal(onPressed: () => onSame(p), child: Text(p.name)),
              TextButton(onPressed: onNew, child: const Text('New person')),
            ],
          ),
        ],
      ),
    );
  }
}
