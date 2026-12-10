import 'package:periscope/core/theme/ps_icons.g.dart';
import '../../../core/widgets/dialog_motion.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/password_field.dart';
import '../../../l10n/l10n.dart';
import '../../sessions/session_manager.dart';
import '../../vault/vault.dart';
import '../model/host.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/page_parts.dart';

/// What someone typed to reach a machine: `198.51.100.159`, `desk.local:3390`,
/// `pi@10.0.0.5`, `rdp://[fe80::1]:3389` and the like.
@immutable
class QuickTarget {
  const QuickTarget({
    required this.address,
    this.port,
    this.username,
    this.protocol,
  });

  final String address;
  final int? port;
  final String? username;

  /// Named by a scheme (`ssh://`) or implied by a well-known port.
  final Protocol? protocol;

  /// [input] when it's an address carrying more than an address, as pasted
  /// from somewhere else ("jay@desk.lan:2222", "ssh://desk.lan",
  /// "192.0.2.5:3389"): for the host editor to split into its fields.
  /// [named] says whether the kind was spelled out (`ssh://`), not just
  /// guessed from the port. Null for a plain address, or anything else.
  static ({QuickTarget target, bool named})? pasted(String input) {
    final target = parse(input);
    if (target == null) return null;
    final named = RegExp(
      r'^(rdp|vnc|ssh)://',
      caseSensitive: false,
    ).hasMatch(input.trim());
    if (!named && target.username == null && target.port == null) return null;
    return (target: target, named: named);
  }

  /// Reads [input], or null when it does not look like an address at all.
  /// A lone word ("desk") is taken as a search, not a machine, unless it
  /// has a scheme, a user or a port that says otherwise.
  static QuickTarget? parse(String input) {
    var s = input.trim();
    if (s.isEmpty || s.contains(RegExp(r'\s'))) return null;
    Protocol? protocol;
    final scheme = RegExp(
      r'^(rdp|vnc|ssh)://',
      caseSensitive: false,
    ).firstMatch(s);
    if (scheme != null) {
      protocol = Protocol.fromName(scheme.group(1)!.toLowerCase());
      s = s.substring(scheme.end);
    }
    if (s.endsWith('/')) s = s.substring(0, s.length - 1);
    String? user;
    final at = s.lastIndexOf('@');
    if (at >= 0) {
      user = s.substring(0, at);
      s = s.substring(at + 1);
      if (user.isEmpty) return null;
    }
    String host;
    int? port;
    final bracketed = RegExp(r'^\[([0-9a-fA-F:.]+)\](?::(\d+))?$')
        .firstMatch(s);
    if (bracketed != null) {
      host = bracketed.group(1)!;
      port = int.tryParse(bracketed.group(2) ?? '');
    } else if (':'.allMatches(s).length == 1) {
      final i = s.indexOf(':');
      host = s.substring(0, i);
      port = int.tryParse(s.substring(i + 1));
      if (port == null) return null;
    } else {
      host = s;
    }
    if (port != null && (port < 1 || port > 65535)) return null;
    if (host.isEmpty) return null;

    final ip = InternetAddress.tryParse(host);
    final hostname = RegExp(
      r'^[A-Za-z0-9]([A-Za-z0-9-]{0,62}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,62}[A-Za-z0-9])?)*$',
    ).hasMatch(host);
    if (ip == null && !hostname) return null;
    // "desk" alone is a search; "desk:3389", "me@desk" or "desk.lan" are not.
    final explicit =
        ip != null ||
        host.contains('.') ||
        port != null ||
        user != null ||
        protocol != null;
    if (!explicit) return null;

    protocol ??= switch (port) {
      22 => Protocol.ssh,
      3389 => Protocol.rdp,
      final p? when p >= 5900 && p <= 5999 => Protocol.vnc,
      _ => null,
    };
    return QuickTarget(
      address: host,
      port: port,
      username: user,
      protocol: protocol,
    );
  }
}

/// Turns an `ssh://`, `vnc://` or `rdp://` link into what Quick Connect
/// reads, or null when it isn't one. Understands Microsoft's
/// `rdp://full%20address=s:host:3389&username=s:me` form, an SSH link's
/// `;fingerprint=` and any query, and percent escapes.
String? linkTarget(String link) {
  final m = RegExp(
    r'^(ssh|vnc|rdp)://(.*)$',
    caseSensitive: false,
  ).firstMatch(link.trim());
  if (m == null) return null;
  final scheme = m.group(1)!.toLowerCase();
  var rest = m.group(2)!;
  String decode(String v) {
    try {
      return Uri.decodeComponent(v);
    } catch (_) {
      return v;
    }
  }

  if (scheme == 'rdp' && rest.contains('=')) {
    String? address;
    String? user;
    for (final part in rest.split('&')) {
      final eq = part.indexOf('=');
      if (eq < 0) continue;
      final key = decode(part.substring(0, eq)).toLowerCase().trim();
      var value = decode(part.substring(eq + 1));
      // Values are typed: "s:" for a string.
      if (value.length > 2 && value[1] == ':') value = value.substring(2);
      if (key == 'full address') address = value;
      if (key == 'username') user = value;
    }
    if (address == null || address.isEmpty) return null;
    // "DOMAIN\user" signs in as that user; the domain goes with it.
    rest = user == null || user.isEmpty ? address : '$user@$address';
  } else {
    rest = rest.split('?').first.split('#').first;
    final at = rest.lastIndexOf('@');
    if (at >= 0) {
      // ssh://user;fingerprint=...@host
      final user = rest.substring(0, at).split(';').first;
      rest = '${decode(user)}@${rest.substring(at + 1)}';
    }
  }
  final target = '$scheme://$rest';
  return QuickTarget.parse(target) == null ? null : target;
}

/// Connects to a machine without saving it first, or saves it on the way.
/// [initial] fills the address, as typed in the search bar.
Future<void> showQuickConnect(BuildContext context, {String initial = ''}) =>
    showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: psSheetStyle(context),
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _QuickConnect(initial: initial),
    );

class _QuickConnect extends StatefulWidget {
  const _QuickConnect({required this.initial});

  final String initial;

  @override
  State<_QuickConnect> createState() => _QuickConnectState();
}

class _QuickConnectState extends State<_QuickConnect> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _address = TextEditingController(
    text: widget.initial,
  );
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _label = TextEditingController();
  Protocol _protocol = Protocol.rdp;
  bool _protocolChosen = false;
  bool _save = false;

  @override
  void initState() {
    super.initState();
    _fromAddress();
    _address.addListener(_fromAddress);
  }

  @override
  void dispose() {
    _address.dispose();
    _username.dispose();
    _password.dispose();
    _label.dispose();
    super.dispose();
  }

  /// Follows what the address says (a scheme, a user, a port) until the
  /// user picks a protocol themselves.
  void _fromAddress() {
    final t = QuickTarget.parse(_address.text);
    if (t == null) return;
    setState(() {
      if (!_protocolChosen && t.protocol != null) _protocol = t.protocol!;
      if (t.username != null && _username.text.isEmpty) {
        _username.text = t.username!;
      }
    });
  }

  QuickTarget? get _target => QuickTarget.parse(
    // A bare word is fine here: the user is plainly asking to connect.
    _address.text.contains(RegExp(r'[.:@\[]')) || _address.text.trim().isEmpty
        ? _address.text
        : '${_address.text.trim()}:${_protocol.defaultPort}',
  );

  Future<void> _connect() async {
    if (!_formKey.currentState!.validate()) return;
    final t = _target!;
    final scope = AppScope.of(context);
    final user = _username.text.trim().isEmpty
        ? t.username
        : _username.text.trim();
    final password = _password.text;
    final port = t.port ?? _protocol.defaultPort;
    final Host host;
    // Saved, but its password couldn't be kept (no keychain): this
    // connection still uses it, and it's said.
    var unkept = false;
    if (_save) {
      host = await scope.hosts.add(
        label: _label.text.trim().isEmpty ? t.address : _label.text.trim(),
        address: t.address,
        protocol: _protocol,
        port: port,
        username: user,
      );
      if (password.isNotEmpty) {
        try {
          await scope.vault.setPassword(host.id, password);
        } on VaultUnavailable {
          unkept = true;
        }
      }
    } else {
      host = Host(
        id: 'quick:${const Uuid().v4()}',
        label: port == _protocol.defaultPort ? t.address : '${t.address}:$port',
        address: t.address,
        protocol: _protocol,
        port: port,
        username: user,
      );
    }
    if (!mounted) return;
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    if (unkept) {
      messenger.toast(l.savedWithoutPassword(host.label, l.keychainUnavailableWhy), error: true);
    }
    scope.sessions.open(
      host,
      _protocol == Protocol.ssh ? SessionKind.terminal : SessionKind.desktop,
      password: (_save && !unkept) || password.isEmpty ? null : password,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final needsUser = _protocol != Protocol.vnc;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Tk.s5, 0, Tk.s5, Tk.s5),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(PsIcons.navigationArrow, color: c.accent),
                  const SizedBox(width: Tk.s2),
                  Text(l.quickTitle, style: t.titleLarge),
                ],
              ),
              const SizedBox(height: Tk.s2),
              Text(l.quickIntro, style: t.bodyMedium),
              const SizedBox(height: Tk.s4),
              LabeledField(label: l.editorAddress, child: TextFormField(
                controller: _address,
                autofocus: widget.initial.isEmpty,
                autocorrect: false,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: l.quickAddressHint,
                  prefixIcon: const Icon(PsIcons.mapPin, size: 20),
                ),
                validator: (v) =>
                    _target == null ? l.quickAddressInvalid : null,
              )),
              const SizedBox(height: Tk.s3),
              PillChoice<Protocol>(
                options: <PillOption<Protocol>>[
                  for (final p in <Protocol>[
                    Protocol.rdp,
                    Protocol.vnc,
                    Protocol.ssh,
                  ])
                    PillOption<Protocol>(p, p.label),
                ],
                value: _protocol,
                onChanged: (s) => setState(() {
                  _protocol = s;
                  _protocolChosen = true;
                }),
              ),
              const SizedBox(height: Tk.s3),
              if (needsUser) ...<Widget>[
                LabeledField(label: l.editorUsername, child: TextFormField(
                  controller: _username,
                  autocorrect: false,
                  autofocus: widget.initial.isNotEmpty,
                  textInputAction: _protocol == Protocol.ssh
                      ? TextInputAction.go
                      : TextInputAction.next,
                  onFieldSubmitted: (_) {
                    if (_protocol == Protocol.ssh) _connect();
                  },
                  decoration: InputDecoration(
                    prefixIcon: const Icon(
                      PsIcons.userRectangle,
                      size: 20,
                    ),
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty && _target?.username == null
                      ? l.quickNeedsUser
                      : null,
                )),
                const SizedBox(height: Tk.s3),
              ],
              if (_protocol != Protocol.ssh) ...<Widget>[
                PasswordField(
                  controller: _password,
                  onSubmitted: (_) => _connect(),
                ),
                const SizedBox(height: Tk.s2),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.quickSave),
                subtitle: Text(l.quickSaveBody),
                value: _save,
                onChanged: (v) => setState(() => _save = v),
              ),
              if (_save) ...<Widget>[
                LabeledField(label: l.editorName, child: TextFormField(
                  controller: _label,
                  decoration: InputDecoration(
                    hintText: _target?.address,
                    prefixIcon: const Icon(PsIcons.identificationBadge, size: 20),
                  ),
                )),
                const SizedBox(height: Tk.s3),
              ],
              const SizedBox(height: Tk.s3),
              FilledButton.icon(
                onPressed: _connect,
                icon: const Icon(PsIcons.plugsConnected, size: 18),
                label: Text(l.commonConnect),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
