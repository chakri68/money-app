import 'package:material_ui/material_ui.dart';

import '../surfaces.dart';
import '../theme.dart';
import 'app_lock.dart';

/// Puts the lock screen over the whole app (the Navigator, so every page,
/// sheet and dialog) while [lock] is not open, and tells it when the app
/// goes to the background and comes back. Placed in `MaterialApp.builder`.
/// Descendants find the lock with [AppLockScope.maybeOf] (the shell's route
/// gate, Settings → Security).
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.lock, required this.child});
  final AppLock lock;
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (s) => switch (s) {
        AppLifecycleState.hidden || AppLifecycleState.paused => widget.lock.background(),
        AppLifecycleState.resumed => widget.lock.foreground(),
        // The shade pulled down, a system dialog: still on screen.
        AppLifecycleState.inactive || AppLifecycleState.detached => null,
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppLockScope(
    lock: widget.lock,
    child: ListenableBuilder(
      listenable: widget.lock,
      // The app stays mounted under the lock (nothing typed is lost) but
      // takes no input and says nothing to accessibility.
      child: widget.child,
      builder: (context, app) {
        final locked = widget.lock.locked;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(excluding: locked, child: AbsorbPointer(absorbing: locked, child: app)),
            if (locked) LockScreen(lock: widget.lock),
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
                    const IconDisc(Icons.lock_outline, size: 56),
                    const SizedBox(height: Space.lg),
                    Text('Money is locked', style: t.titleMedium, textAlign: TextAlign.center),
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
