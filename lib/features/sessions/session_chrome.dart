import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app/app_scope.dart';

/// Hides the phone's system bars and keeps the screen awake while sessions
/// are on screen, and puts both back the moment they are not.
///
/// Driven by whether sessions are actually in front, not whether any exist:
/// a session left running behind the host list must not keep the phone awake
/// or the status bar hidden.
class SessionChrome extends StatefulWidget {
  const SessionChrome({required this.active, required this.child, super.key});

  final bool active;
  final Widget child;

  @override
  State<SessionChrome> createState() => _SessionChromeState();
}

class _SessionChromeState extends State<SessionChrome> {
  bool? _applied;

  static bool get _phone => Platform.isAndroid || Platform.isIOS;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _apply();
  }

  @override
  void didUpdateWidget(SessionChrome old) {
    super.didUpdateWidget(old);
    _apply();
  }

  void _apply() {
    final settings = AppScope.of(context).settings;
    final active = widget.active;
    final key = active && settings.immersive;
    if (_phone && key != _applied) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          key ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ),
      );
    }
    _applied = key;
    unawaited(_wake(active && settings.keepScreenOn));
  }

  static Future<void> _wake(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {
      // Not every Linux desktop offers an inhibitor; sleeping is harmless.
    }
  }

  @override
  void dispose() {
    if (_phone && (_applied ?? false)) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    unawaited(_wake(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
