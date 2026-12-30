import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../transfer/transfer_folder.dart';
import '../../../app/app_scope.dart';
import '../../backup/host_mirror.dart';
import '../../../core/settings/settings_store.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/password_field.dart';
import '../../../l10n/l10n.dart';
import '../../keys/keys_screen.dart';
import '../../wake/wake_via_picker.dart';
import '../../../core/platform/monitor_span.dart';
import '../model/desktop_effects.dart';
import '../data/tags.dart';
import '../model/host.dart';
import 'host_card.dart';
import 'host_delete.dart';
import '../../session/keyboard_layouts.dart';
import '../../session/layout_names.dart';
import '../model/host_os.dart';
import 'os_badge.dart';
import 'quick_connect.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/ps_select.dart';
import '../../server/manage/computer_bulk.dart';
import '../../server/manage/manage_common.dart' show confirmAction;
import '../../vault/vault.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/dialog_motion.dart';

/// Add or edit a host. Returns true when something was saved or deleted.
/// Edits [existing], or adds a new host, optionally pre-filled from
/// [template] (a discovered host, say).
///
/// Full screen on a phone, where a dialog would leave the keyboard no room;
/// a roomy dialog anywhere wider, in two columns on a big screen so it
/// needs less scrolling.
/// [agentTip]: the tip on an RDP or VNC host of what Periscope Agent adds,
/// from the Computers list only (never in a session), as the web console's.
Future<bool> showHostEditor(
  BuildContext context, {
  Host? existing,
  Host? template,
  bool agentTip = false,
}) async {
  final width = MediaQuery.sizeOf(context).width;
  final compact = width < 600;
  final wide = width >= 1000 && verticalHingeX(context) == null;
  final result = await showPsDialog<bool>(
    context: context,
    builder: (_) {
      final editor = _HostEditor(
        existing: existing,
        template: template,
        agentTip: agentTip,
        fullscreen: compact,
        twoColumns: wide,
      );
      if (compact) return Dialog.fullscreen(child: editor);
      return Dialog(
        insetPadding: const EdgeInsets.all(Tk.s5),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wide ? 940 : 600,
            maxHeight: 820,
          ),
          child: editor,
        ),
      );
    },
  );
  return result ?? false;
}

class _HostEditor extends StatefulWidget {
  const _HostEditor({
    required this.fullscreen,
    this.twoColumns = false,
    this.existing,
    this.template,
    this.agentTip = false,
  });

  final Host? existing;

  /// The Periscope Agent tip may show (opened from the Computers list).
  final bool agentTip;

  /// Starting values for a new host.
  final Host? template;
  final bool fullscreen;

  /// Laid out in two columns, in a dialog on a big screen.
  final bool twoColumns;

  @override
  State<_HostEditor> createState() => _HostEditorState();
}

class _HostEditorState extends State<_HostEditor> {
  /// Settings the user has asked to customize for this host, shown even
  /// while still on the app default.
  final Set<String> _shownOverrides = <String>{};

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _label;
  late final TextEditingController _address;
  late final TextEditingController _port;
  late final TextEditingController _username;
  late final TextEditingController _notes;
  late final TextEditingController _group;
  late final TextEditingController _password;
  late final TextEditingController _mac;
  late final TextEditingController _gateway;
  late final TextEditingController _gatewayUser;
  late final TextEditingController _gatewayPassword;

  late Protocol _protocol;
  late AuthMode _authMode;
  late List<String> _tags;
  String? _sshKeyId;
  Resolution? _resolution;
  String? _jumpHostId;
  String? _wakeViaId;
  QualityPreset? _quality;
  bool? _playAudio;

  /// RDP desktop effects, each null to follow Quality.
  final Map<DesktopEffect, bool?> _effects = <DesktopEffect, bool?>{};
  RemoteLayout? _keyboardLayout;
  bool? _shareClipboard;
  bool? _shareFolder;
  bool? _microphone;
  bool _forwardAgent = false;
  bool _viewOnly = false;
  bool _webPrivate = false;
  bool _allMonitors = false;

  /// Whether this computer can spread a session across its monitors.
  late final Future<bool> _canSpan = MonitorSpan.instance.supported;
  bool _saving = false;

  /// Tracks whether the user has hand-edited the port. Until they do, changing
  /// protocol retargets the port to that protocol's default, which is what
  /// people expect; after they do, we never overwrite their value.
  bool _portTouched = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final h = widget.existing ?? widget.template;
    _protocol = h?.protocol ?? Protocol.ssh;
    _authMode = h?.authMode ?? AuthMode.auto;
    _sshKeyId = h?.sshKeyId;
    _resolution = h?.resolution;
    _jumpHostId = h?.jumpHostId;
    _wakeViaId = h?.wakeViaId;
    _quality = h?.quality;
    _playAudio = h?.playAudio;
    _effects
      ..[DesktopEffect.wallpaper] = h?.wallpaper
      ..[DesktopEffect.animations] = h?.animations
      ..[DesktopEffect.visualStyles] = h?.visualStyles
      ..[DesktopEffect.fontSmoothing] = h?.fontSmoothing;
    _keyboardLayout = h?.keyboardLayout;
    _shareClipboard = h?.shareClipboard;
    _shareFolder = h?.shareFolder;
    _microphone = h?.microphone;
    _forwardAgent = h?.forwardAgent ?? false;
    _viewOnly = h?.viewOnly ?? false;
    _webPrivate = h?.webPrivate ?? false;
    _allMonitors = h?.allMonitors ?? false;
    _tags = <String>[...?h?.tags];
    _label = TextEditingController(text: h?.label ?? '');
    _address = TextEditingController(text: h?.address ?? '');
    _port = TextEditingController(text: '${h?.port ?? _protocol.defaultPort}');
    _username = TextEditingController(text: h?.username ?? '');
    _notes = TextEditingController(text: h?.notes ?? '');
    _group = TextEditingController(text: h?.group ?? '');
    _password = TextEditingController();
    _mac = TextEditingController(text: h?.macAddress ?? '');
    _gateway = TextEditingController(text: h?.gateway ?? '');
    _gatewayUser = TextEditingController(text: h?.gatewayUsername ?? '');
    _gatewayPassword = TextEditingController();
    _portTouched = h != null && h.port != h.protocol.defaultPort;
    _addressWas = _address.text;
    _addressFocus.addListener(() {
      if (!_addressFocus.hasFocus) _splitAddress();
    });
    _opened = _snapshot();
    // Whether there's a saved password to forget.
    final existing = widget.existing;
    if (existing != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final saved = await AppScope.of(context).vault.password(existing.id);
        if (mounted && saved != null && saved.isNotEmpty) {
          setState(() => _hasSavedPassword = true);
        }
      });
    }
  }

  /// This host has a password in the keychain.
  bool _hasSavedPassword = false;

  final FocusNode _addressFocus = FocusNode();
  String _addressWas = '';

  /// An address that carries its user, port or kind ("jay@desk.lan:2222",
  /// "ssh://desk.lan"), as Quick Connect reads one: each part to its own
  /// field, so what's saved as the address is only the address.
  void _splitAddress() {
    final got = QuickTarget.pasted(_address.text);
    if (got == null) return;
    final t = got.target;
    setState(() {
      // The kind only when it was spelled out; a port alone doesn't pick it.
      if (got.named && t.protocol != null && t.protocol != _protocol) {
        _onProtocolChanged(t.protocol!);
      }
      _address.text = t.address;
      _addressWas = t.address;
      if (t.port != null) {
        _port.text = '${t.port}';
        _portTouched = true;
      }
      if (t.username != null) _username.text = t.username!;
    });
  }

  /// Everything the form holds, as it opened: what closing would lose.
  late final String _opened;

  String _snapshot() => <Object?>[
    _label.text,
    _address.text,
    _port.text,
    _username.text,
    _notes.text,
    _group.text,
    _password.text,
    _mac.text,
    _gateway.text,
    _gatewayUser.text,
    _gatewayPassword.text,
    _protocol,
    _authMode,
    _tags.join(','),
    _sshKeyId,
    _resolution == null ? null : '${_resolution!.width}x${_resolution!.height}',
    _jumpHostId,
    _wakeViaId,
    _quality,
    _playAudio,
    for (final e in DesktopEffect.values) _effects[e],
    _keyboardLayout,
    _shareClipboard,
    _shareFolder,
    _microphone,
    _forwardAgent,
    _viewOnly,
    _webPrivate,
    _allMonitors,
    _forgetPassword,
  ].join('\u0001');

  /// Something was changed since the editor opened.
  bool get _dirty => _snapshot() != _opened;

  /// Forget Saved Password was chosen: the stored one goes when saved.
  bool _forgetPassword = false;

  /// Closes without saving: at once when nothing was changed; otherwise
  /// only after "Discard Changes?" (a click beside the dialog, Escape, the
  /// back gesture, the X and Cancel all come here).
  Future<void> _close() async {
    if (_saving) return;
    if (_dirty) {
      final l = context.l10n;
      final discard = await showPsDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: DialogTitle(l.editorDiscardTitle),
          content: Text(l.editorDiscardBody),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l.editorKeepEditing),
            ),
            FilledButton(
              style: dangerButtonStyle(ctx),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l.commonDiscard),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    Navigator.of(context).pop(false);
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _group,
      _label,
      _address,
      _port,
      _username,
      _notes,
      _password,
      _mac,
      _gateway,
      _gatewayUser,
      _gatewayPassword,
    ]) {
      c.dispose();
    }
    _addressFocus.dispose();
    super.dispose();
  }

  void _onProtocolChanged(Protocol p) {
    setState(() {
      _protocol = p;
      if (!_portTouched) _port.text = '${p.defaultPort}';
      // RDP always takes a size, so it has no "the server's own".
      if (p == Protocol.rdp && _resolution == Resolution.server) {
        _resolution = null;
      }
    });
  }

  Future<void> _save() async {
    _splitAddress();
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await _saveNow();
    } finally {
      // Whatever happened, the editor never sits on a spinner for good.
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveNow() async {
    final scope = AppScope.of(context);
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final ssh = _protocol.overSsh;
    final rdp = _protocol == Protocol.rdp;
    // A password typed with no keychain to keep it in (Linux with no Secret
    // Service, a locked one): asked before anything is saved, rather than
    // the host saved and the password lost without a word.
    final label = _label.text.trim().isEmpty
        ? _address.text.trim()
        : _label.text.trim();
    final typedSecret =
        _password.text.isNotEmpty ||
        (rdp &&
            _gateway.text.trim().isNotEmpty &&
            _gatewayPassword.text.isNotEmpty);
    var keepSecrets = true;
    if (typedSecret && !await scope.vault.available()) {
      if (!mounted) return;
      final go = await confirmAction(
        context,
        title: l.editorSaveWithoutPasswordTitle,
        body: l.editorSaveWithoutPasswordBody(l.keychainUnavailableWhy, label),
        action: l.editorSaveWithoutPassword,
        danger: false,
      );
      if (!go || !mounted) return;
      keepSecrets = false;
    }
    // Overrides only mean something for the protocols that use them; a host
    // switched to SSH or SFTP drops them rather than carrying them around
    // unseen.
    // VNC uses quality too: how much JPEG a Tight server may send.
    final quality = ssh ? null : _quality;
    final playAudio = rdp ? _playAudio : null;
    bool? effect(DesktopEffect e) => rdp ? _effects[e] : null;
    final keyboardLayout = rdp ? _keyboardLayout : null;
    final shareFolder = rdp ? _shareFolder : null;
    final microphone = rdp ? _microphone : null;
    final gateway = rdp && _gateway.text.trim().isNotEmpty
        ? _gateway.text.trim()
        : null;
    final gatewayUser = gateway != null && _gatewayUser.text.trim().isNotEmpty
        ? _gatewayUser.text.trim()
        : null;
    final shareClipboard = ssh ? null : _shareClipboard;
    final notes = _notes.text.trim().isEmpty ? null : _notes.text.trim();
    final group = _group.text.trim().isEmpty ? null : _group.text.trim();

    final existing = widget.existing;
    final String id;
    if (existing == null) {
      final created = await scope.hosts.add(
        label: _label.text,
        address: _address.text,
        protocol: _protocol,
        port: int.parse(_port.text),
        username: _username.text,
        macAddress: _mac.text.trim().isEmpty ? null : _mac.text,
        authMode: _authMode,
        tags: _tags,
        sshKeyId: ssh ? _sshKeyId : null,
        resolution: ssh ? null : _desktopResolution,
        jumpHostId: _jumpHostId,
        wakeViaId: _wakeViaId,
        quality: quality,
        playAudio: playAudio,
        shareClipboard: shareClipboard,
        keyboardLayout: keyboardLayout,
      );
      id = created.id;
      final forwardAgent = _protocol == Protocol.ssh && _forwardAgent;
      final viewOnly = !ssh && _viewOnly;
      if (shareFolder != null ||
          viewOnly ||
          (rdp && _allMonitors) ||
          DesktopEffect.values.any((e) => effect(e) != null) ||
          microphone != null ||
          gateway != null ||
          notes != null ||
          group != null ||
          forwardAgent ||
          _webPrivate) {
        await scope.hosts.update(
          created.copyWith(
            webPrivate: _webPrivate,
            forwardAgent: forwardAgent,
            viewOnly: viewOnly,
            allMonitors: rdp && _allMonitors,
            wallpaper: effect(DesktopEffect.wallpaper),
            animations: effect(DesktopEffect.animations),
            visualStyles: effect(DesktopEffect.visualStyles),
            fontSmoothing: effect(DesktopEffect.fontSmoothing),
            group: group,
            shareFolder: shareFolder,
            microphone: microphone,
            gateway: gateway,
            gatewayUsername: gatewayUser,
            notes: notes,
          ),
        );
      }
    } else {
      id = existing.id;
      await scope.hosts.update(
        existing.copyWith(
          label: _label.text.trim(),
          address: _address.text.trim(),
          protocol: _protocol,
          port: int.parse(_port.text),
          username: _username.text.trim(),
          clearUsername: _username.text.trim().isEmpty,
          macAddress: normalizeMac(_mac.text),
          clearMac: _mac.text.trim().isEmpty,
          authMode: _authMode,
          tags: _tags,
          sshKeyId: ssh ? _sshKeyId : null,
          clearSshKey: !ssh || _sshKeyId == null,
          resolution: ssh ? null : _desktopResolution,
          clearResolution: ssh || _desktopResolution == null,
          jumpHostId: _jumpHostId,
          clearJumpHost: _jumpHostId == null,
          wakeViaId: _wakeViaId,
          clearWakeVia: _wakeViaId == null,
          quality: quality,
          clearQuality: quality == null,
          playAudio: playAudio,
          clearPlayAudio: playAudio == null,
          shareClipboard: shareClipboard,
          clearShareClipboard: shareClipboard == null,
          keyboardLayout: keyboardLayout,
          clearKeyboardLayout: keyboardLayout == null,
          shareFolder: shareFolder,
          clearShareFolder: shareFolder == null,
          microphone: microphone,
          clearMicrophone: microphone == null,
          gateway: gateway,
          clearGateway: gateway == null,
          gatewayUsername: gatewayUser,
          clearGatewayUsername: gatewayUser == null,
          notes: notes,
          clearNotes: notes == null,
          group: group,
          clearGroup: group == null,
          forwardAgent: _protocol == Protocol.ssh && _forwardAgent,
          viewOnly: !ssh && _viewOnly,
          webPrivate: _webPrivate,
          allMonitors: rdp && _allMonitors,
          wallpaper: effect(DesktopEffect.wallpaper),
          clearWallpaper: effect(DesktopEffect.wallpaper) == null,
          animations: effect(DesktopEffect.animations),
          clearAnimations: effect(DesktopEffect.animations) == null,
          visualStyles: effect(DesktopEffect.visualStyles),
          clearVisualStyles: effect(DesktopEffect.visualStyles) == null,
          fontSmoothing: effect(DesktopEffect.fontSmoothing),
          clearFontSmoothing: effect(DesktopEffect.fontSmoothing) == null,
        ),
      );
    }

    // Only overwrite the stored secret when the field was actually filled in,
    // so editing a host without retyping the password does not wipe it. The
    // host is saved either way; a password the keychain wouldn't take is
    // said, not lost in silence.
    var lost = false;
    Future<void> keep(Future<void> Function() write, {bool typed = true}) async {
      try {
        await write();
      } on VaultUnavailable {
        lost |= typed;
      }
    }

    if (_password.text.isNotEmpty && keepSecrets) {
      await keep(() => scope.vault.setPassword(id, _password.text));
    } else if (_forgetPassword) {
      // Forget Saved Password: the one way an empty field clears it.
      await keep(() => scope.vault.setPassword(id, null), typed: false);
    }
    if (gateway == null) {
      await keep(() => scope.vault.setGatewayPassword(id, null), typed: false);
    } else if (_gatewayPassword.text.isNotEmpty && keepSecrets) {
      await keep(() => scope.vault.setGatewayPassword(id, _gatewayPassword.text));
    }
    if (lost) {
      messenger.toast(l.savedWithoutPassword(label, l.keychainUnavailableWhy), error: true);
    }

    if (mounted) Navigator.of(context).pop(true);
  }

  /// The size to save; the server's own size means nothing to RDP, which
  /// then matches the window.
  Resolution? get _desktopResolution =>
      _protocol == Protocol.rdp && _resolution == Resolution.server
      ? null
      : _resolution;

  /// Delete, as the card's menu has it: the same question (naming the
  /// hosts that connect or wake through this one) and the same deletion.
  Future<void> _delete() async {
    final host = widget.existing;
    if (host == null) return;
    if (!await deleteHostAsking(context, host) || !mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Never popped from under an edit: a click beside the dialog, Escape
    // and the back gesture ask first when something was changed.
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_close());
    },
    child: _content(context),
  );

  Widget _content(BuildContext context) {
    final l = context.l10n;
    final title = _isEdit ? l.editorEditTitle : l.editorAddTitle;
    final padding = EdgeInsets.fromLTRB(
      widget.fullscreen ? Tk.s4 : Tk.s5,
      0,
      widget.fullscreen ? Tk.s4 : Tk.s5,
      Tk.s6,
    );
    final sections = _sections(context);
    final form = Form(
      key: _formKey,
      child: Builder(
        builder: (context) {
          final split = sections.indexWhere((w) => w is _ColumnBreak);
          // Chosen once, as it opens: the fields rebuilt mid-edit by a
          // window crossing a width would lose focus and what they showed.
          if (!widget.twoColumns || split < 0) {
            return ListView(padding: padding, children: sections);
          }
          // Two columns under the protocol: how to reach the host on the
          // left, everything else on the right.
          Widget column(List<Widget> children) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          );
          return SingleChildScrollView(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ...sections.take(2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(child: column(sections.sublist(2, split))),
                    const SizedBox(width: Tk.s6),
                    Expanded(child: column(sections.sublist(split + 1))),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    if (widget.fullscreen) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l.commonClose,
            icon: const Icon(PsIcons.x),
            onPressed: () => unawaited(_close()),
          ),
          title: Text(title),
          actions: <Widget>[
            Padding(
              padding: const EdgeInsets.only(right: Tk.s2),
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_isEdit ? l.editorSave : l.editorAdd),
              ),
            ),
          ],
        ),
        body: form,
      );
    }

    final c = PsColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s5, Tk.s3, Tk.s2, 0),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: l.commonClose,
                icon: const Icon(PsIcons.x),
                onPressed: () => unawaited(_close()),
              ),
            ],
          ),
        ),
        Flexible(child: form),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.border)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s3),
            child: Row(
              children: <Widget>[
                if (_isEdit)
                  TextButton.icon(
                    onPressed: _saving ? null : _delete,
                    style: TextButton.styleFrom(foregroundColor: c.danger),
                    icon: const Icon(PsIcons.trash, size: 18),
                    label: Text(l.editorDeleteHost),
                  ),
                const Spacer(),
                TextButton(
                  // Asks first when something was changed, as the X does.
                  onPressed: _saving ? null : () => unawaited(_close()),
                  child: Text(l.commonCancel),
                ),
                const SizedBox(width: Tk.s2),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_isEdit ? l.editorSave : l.editorAdd),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _sections(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final small = Theme.of(context).textTheme.bodySmall;
    final mono = monoStyle(context, size: 14, color: c.textPrimary);
    final ssh = _protocol.overSsh;
    final rdp = _protocol == Protocol.rdp;
    // The agent has no sign-in, display size or relays of its own yet.
    final agent = _protocol == Protocol.agent;
    final settings = AppScope.of(context).settings;
    String? required(String? v) =>
        (v == null || v.trim().isEmpty) ? l.editorRequired : null;

    return <Widget>[
      _Section(title: l.editorSectionProtocol),
      _ProtocolPicker(
        value: _protocol,
        onChanged: _onProtocolChanged,
        agent: widget.existing?.protocol == Protocol.agent,
      ),
      // One of your own RDP or VNC computers, with a server to add it to:
      // what Periscope Agent would add, once, until dismissed. Never in a
      // session.
      if (_isEdit &&
          widget.agentTip &&
          (rdp || _protocol == Protocol.vnc) &&
          !settings.agentTipDismissed)
        if (AppScope.of(context).server case final server?)
          // Following the sign-in: gone if it's signed out while open.
          ListenableBuilder(
            listenable: server,
            builder: (context, _) => !server.signedIn || server.needsSignIn
                ? const SizedBox.shrink()
                : _AgentTip(
                    onAdd: () =>
                        showAddComputer(context, server, another: true),
                    onDismiss: () async {
                      await settings.setAgentTipDismissed(true);
                      if (mounted) setState(() {});
                    },
                  ),
          ),

      _Section(title: l.editorSectionConnection),
      LabeledField(label: l.editorName, child: TextFormField(
        controller: _label,
        autofocus: !_isEdit && widget.template == null,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          hintText: l.editorNameHint,
        ),
        validator: required,
      )),
      const SizedBox(height: Tk.s3),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 3,
            child: LabeledField(label: l.editorAddress, child: TextFormField(
              controller: _address,
              focusNode: _addressFocus,
              // Pasted whole ("jay@desk.lan:2222", "ssh://desk.lan"): into
              // its fields at once; typed, when the field is left.
              onChanged: (v) {
                final pasted = v.length - _addressWas.length > 1;
                _addressWas = v;
                if (pasted) _splitAddress();
              },
              style: mono,
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                hintText: '192.168.1.20',
              ),
              validator: required,
            )),
          ),
          const SizedBox(width: Tk.s2),
          Expanded(
            child: LabeledField(label: l.editorPort, child: TextFormField(
              controller: _port,
              onChanged: (_) => _portTouched = true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              style: mono,
              decoration: InputDecoration(),
              validator: (v) {
                final n = int.tryParse(v ?? '');
                if (n == null || n < 1 || n > 65535) {
                  return l.editorPortInvalid;
                }
                return null;
              },
            )),
          ),
        ],
      ),
      // VNC signs in with a password alone; only a Mac's own sign-in takes
      // a username, and the field says so.
      if (!agent) ...<Widget>[
        const SizedBox(height: Tk.s3),
        LabeledField(label: _protocol == Protocol.vnc
                ? l.editorVncUsername
                : l.editorUsername, child: TextFormField(
          controller: _username,
          autocorrect: false,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            helperText: _protocol == Protocol.vnc
                ? l.editorVncUsernameHelper
                : null,
          ),
        )),
        const SizedBox(height: Tk.s3),
        PasswordField(
          controller: _password,
          labelText: l.editorPassword,
          hintText: _isEdit ? l.editorPasswordUnchanged : null,
          helperText: _protocol == Protocol.vnc
              ? l.editorVncPasswordHelper
              : l.editorPasswordHelper,
        ),
        // An empty field leaves the saved password as it is, so clearing
        // it is its own choice (and undone until Save).
        if (_isEdit && _hasSavedPassword)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _forgetPassword
                ? Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: Tk.s2,
                    children: <Widget>[
                      Text(
                        l.editorPasswordWillForget,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => _forgetPassword = false),
                        child: Text(l.editorKeepPassword),
                      ),
                    ],
                  )
                : TextButton.icon(
                    onPressed: () => setState(() {
                      _forgetPassword = true;
                      _password.clear();
                    }),
                    icon: const Icon(PsIcons.trash, size: 16),
                    label: Text(l.editorForgetPassword),
                  ),
          ),
      ],
      if (ssh) ...<Widget>[
        const SizedBox(height: Tk.s4),
        _KeyPicker(
          value: _sshKeyId,
          onChanged: (id) => setState(() => _sshKeyId = id),
        ),
        // A terminal's own setting; files and power actions never lend it.
        if (_protocol == Protocol.ssh) ...<Widget>[
          const SizedBox(height: Tk.s2),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _forwardAgent,
            onChanged: (v) => setState(() => _forwardAgent = v),
            title: Text(l.editorForwardAgent),
            subtitle: Text(l.editorForwardAgentBody),
            isThreeLine: true,
          ),
        ],
      ],
      if (rdp) ...<Widget>[
        const SizedBox(height: Tk.s4),
        LabeledField(label: l.editorAuth, child: PsSelect<AuthMode>(
          value: _authMode,
          decoration: InputDecoration(
            helperText: l.editorAuthHelp,
            helperMaxLines: 3,
          ),
          options: <(AuthMode, String)>[
            for (final m in AuthMode.values) (m, authModeLabel(m, l)),
          ],
          onChanged: (m) => setState(() => _authMode = m),
        )),
      ],

      if (!ssh) _Section(title: l.editorSectionDisplay),
      if (!ssh && !agent) ...<Widget>[
        LabeledField(label: l.editorResolution, child: PsSelect<Resolution?>(
          value: rdp && _resolution == Resolution.server ? null : _resolution,
          decoration: InputDecoration(
            helperText: _resolution == null
                ? (rdp
                      ? l.editorResolutionMatchBody
                      : l.editorResolutionMatchVncBody)
                : _resolution == Resolution.server
                ? l.editorResolutionServerBody
                : (rdp
                      ? l.editorResolutionFixedBody
                      : l.editorResolutionFixedVncBody),
            helperMaxLines: 3,
          ),
          options: <(Resolution?, String)>[
            (null, l.editorResolutionMatch),
            // An RDP server always takes a size from the client.
            if (!rdp) (Resolution.server, l.editorResolutionServer),
            for (final r in <Resolution>{
              ...Resolution.presets,
              if (_resolution != Resolution.server) ?_resolution,
            })
              (r, r.label),
          ],
          onChanged: (r) => setState(() => _resolution = r),
        )),
      ],
      // Only where this computer can: Windows, KDE Plasma, X11.
      if (rdp)
        FutureBuilder<bool>(
          future: _canSpan,
          builder: (context, can) => can.data ?? false
              ? SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _allMonitors,
                  onChanged: (v) => setState(() => _allMonitors = v),
                  title: Text(l.editorAllMonitors),
                  subtitle: Text(l.editorAllMonitorsBody),
                  isThreeLine: true,
                )
              : const SizedBox.shrink(),
        ),
      if (!ssh)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _viewOnly,
          onChanged: (v) => setState(() => _viewOnly = v),
          title: Text(l.editorViewOnly),
          subtitle: Text(l.editorViewOnlyBody),
          isThreeLine: true,
        ),

      // Where the server lists this device's hosts, a way to keep this one off.
      if (AppScope.of(context).settings.syncWeb &&
          MirrorHost.mirrors(
            Host(id: '', label: '', address: '', protocol: _protocol, port: 1),
          ))
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _webPrivate,
          onChanged: (v) => setState(() => _webPrivate = v),
          title: Text(l.editorWebPrivate),
          subtitle: Text(l.editorWebPrivateBody),
          isThreeLine: true,
        ),

      const _ColumnBreak(),
      _Section(title: l.editorSectionNetwork),
      // SSH too, as OpenSSH's ProxyJump: a server behind a bastion. Not the
      // agent: its stream is UDP, which an SSH tunnel doesn't carry.
      if (!agent) ...<Widget>[
        _JumpPicker(
          value: _jumpHostId,
          excludeId: widget.existing?.id,
          onChanged: (id) => setState(() => _jumpHostId = id),
        ),
        const SizedBox(height: Tk.s3),
      ],
      LabeledField(label: l.editorMac, child: TextFormField(
        controller: _mac,
        style: mono,
        autocorrect: false,
        decoration: InputDecoration(
          hintText: '00:11:22:33:44:55',
          helperText: l.editorMacHelp,
          helperMaxLines: 2,
        ),
        validator: (v) {
          if (v == null || v.trim().isEmpty) return null;
          return normalizeMac(v) == null ? l.editorMacInvalid : null;
        },
      )),
      const SizedBox(height: Tk.s3),
      WakeViaPicker(
        value: _wakeViaId,
        hosts: AppScope.of(context).hosts.hosts
            .where(
              (h) => h.protocol == Protocol.ssh && h.id != widget.existing?.id,
            )
            .toList(),
        none: l.editorWakeDirect,
        helper: l.editorWakeThroughHelp,
        onChanged: (id) => setState(() => _wakeViaId = id),
      ),

      if (rdp) ...<Widget>[
        _Section(title: l.editorSectionGateway),
        Text(l.editorGatewayBody, style: small),
        const SizedBox(height: Tk.s3),
        LabeledField(label: l.editorGateway, child: TextFormField(
          controller: _gateway,
          style: mono,
          autocorrect: false,
          keyboardType: TextInputType.url,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: l.editorGatewayHint,
            prefixIcon: const Icon(PsIcons.bridge, size: 20),
          ),
          validator: (v) => (v ?? '').trim().isNotEmpty && _jumpHostId != null
              ? l.editorGatewayWithJump
              : null,
        )),
        if (_gateway.text.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: Tk.s3),
          LabeledField(label: l.editorGatewayUsername, child: TextFormField(
            controller: _gatewayUser,
            autocorrect: false,
            decoration: InputDecoration(
              helperText: l.editorGatewayUsernameHelp,
            ),
          )),
          const SizedBox(height: Tk.s3),
          PasswordField(
            controller: _gatewayPassword,
            labelText: l.editorGatewayPassword,
            helperText: l.editorGatewayPasswordHelp,
          ),
        ],
      ],

      _Section(title: l.editorSectionTags),
      _GroupField(
        controller: _group,
        groups: AppScope.of(context).hosts.allGroups,
      ),
      const SizedBox(height: Tk.s4),
      _TagEditor(
        tags: _tags,
        suggestions: AppScope.of(context).hosts.allTags,
        onChanged: (t) => setState(() => _tags = t),
      ),

      _Section(title: l.editorSectionNotes),
      TextFormField(
        controller: _notes,
        minLines: 2,
        maxLines: 6,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: l.editorNotesHint,
          helperText: l.editorNotesHelper,
          helperMaxLines: 2,
        ),
      ),

      if (widget.existing?.os case final os?) ...<Widget>[
        _Section(title: l.editorSectionSystem),
        _SystemInfo(os: os),
      ],

      if (!ssh && !agent) ...<Widget>[
        _Section(title: l.editorSectionOverrides),
        ..._overrides(context, settings, rdp, small),
      ],

      if (_isEdit && widget.fullscreen) ...<Widget>[
        const SizedBox(height: Tk.s6),
        OutlinedButton.icon(
          onPressed: _saving ? null : _delete,
          style: OutlinedButton.styleFrom(
            foregroundColor: c.danger,
            side: BorderSide(color: c.danger.withValues(alpha: 0.5)),
          ),
          icon: const Icon(PsIcons.trash, size: 18),
          label: Text(l.editorDeleteHost),
        ),
      ],
    ];
  }

  /// The settings this host has its own way, each with a way back to the
  /// app's; then a button to customize another. A host that follows
  /// Settings in everything shows just the button, rather than a column of
  /// "App Default" fields.
  List<Widget> _overrides(
    BuildContext context,
    SettingsStore settings,
    bool rdp,
    TextStyle? small,
  ) {
    final l = context.l10n;
    final onOff = <bool, String>{true: l.editorOn, false: l.editorOff};
    final all = <_OverrideSpec>[
      // VNC too: it picks how much JPEG a Tight server may use.
      _OverrideSpec(
        'quality',
        _Override<QualityPreset>(
          icon: PsIcons.highDefinition,
          label: l.settingsQuality,
          value: _quality,
          appValue: settings.quality,
          options: <QualityPreset, String>{
            QualityPreset.auto: l.commonAutomatic,
            QualityPreset.best: l.settingsQualityBest,
            QualityPreset.balanced: l.settingsQualityBalanced,
            QualityPreset.bandwidth: l.settingsQualityBandwidth,
          },
          onChanged: (v) => setState(() => _quality = v),
        ),
        set: _quality != null,
        clear: () => _quality = null,
      ),
      if (rdp) ...<_OverrideSpec>[
        _OverrideSpec(
          'audio',
          _Override<bool>(
            icon: PsIcons.speakerHigh,
            label: l.settingsPlayAudio,
            value: _playAudio,
            appValue: settings.playAudio,
            options: onOff,
            onChanged: (v) => setState(() => _playAudio = v),
          ),
          set: _playAudio != null,
          clear: () => _playAudio = null,
        ),
        _OverrideSpec(
          'layout',
          _Override<RemoteLayout>(
            icon: PsIcons.flag,
            label: l.settingsRemoteLayout,
            value: _keyboardLayout,
            appValue: settings.remoteLayout,
            options: layoutOptions(l),
            onChanged: (v) => setState(() => _keyboardLayout = v),
          ),
          set: _keyboardLayout != null,
          clear: () => _keyboardLayout = null,
        ),
        // Not where RDP can't share a folder (the Windows app).
        if (rdpSharesFolder)
        _OverrideSpec(
          'folder',
          _Override<bool>(
            icon: PsIcons.folderUser,
            label: l.editorShareFolder,
            value: _shareFolder,
            appValue: settings.shareFolder,
            options: onOff,
            onChanged: (v) => setState(() => _shareFolder = v),
          ),
          set: _shareFolder != null,
          clear: () => _shareFolder = null,
        ),
        _OverrideSpec(
          'microphone',
          _Override<bool>(
            icon: PsIcons.microphone,
            label: l.editorMicrophone,
            value: _microphone,
            appValue: settings.microphone,
            options: onOff,
            onChanged: (v) => setState(() => _microphone = v),
          ),
          set: _microphone != null,
          clear: () => _microphone = null,
        ),
        // Four switches in one place, as the Windows client's Experience
        // tab has them: each starts where Quality puts it, and one moved
        // is this host's own.
        _OverrideSpec.custom(
          'effects',
          icon: PsIcons.paintBrush,
          label: l.editorDesktopEffects,
          field: _DesktopEffects(
            quality: _quality ?? settings.quality,
            values: _effects,
            onChanged: (effect, on) => setState(() => _effects[effect] = on),
          ),
          set: _effects.values.any((v) => v != null),
          clear: () => _effects.updateAll((_, _) => null),
        ),
      ],
      _OverrideSpec(
        'clipboard',
        _Override<bool>(
          icon: PsIcons.clipboard,
          label: l.settingsShareClipboard,
          value: _shareClipboard,
          appValue: settings.shareClipboard,
          options: onOff,
          onChanged: (v) => setState(() => _shareClipboard = v),
        ),
        set: _shareClipboard != null,
        clear: () => _shareClipboard = null,
      ),
    ];
    final shown = all
        .where((o) => o.set || _shownOverrides.contains(o.id))
        .toList();
    final hidden = all.where((o) => !shown.contains(o)).toList();
    return <Widget>[
      Text(
        shown.isEmpty ? l.editorOverridesNone : l.editorOverridesBody,
        style: small,
      ),
      const SizedBox(height: Tk.s3),
      for (final o in shown) ...<Widget>[
        Row(
          children: <Widget>[
            Expanded(child: o.field),
            IconButton(
              icon: const Icon(PsIcons.rewind, size: 20),
              tooltip: l.editorOverrideReset,
              onPressed: () => setState(() {
                o.clear();
                _shownOverrides.remove(o.id);
              }),
            ),
          ],
        ),
        const SizedBox(height: Tk.s3),
      ],
      if (hidden.isNotEmpty)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: MenuAnchor(
            menuChildren: <Widget>[
              for (final o in hidden)
                MenuItemButton(
                  leadingIcon: Icon(o.icon, size: 20),
                  onPressed: () => setState(() => _shownOverrides.add(o.id)),
                  child: Text(o.label),
                ),
            ],
            builder: (context, menu, _) => OutlinedButton.icon(
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              icon: const Icon(PsIcons.slidersHorizontal, size: 18),
              label: Text(l.editorCustomizeForHost),
            ),
          ),
        ),
    ];
  }
}

/// One of the settings a host can have its own way.
class _OverrideSpec {
  _OverrideSpec(
    this.id,
    _Override<Object> this.field, {
    required this.set,
    required this.clear,
  }) : icon = field.icon,
       label = field.label;

  /// A setting shown as its own widget rather than one dropdown.
  _OverrideSpec.custom(
    this.id, {
    required this.icon,
    required this.label,
    required this.field,
    required this.set,
    required this.clear,
  });

  final String id;
  final Widget field;
  final IconData icon;
  final String label;

  /// Whether this host has its own value now.
  final bool set;
  final VoidCallback clear;
}

/// Display name for an RDP security mode.
String authModeLabel(AuthMode m, AppLocalizations l) => switch (m) {
  AuthMode.auto => l.commonAutomatic,
  AuthMode.tlsOnly => l.editorAuthTls,
  AuthMode.nla => l.editorAuthNla,
};

/// A section heading, with the room above it that separates it from the
/// section before.
/// What the host runs, as found out (see os_detection.dart). Read-only.
class _SystemInfo extends StatelessWidget {
  const _SystemInfo({required this.os});

  final HostOs os;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: Tk.s1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: t.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ),
          Expanded(child: SelectableText(value, style: t.bodyMedium)),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        OsBadge(os: os, size: 40),
        const SizedBox(width: Tk.s4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              row(l.editorSystemName, os.name),
              if (os.kernel case final k?) row(l.editorSystemKernel, k),
              if (os.arch case final a?) row(l.editorSystemArch, a),
              const SizedBox(height: Tk.s1),
              Text(
                os.source == OsSource.ssh
                    ? l.editorSystemFromSsh(
                        MaterialLocalizations.of(context)
                            .formatMediumDate(os.checked),
                      )
                    : l.editorSystemFromHint,
                style: t.bodySmall?.copyWith(color: c.textFaint),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Where the editor's second column starts, when it has two.
class _ColumnBreak extends StatelessWidget {
  const _ColumnBreak();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _Section extends StatelessWidget {
  const _Section({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Tk.s5, bottom: Tk.s3),
      child: Text(title, style: sectionHeadingStyle(context)),
    );
  }
}

/// SSH, RDP and VNC as three cards, each saying what it is for.
class _ProtocolPicker extends StatelessWidget {
  const _ProtocolPicker({
    required this.value,
    required this.onChanged,
    this.agent = false,
  });

  final Protocol value;
  final ValueChanged<Protocol> onChanged;

  /// Saved as an agent host: its tile stays, to go back to.
  final bool agent;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    String body(Protocol p) => switch (p) {
      Protocol.ssh => l.editorProtocolSshBody,
      Protocol.sftp => l.editorProtocolSftpBody,
      Protocol.rdp => l.editorProtocolRdpBody,
      Protocol.vnc => l.editorProtocolVncBody,
      Protocol.agent => l.editorProtocolAgentBody,
    };
    const order = <Protocol>[
      Protocol.ssh,
      Protocol.sftp,
      Protocol.rdp,
      Protocol.vnc,
    ];
    Widget card(Protocol p) => _ProtocolCard(
      protocol: p,
      body: body(p),
      selected: value == p,
      onTap: () => onChanged(p),
    );
    Widget row(List<Protocol> ps) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < ps.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: Tk.s2),
            Expanded(child: card(ps[i])),
          ],
        ],
      ),
    );
    // Four across fits a tablet; a phone gets two rows of two. A computer
    // with the agent is added with Add Computer, so its tile shows only for
    // a host already saved that way.
    return LayoutBuilder(
      builder: (context, box) => Column(
        children: <Widget>[
          if (box.maxWidth >= 520)
            row(order)
          else ...<Widget>[
            row(order.sublist(0, 2)),
            const SizedBox(height: Tk.s2),
            row(order.sublist(2)),
          ],
          if (agent || value == Protocol.agent) ...<Widget>[
            const SizedBox(height: Tk.s2),
            row(const <Protocol>[Protocol.agent]),
          ],
        ],
      ),
    );
  }
}

class _ProtocolCard extends StatelessWidget {
  const _ProtocolCard({
    required this.protocol,
    required this.body,
    required this.selected,
    required this.onTap,
  });

  final Protocol protocol;
  final String body;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(Tk.radius);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.accentMuted : c.surface,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : Tk.quick,
            curve: Tk.ease,
            padding: const EdgeInsets.all(Tk.s3),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: selected ? c.accent : c.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    kindIcon(
                      protocol,
                      size: 20,
                      color: selected ? c.accent : c.textSecondary,
                    ),
                    const Spacer(),
                    AnimatedOpacity(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : Tk.quick,
                      curve: Tk.ease,
                      opacity: selected ? 1 : 0,
                      child: Icon(PsIcons.check, size: 16, color: c.accent),
                    ),
                  ],
                ),
                const SizedBox(height: Tk.s2),
                // Every choice reads at full strength; the border, fill and
                // check mark say which is chosen.
                Text(protocol.label, style: t.titleSmall),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: t.bodySmall,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One setting this host can take its own way, or leave to the app. Null
/// means "follow the app", and the app's current choice is shown beside it.
class _Override<T extends Object> extends StatelessWidget {
  const _Override({
    required this.icon,
    required this.label,
    required this.value,
    required this.appValue,
    required this.options,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final T? value;
  final T appValue;
  final Map<T, String> options;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return LabeledField(label: label, child: PsSelect<T?>(
      value: value,
      decoration: InputDecoration(
        prefixIcon: Icon(icon, size: 20),
      ),
      options: <(T?, String)>[
        (null, l.editorAppDefault(options[appValue] ?? '')),
        for (final e in options.entries) (e.key, e.value),
      ],
      onChanged: onChanged,
    ));
  }
}

/// RDP's desktop effects as switches, each where the host's Quality puts it
/// until moved.
class _DesktopEffects extends StatelessWidget {
  const _DesktopEffects({
    required this.quality,
    required this.values,
    required this.onChanged,
  });

  final QualityPreset quality;
  final Map<DesktopEffect, bool?> values;
  final void Function(DesktopEffect effect, bool on) onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final small = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: PsColors.of(context).textSecondary);
    return LabeledField(label: l.editorDesktopEffects, child: InputDecorator(
      // No icon: beside four rows it would float in the middle.
      decoration: InputDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final (effect, label) in <(DesktopEffect, String)>[
            (DesktopEffect.wallpaper, l.editorWallpaper),
            (DesktopEffect.animations, l.editorAnimations),
            (DesktopEffect.visualStyles, l.editorVisualStyles),
            (DesktopEffect.fontSmoothing, l.editorFontSmoothing),
          ])
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              subtitle: values[effect] == null
                  ? Text(l.editorEffectByQuality, style: small)
                  : null,
              value: values[effect] ?? quality.effect(effect),
              onChanged: (on) => onChanged(effect, on),
            ),
        ],
      ),
    ));
  }
}

/// The host's group, typed or picked from the groups other hosts use.
class _GroupField extends StatelessWidget {
  const _GroupField({required this.controller, required this.groups});

  final TextEditingController controller;
  final List<String> groups;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final typed = value.text.trim().toLowerCase();
        final offered = groups.where((g) => g.toLowerCase() != typed).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            LabeledField(label: l.editorGroup, child: TextFormField(
              controller: controller,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                hintText: l.editorGroupHint,
                helperText: l.editorGroupHelp,
                prefixIcon: const Icon(PsIcons.squaresFour, size: 19),
                suffixIcon: value.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: l.commonClear,
                        icon: const Icon(PsIcons.xCircle, size: 16),
                        onPressed: controller.clear,
                      ),
              ),
            )),
            if (offered.isNotEmpty) ...<Widget>[
              const SizedBox(height: Tk.s2),
              Wrap(
                spacing: Tk.s2,
                runSpacing: Tk.s2,
                children: <Widget>[
                  for (final g in offered)
                    ActionChip(
                      avatar: const Icon(PsIcons.squaresFour, size: 15),
                      label: Text(g),
                      onPressed: () => controller.text = g,
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Tags as chips, added by typing and pressing Enter (or a comma), with the
/// tags other hosts already use offered underneath.
class _TagEditor extends StatefulWidget {
  const _TagEditor({
    required this.tags,
    required this.suggestions,
    required this.onChanged,
  });

  final List<String> tags;
  final List<String> suggestions;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<_TagEditor> {
  final _input = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Set when a tag was refused: it has as many as it can have.
  bool _full = false;

  void _add(String raw) {
    final next = <String>[...widget.tags];
    final left = <String>[];
    for (final part in raw.split(',')) {
      // As a computer's tags are kept (tags.dart): "Home Lab" is home-lab
      // here, on the web console and on the server alike.
      final tag = cleanTag(part);
      if (tag.isEmpty || next.contains(tag)) continue;
      // As many as it can have: the rest stay in the field, said why.
      if (next.length >= maxTags) {
        left.add(part.trim());
        continue;
      }
      next.add(tag);
    }
    setState(() => _full = left.isNotEmpty);
    if (left.isEmpty) {
      _input.clear();
    } else {
      _input.value = TextEditingValue(
        text: left.join(', '),
        selection: TextSelection.collapsed(offset: left.join(', ').length),
      );
    }
    if (next.length != widget.tags.length) widget.onChanged(next..sort());
  }

  void _remove(String tag) {
    setState(() => _full = false);
    widget.onChanged(<String>[...widget.tags]..remove(tag));
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final unused = widget.suggestions
        .where(
          (s) => !widget.tags.any((t) => t.toLowerCase() == s.toLowerCase()),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        LabeledField(label: l.editorTags, child: TextField(
          controller: _input,
          focusNode: _focus,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            hintText: l.editorTagsHint,
            prefixIcon: const Icon(PsIcons.tag, size: 20),
            errorText: _full ? l.hostTagsTooMany(maxTags) : null,
          ),
          onChanged: (v) {
            if (v.contains(',')) _add(v);
          },
          onSubmitted: (v) {
            _add(v);
            _focus.requestFocus();
          },
        )),
        if (widget.tags.isNotEmpty) ...<Widget>[
          const SizedBox(height: Tk.s2),
          Wrap(
            spacing: Tk.s2,
            runSpacing: Tk.s2,
            children: <Widget>[
              for (final t in widget.tags)
                InputChip(
                  deleteIcon: const Icon(PsIcons.minusCircle, size: 14),
                  label: Text(t),
                  onDeleted: () => _remove(t),
                  deleteButtonTooltipMessage: l.editorRemoveTag(t),
                  selected: true,
                  showCheckmark: false,
                  selectedColor: c.accentMuted,
                  side: BorderSide(color: c.accent.withValues(alpha: 0.5)),
                ),
            ],
          ),
        ],
        if (unused.isNotEmpty) ...<Widget>[
          const SizedBox(height: Tk.s2),
          Wrap(
            spacing: Tk.s2,
            runSpacing: Tk.s2,
            children: <Widget>[
              for (final s in unused.take(12))
                ActionChip(
                  avatar: const Icon(PsIcons.plus, size: 16),
                  label: Text(s),
                  onPressed: () => _add(s),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Chooses the SSH key a host signs in with, with a way to go and make one.
class _KeyPicker extends StatelessWidget {
  const _KeyPicker({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final store = AppScope.of(context).keys;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final keys = store.keys;
        // A key deleted elsewhere must not leave the dropdown pointing at
        // nothing, which Flutter treats as an error.
        final current = keys.any((k) => k.id == value) ? value : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            LabeledField(label: l.editorKey, child: PsSelect<String?>(
              value: current,
              decoration: InputDecoration(
                prefixIcon: const Icon(PsIcons.key, size: 20),
              ),
              options: <(String?, String)>[
                (null, l.editorKeyNone),
                for (final k in keys) (k.id, k.label),
              ],
              onChanged: onChanged,
            )),
            const SizedBox(height: Tk.s1),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    keys.isEmpty ? l.editorKeyEmpty : l.editorKeyHelp,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const KeysScreen()),
                  ),
                  child: Text(l.editorManageKeys),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// The hint under Connect Through, for the choice made: none to pick yet,
/// Direct, or through an SSH host.
@visibleForTesting
String throughHelp(
  AppLocalizations l, {
  required bool hasSsh,
  required String? through,
}) {
  if (!hasSsh) return l.editorThroughEmpty;
  return through == null ? l.editorDirectHelp : l.editorThroughHelp;
}

/// Picks an SSH host to tunnel through, or none.
class _JumpPicker extends StatelessWidget {
  const _JumpPicker({
    required this.value,
    required this.onChanged,
    this.excludeId,
  });

  final String? value;
  final String? excludeId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ssh = AppScope.of(context).hosts.hosts
        .where((h) => h.protocol == Protocol.ssh && h.id != excludeId)
        .toList();
    final current = ssh.any((h) => h.id == value) ? value : null;
    return LabeledField(label: l.editorThrough, child: PsSelect<String?>(
      value: current,
      decoration: InputDecoration(
        prefixIcon: const Icon(PsIcons.arrowsSplit, size: 20),
        helperText: throughHelp(l, hasSsh: ssh.isNotEmpty, through: current),
        helperMaxLines: 3,
      ),
      options: <(String?, String)>[
        (null, l.editorDirect),
        for (final h in ssh) (h.id, l.editorThroughItem(h.label)),
      ],
      onChanged: onChanged,
    ));
  }
}

/// What Periscope Agent adds to a computer reached over RDP or VNC, with
/// Add Agent and Dismiss (as the web console's host editor has it).
class _AgentTip extends StatelessWidget {
  const _AgentTip({required this.onAdd, required this.onDismiss});
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(top: Tk.s4),
      padding: const EdgeInsets.all(Tk.s4),
      decoration: BoxDecoration(
        color: c.accentMuted,
        borderRadius: BorderRadius.circular(Tk.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(PsIcons.monitorArrowUp, size: 20, color: c.accent),
              const SizedBox(width: Tk.s2),
              Expanded(child: Text(l.editorAgentTipTitle, style: t.titleSmall)),
            ],
          ),
          const SizedBox(height: Tk.s2),
          Text(l.editorAgentTipBody, style: t.bodyMedium?.copyWith(color: c.textSecondary)),
          const SizedBox(height: Tk.s3),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: Tk.s2,
            runSpacing: Tk.s2,
            children: <Widget>[
              TextButton(onPressed: onDismiss, child: Text(l.toastDismiss)),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(PsIcons.monitorArrowUp, size: 18),
                label: Text(l.editorAgentTipAdd),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
