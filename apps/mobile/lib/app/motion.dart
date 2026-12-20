import 'package:material_ui/material_ui.dart';

/// Motion tokens (UI-1, `docs/design/philosophy.md` §7): every UI animation
/// takes its duration and curve from here, never a literal. Timers that are
/// not animation (app lock, debounce, jobs, snackbar lifetimes) stay as they
/// are. Starting values, to be tuned on a phone.
abstract final class Motion {
  /// Safety, direct manipulation, reduced motion.
  static const instant = Duration.zero;

  /// Not an animation: how often a screen reads a running job's saved
  /// state again (a backup, a receipt being added). Never shortened by
  /// reduced motion.
  static const poll = Duration(seconds: 1);

  /// Press and release feedback.
  static const micro = Duration(milliseconds: 120);

  /// Small state changes, indicator movement (the tab pill, a fade).
  static const fast = Duration(milliseconds: 180);

  /// Chips, icons, inline updates and fades.
  static const standard = Duration(milliseconds: 250);

  /// Shared elements, panels, sheets.
  static const emphasis = Duration(milliseconds: 350);

  /// Chart geometry and period changes.
  static const data = Duration(milliseconds: 450);

  /// An optional success flourish; the longest a UI animation runs.
  static const celebration = Duration(milliseconds: 500);

  /// One turn of the loader (`StudioLoader`, `lib/app/studio.dart`): the
  /// studio's mark in orbit. A loop, not a transition, so longer than
  /// [celebration]; still under reduced motion ([of]).
  static const orbit = Duration(milliseconds: 2400);

  /// A tab switch: the screens and the tab bar's pill glide across
  /// together, unhurried (iOS-like), with [glide].
  static const tab = Duration(milliseconds: 600);

  /// Between related elements in a small group.
  static const stagger = Duration(milliseconds: 40);

  /// Entrances: decelerate into place.
  static const Curve enter = Cubic(0.05, 0.7, 0.1, 1);

  /// Exits: accelerate away.
  static const Curve exit = Cubic(0.3, 0, 0.8, 0.15);

  /// A playful turn that springs past its end and settles (the studio
  /// mark's quarter turn, `lib/app/studio.dart`).
  static const Curve spring = Cubic(0.3, 1.5, 0.5, 1);

  /// Moves within the same layout.
  static const Curve move = Curves.easeInOutCubic;

  /// Gliding across: eases off the mark and a long way into place, the
  /// travel spread evenly enough to follow.
  static const Curve glide = Cubic(0.4, 0, 0.2, 1);

  /// [d], or [instant] when the system asks for less motion
  /// (`MediaQuery.disableAnimations`, e.g. "Remove animations" on Android).
  static Duration of(BuildContext context, Duration d) =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ? instant : d;
}
