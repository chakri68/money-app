import 'package:material_ui/material_ui.dart';

import '../controls.dart';
import '../surfaces.dart';
import '../theme.dart';
import 'app_lock.dart';

/// Puts the lock screen over the whole app (the Navigator, so every page,
/// sheet and dialog) while [lock] is not open. Placed in
/// `MaterialApp.builder`. The app stays mounted under it (nothing typed is
/// lost) but takes no touch, no keyboard focus (a focused field loses focus,
/// which also drops the soft keyboard) and says nothing to accessibility.
/// System Back while locked is the phone's (Kotlin, `MainActivity`), so it
/// never pops a page under the lock. Leaving and coming back are reported
/// by the platform ([LockPlatform.presence]), not here. Descendants find
/// the lock with [AppLockScope.maybeOf] (the shell's route gate, Settings →
/// Security).
class LockGate extends StatelessWidget {
  const LockGate({super.key, required this.lock, required this.child});
  final AppLock lock;
  final Widget child;

  @override
  Widget build(BuildContext context) => AppLockScope(
    lock: lock,
    child: ListenableBuilder(
      listenable: lock,
      child: child,
      builder: (context, app) {
        final locked = lock.locked;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: locked,
              child: ExcludeSemantics(excluding: locked, child: AbsorbPointer(absorbing: locked, child: app)),
            ),
            if (locked) LockScreen(lock: lock),
          ],
        );
      },
    ),
  );
}

/// The app's [AppLock], for the shell's route gate and Settings.
class AppLockScope extends InheritedWidget {
  const AppLockScope({super.key, required this.lock, required super.child});
  final AppLock lock;

  static AppLock? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppLockScope>()?.lock;

  @override
  bool updateShouldNotify(AppLockScope oldWidget) => lock != oldWidget.lock;
}

/// What shows while the app is locked: an opaque page with the lock, and
/// "Unlock" to ask again. While only covered (starting, or in the
/// background with the lock on) it is the bare page background, as the
/// launch screen: the moment of coming back never shows the content, and
/// an app without the lock never flashes a lock.
class LockScreen extends StatelessWidget {
  const LockScreen({super.key, required this.lock});
  final AppLock lock;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    if (lock.state != AppLockState.locked) {
      return ColoredBox(key: const ValueKey('lock-cover'), color: c.background, child: const SizedBox.expand());
    }
    final note = switch (lock.lastResult) {
      LockAuthResult.cancelled => 'Unlock was cancelled.',
      LockAuthResult.failed => "That didn't unlock Money. Try again.",
      _ => null,
    };
    return Material(
      key: const ValueKey('lock-screen'),
      color: c.background,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.page),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Surface(
                padding: const EdgeInsets.fromLTRB(Space.xxl, Space.section, Space.xxl, Space.xxl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The app's mark, not a padlock: it is Money asking.
                    const AppMark(),
                    const SizedBox(height: Space.lg),
                    Text('The Money App is locked', style: sectionHeadingStyle(context), textAlign: TextAlign.center),
                    const SizedBox(height: Space.xs),
                    Text(
                      'Unlock with your fingerprint, face or screen lock.',
                      style: t.bodyMedium?.copyWith(color: c.muted),
                      textAlign: TextAlign.center,
                    ),
                    if (note != null) ...[
                      const SizedBox(height: Space.md),
                      Text(
                        note,
                        key: const ValueKey('lock-note'),
                        style: t.bodySmall?.copyWith(color: c.muted),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: Space.xl),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        // A keyboard's focus lands here, never in the app.
                        autofocus: true,
                        onPressed: lock.authenticating ? null : lock.unlock,
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('Unlock'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
