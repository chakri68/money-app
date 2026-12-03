/// People and UPI (foundation F7, ADR-005): the one way the app finds,
/// remembers and changes the people payments are split with, their phone
/// numbers and UPI ids, and picks someone from the phone's contacts. Split
/// reminders (T12), auto-settle (T13) and groups (T14) use [People]; none
/// touches the people tables, a contact or a phone number any other way.
/// Pay links are `UpiLink` (packages/domain), phone numbers and UPI ids are
/// normalised there too (`normalisePhone`, `normaliseVpa`): once, in Dart.
///
/// Stored in the ledger on the phone (`LedgerMoneySource`, the storage
/// people API) and in memory in the web preview (`SampleMoneySource`).
/// Shared code knows only these interfaces, so it never imports storage.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:money_domain/money_domain.dart' show normalisePhone;

/// A person as the app knows them.
final class KnownPerson {
  const KnownPerson({required this.id, required this.name, this.phone, this.vpas = const {}});
  final int id;
  final String name;

  /// E.164, if known.
  final String? phone;

  /// Their UPI ids, normalised.
  final Set<String> vpas;

  @override
  bool operator ==(Object other) =>
      other is KnownPerson &&
      other.id == id &&
      other.name == name &&
      other.phone == phone &&
      other.vpas.length == vpas.length &&
      other.vpas.containsAll(vpas);
  @override
  int get hashCode => Object.hash(id, name, phone, Object.hashAllUnordered(vpas));
  @override
  String toString() => 'KnownPerson($id)';
}

/// The people write and read side: one small saved-state write per call, on
/// a user's tap (ADR-002); the source tells the screens to reload after a
/// write. Phone numbers and UPI ids are passed as the user (or the contacts
/// app) wrote them: the store normalises them.
abstract interface class PeopleActions {
  /// Everyone remembered, by name.
  Future<List<KnownPerson>> allPeople();

  /// The person named [name] (case and spaces aside), remembered if new.
  Future<KnownPerson> personNamed(String name);

  /// The person with phone [rawPhone]: the one known by that number (reused,
  /// never duplicated), else the one named [name] without a number (it is
  /// added), else someone new (named apart when [name] is someone else's).
  /// Not a phone number: the person named [name].
  Future<KnownPerson> personWithPhone(String rawPhone, {String? name});

  /// The person UPI id [rawVpa] is on, or whose phone it is named after;
  /// else the person named [name], remembered if new; it is added to them.
  Future<KnownPerson> personWithVpa(String rawVpa, {String? name});

  /// Adds UPI id [rawVpa] to person [id] (moved from whoever had it).
  Future<KnownPerson> addVpa(int id, String rawVpa);

  /// Removes UPI id [vpa] from person [id] and remembers it is not theirs
  /// (VPA memory never adds it back from a payment; [addVpa] does).
  Future<KnownPerson> removeVpa(int id, String vpa);

  /// Renames person [id]. Throws [PeopleConflict] when someone else has
  /// that name (merge them instead), [ArgumentError] when it is blank.
  Future<KnownPerson> renamePerson(int id, String name);

  /// Sets person [id]'s phone (as written), or clears it (null or blank);
  /// the UPI ids learned from the old number go with it. Throws
  /// [PeopleConflict] when someone else has that number, [ArgumentError]
  /// when it is not a phone number.
  Future<KnownPerson> setPersonPhone(int id, String? rawPhone);

  /// Merges person [from] into [into]: their parts of splits (added up
  /// exactly where both have one, what was paid of each too: settled when
  /// that covers the sum), UPI ids, phone, what they paid in groups and
  /// their groups move; [from] is forgotten (T14: a settled part and an
  /// open one no longer block a merge).
  Future<KnownPerson> mergePeople(int from, {required int into});

  /// The person [vpa] belongs to, if any (reads only).
  Future<KnownPerson?> personOfVpa(String vpa);
}

/// What a [PeopleConflict] is about.
enum PeopleConflictKind {
  /// Someone else has that name (rename: merge them instead).
  nameTaken,

  /// Someone else has that number (phone: merge them instead).
  numberTaken,

  /// A merge where one of two parts of a split is settled and the other open.
  splitsDiffer,
}

/// A payment whose split blocks a merge, as the user knows it.
final class BlockingPayment {
  const BlockingPayment({required this.txnId, required this.title, this.at, this.amountMinor});
  final String txnId;
  final String title;
  final DateTime? at;
  final int? amountMinor;
}

/// A people write refused because it would break what the ledger keeps
/// true ([kind]); for [PeopleConflictKind.splitsDiffer], [payments] are the
/// splits' payments, to settle or reopen one part first. Nothing was
/// changed.
class PeopleConflict implements Exception {
  const PeopleConflict(this.kind, {this.payments = const []});
  final PeopleConflictKind kind;
  final List<BlockingPayment> payments;
  @override
  String toString() => 'PeopleConflict(${kind.name})';
}

/// One contact the user picked: its name and the number they chose, as the
/// contacts app gave them ([normalized]: the contacts app's own E.164 form,
/// when it has one), never normalised here; nothing else of the contact is
/// read.
final class PickedContact {
  const PickedContact({required this.name, required this.phone, this.normalized});
  final String name;
  final String phone;
  final String? normalized;

  /// The number to store: [phone] when it reads as one, else [normalized].
  String get number => normalisePhone(phone) == null && normalized != null ? normalized! : phone;
}

/// The phone's contact picker: the user picks one contact's number; the app
/// sees only that one (no contacts permission). Null when they cancel.
/// Throws [ContactsUnavailable] when there is no picker.
abstract interface class ContactPicker {
  Future<PickedContact?> pick();
}

/// No contacts app to pick from (or it could not be opened).
class ContactsUnavailable implements Exception {
  const ContactsUnavailable();
}

/// The contact picked has no number the app could read.
class ContactWithoutNumber implements Exception {
  const ContactWithoutNumber();
}

/// The system picker (`ACTION_PICK` on phone numbers), through
/// `ContactPicker.kt` on the `money/people` channel (both flavors).
class PlatformContactPicker implements ContactPicker {
  const PlatformContactPicker();
  static const _ch = MethodChannel('money/people');

  @override
  Future<PickedContact?> pick() async {
    final Map<Object?, Object?>? r;
    try {
      r = await _ch.invokeMapMethod<Object?, Object?>('pickContact');
    } on MissingPluginException {
      throw const ContactsUnavailable();
    } on PlatformException catch (e) {
      // The code only: never the contact.
      debugPrint('Contact pick failed: ${e.code}');
      switch (e.code) {
        case 'NO_NUMBER':
          throw const ContactWithoutNumber();
        case 'BUSY':
          // A pick is already open: this tap does nothing.
          return null;
        default:
          throw const ContactsUnavailable();
      }
    }
    if (r == null) return null;
    final name = r['name'];
    final phone = r['phone'];
    final normalized = r['normalized'];
    if (phone is! String || phone.trim().isEmpty) throw const ContactWithoutNumber();
    return PickedContact(
      name: name is String ? name : '',
      phone: phone,
      normalized: normalized is String && normalized.isNotEmpty ? normalized : null,
    );
  }
}

/// A picker that gives [contact] (null: the user cancels): the preview and
/// tests.
class FixedContactPicker implements ContactPicker {
  const FixedContactPicker(this.contact);
  final PickedContact? contact;

  @override
  Future<PickedContact?> pick() async => contact;
}

/// A contact picked, before anyone is found or remembered for it: when
/// [candidates] is not empty the user is asked first whether the contact is
/// one of them (people typed by a shorter name before, with no number;
/// [similarPeople]).
final class ContactPick {
  const ContactPick(this.contact, this.candidates);
  final PickedContact contact;
  final List<KnownPerson> candidates;
}

/// The people [contactName] may be, among [people], when nobody has the
/// contact's [phone] yet and nobody without a number has exactly its name
/// (they gain the number by themselves): those without a number whose name
/// starts with the same word ("Asha" for "Asha Rao", or the reverse). By name, at most
/// three. None when someone already has the number (they are reused).
List<KnownPerson> similarPeople(String contactName, String? phone, List<KnownPerson> people) {
  if (phone != null && people.any((p) => p.phone == phone)) return const [];
  List<String> words(String n) => n.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final mine = words(contactName);
  if (mine.isEmpty) return const [];
  // Someone with exactly that name and no number gains it: nothing to ask.
  if (people.any((p) => p.phone == null && words(p.name).join(' ') == mine.join(' '))) return const [];
  return [
    for (final p in people)
      if (p.phone == null && words(p.name).join(' ') != mine.join(' ') && words(p.name).firstOrNull == mine.first) p,
  ].take(3).toList();
}

/// The people foundation as a feature gets it: [actions] to find and change
/// people, [contacts] to pick one from the phone.
final class People {
  const People(this.actions, this.contacts);
  final PeopleActions actions;
  final ContactPicker contacts;

  /// Opens the contact picker: what was picked and whom it may be
  /// ([ContactPick.candidates]); null when the user cancels. Nothing is
  /// written yet ([addContact]). Throws [ContactsUnavailable] when there is
  /// no picker, [ContactWithoutNumber] when the contact has no number.
  Future<ContactPick?> pickContact() async {
    final c = await contacts.pick();
    if (c == null) return null;
    final phone = normalisePhone(c.number);
    return ContactPick(c, similarPeople(c.name, phone, await actions.allPeople()));
  }

  /// The person for [pick], found or remembered by its number
  /// ([PeopleActions.personWithPhone]): [same] when the user said the
  /// contact is that person (they gain the number), else by the contact's
  /// own name.
  Future<KnownPerson> addContact(ContactPick pick, {KnownPerson? same}) =>
      actions.personWithPhone(pick.contact.number, name: same?.name ?? pick.contact.name);

  /// [pickContact] then [addContact] without asking (the first candidate is
  /// never assumed): null when the user cancels.
  Future<KnownPerson?> fromContacts() async {
    final pick = await pickContact();
    return pick == null ? null : addContact(pick);
  }
}
