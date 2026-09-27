import 'dart:async';

/// What a keyboard shortcut asks of a screen other than the one handling
/// it: the shell catches the keys, the hosts screen does the work.
enum AppCommand { search, addHost }

/// Commands from the shell's shortcuts, for whichever screen carries them
/// out.
final StreamController<AppCommand> appCommands =
    StreamController<AppCommand>.broadcast();
