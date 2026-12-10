import 'package:flutter/widgets.dart';

/// Whether nothing is over the page [context] is on: its route is the top
/// one in its navigator, and so is every route that navigator itself sits
/// in. Beside the sidebar, a page lives in the shell's own navigator while
/// dialogs open on the app's, so the page's own route alone would say it's
/// in front under a dialog.
bool routeInFront(BuildContext context) {
  var at = context;
  while (true) {
    final route = ModalRoute.of(at);
    if (route == null) return true;
    if (!route.isCurrent) return false;
    final navigator = route.navigator;
    if (navigator == null) return true;
    at = navigator.context;
  }
}
