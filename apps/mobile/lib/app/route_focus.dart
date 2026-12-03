import 'package:flutter/foundation.dart';

import 'routes.dart';

/// A route handed to the page that shows it (F4): the shell's one handler
/// (`AppShell.open` → `RouteOpener`) switches the tab, then gives the page
/// what only it can do (Activity's day, week and filter; later the Splits
/// tab's person). The page takes it when it is built or told, once: a page
/// rebuilt later never applies it again, and a link that comes before the
/// page has its data waits here until it has.
class RouteFocus<R extends AppRoute> extends ChangeNotifier {
  R? _pending;

  /// Hands [route] to the page (it applies it at once if it is showing).
  void open(R route) {
    _pending = route;
    notifyListeners();
  }

  /// The route waiting, if any; it is no longer waiting after this.
  R? take() {
    final r = _pending;
    _pending = null;
    return r;
  }
}
