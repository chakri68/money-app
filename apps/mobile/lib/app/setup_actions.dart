/// What the first-run setup flow (`lib/features/setup/first_run_page.dart`)
/// can do, without capture code: the phone's `DeviceSetup`
/// (`lib/capture/setup.dart`, device-only) and the preview's `SampleSetup`.
/// Every call reads or saves small saved state, or starts a short platform
/// action (the permission dialog, the inbox import, the file picker), as the
/// Settings page does; long work stays in the background jobs (ADR-002).
abstract interface class SetupActions {
  /// SMS can be read now.
  Future<bool> smsGranted();

  /// Shows the system's permission dialog; true when SMS can be read after it.
  Future<bool> requestSms();

  /// The Track-from choices, in order; the first is the default.
  List<TrackChoice> get trackChoices;

  /// The Track-from date already saved (e.g. before a restart mid-setup),
  /// without saving a default; null when none is.
  Future<SavedTrackFrom?> savedTrackFrom();

  /// Saves the Track-from date of `trackChoices[index]`.
  Future<void> saveTrackFrom(int index);

  /// Imports past SMS from the Track-from date (as Settings' import does),
  /// or from [since] when later (after a restore: the day the backup was
  /// made; what it already holds is matched, not doubled).
  Future<SetupImport> importMessages({DateTime? since});

  /// Opens the file picker for a .litertlm model; its name, or null when
  /// nothing was chosen.
  Future<String?> importModel();

  /// A model is installed and active.
  Future<bool> hasModel();

  /// Setup is done: saved, so it is not shown again.
  Future<void> finish();
}

/// A Track-from choice: "Start of this month", with its date ("1 Dec 2026").
class TrackChoice {
  const TrackChoice(this.label, this.date);
  final String label;
  final String date;
}

/// A saved Track-from date ("1 Oct 2026") and the index of the choice it
/// matches today, if any.
class SavedTrackFrom {
  const SavedTrackFrom(this.date, {this.choice});
  final String date;
  final int? choice;
}

/// What an import found: SMS scanned, bank messages among them, new ones.
class SetupImport {
  const SetupImport({required this.scanned, required this.found, required this.added});
  final int scanned;
  final int found;
  final int added;
}
