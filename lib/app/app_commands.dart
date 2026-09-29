import 'dart:async';

/// What a keyboard shortcut or the sidebar asks of a screen other than the
/// one handling it: the shell catches it, the hosts screen does the work.
enum AppCommand { search, addHost, quickConnect, findHosts, wake, importHosts }

/// Commands from the shell's shortcuts, for whichever screen carries them
/// out.
final StreamController<AppCommand> appCommands =
    StreamController<AppCommand>.broadcast();
