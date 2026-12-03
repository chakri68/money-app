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

  /// Removes UPI id [vpa] from person [id].
  Future<KnownPerson> removeVpa(int id, String vpa);

  /// Renames person [id]; throws when someone else has that name.
  Future<KnownPerson> renamePerson(int id, String name);

  /// Merges person [from] into [into]: their parts of splits (added up
  /// exactly where both have one), UPI ids and phone move; [from] is
  /// forgotten. Throws when one of two parts of a split is settled and the
  /// other open.
  Future<KnownPerson> mergePeople(int from, {required int into});

  /// The person [vpa] belongs to, if any (reads only).
  Future<KnownPerson?> personOfVpa(String vpa);
}

/// One contact the user picked: its name and the number they chose, as the
/// contacts app gave them (never normalised here; nothing else of the
/// contact is read).
final class PickedContact {
  const PickedContact({required this.name, required this.phone});
  final String name;
  final String phone;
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
      throw const ContactsUnavailable();
    }
    if (r == null) return null;
    final name = r['name'];
    final phone = r['phone'];
    if (phone is! String || phone.trim().isEmpty) return null;
    return PickedContact(name: name is String ? name : '', phone: phone);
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

/// The people foundation as a feature gets it: [actions] to find and change
/// people, [contacts] to pick one from the phone.
final class People {
  const People(this.actions, this.contacts);
  final PeopleActions actions;
  final ContactPicker contacts;

  /// Opens the contact picker and returns the person picked, found or
  /// remembered by the number chosen ([PeopleActions.personWithPhone]); null when
  /// the user cancels. Throws [ContactsUnavailable] when there is no picker.
  Future<KnownPerson?> fromContacts() async {
    final c = await contacts.pick();
    if (c == null) return null;
    return actions.personWithPhone(c.phone, name: c.name);
  }
}
