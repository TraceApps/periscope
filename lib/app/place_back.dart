import 'package:flutter/material.dart';

/// On a phone, the way back to You from a place its four tabs leave out
/// (Account, Settings, the admin places), for their headers' back arrow.
/// Null everywhere else: a tab, or a window with the sidebar.
class PlaceBack extends InheritedWidget {
  const PlaceBack({required this.onBack, required super.child, super.key});

  final VoidCallback? onBack;

  static VoidCallback? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlaceBack>()?.onBack;

  @override
  bool updateShouldNotify(PlaceBack oldWidget) =>
      (onBack == null) != (oldWidget.onBack == null);
}

/// A place's back arrow, where it has one: an AppBar's leading.
Widget? placeBackButton(BuildContext context) {
  final back = PlaceBack.of(context);
  return back == null ? null : BackButton(onPressed: back);
}

/// Account, from anywhere under the shell: Settings' search finds what moved
/// there (sign-in, sync, the server's addresses) and goes to it.
class AccountLink extends InheritedWidget {
  const AccountLink({required this.onOpen, required super.child, super.key});

  final VoidCallback onOpen;

  static VoidCallback? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountLink>()?.onOpen;

  @override
  bool updateShouldNotify(AccountLink oldWidget) => false;
}
