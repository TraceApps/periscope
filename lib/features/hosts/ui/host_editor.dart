import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/password_field.dart';
import '../model/host.dart';
import '../../keys/keys_screen.dart';

/// Add or edit a host. Returns true when something was saved or deleted.
/// Edits [existing], or adds a new host, optionally pre-filled from
/// [template] (a discovered host, say).
Future<bool> showHostEditor(
  BuildContext context, {
  Host? existing,
  Host? template,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _HostEditor(existing: existing, template: template),
  );
  return result ?? false;
}

class _HostEditor extends StatefulWidget {
  const _HostEditor({this.existing, this.template});

  final Host? existing;

  /// Starting values for a new host.
  final Host? template;

  @override
  State<_HostEditor> createState() => _HostEditorState();
}

class _HostEditorState extends State<_HostEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _label;
  late final TextEditingController _address;
  late final TextEditingController _port;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _mac;
  late final TextEditingController _tags;

  late Protocol _protocol;
  late AuthMode _authMode;
  String? _sshKeyId;
  Resolution? _resolution;
  String? _jumpHostId;
  bool _saving = false;

  /// Tracks whether the user has hand-edited the port. Until they do, changing
  /// protocol retargets the port to that protocol's default, which is what
  /// people expect; after they do, we never overwrite their value.
  bool _portTouched = false;

  @override
  void initState() {
    super.initState();
    final h = widget.existing ?? widget.template;
    _protocol = h?.protocol ?? Protocol.ssh;
    _authMode = h?.authMode ?? AuthMode.auto;
    _sshKeyId = h?.sshKeyId;
    _resolution = h?.resolution;
    _jumpHostId = h?.jumpHostId;
    _label = TextEditingController(text: h?.label ?? '');
    _address = TextEditingController(text: h?.address ?? '');
    _port = TextEditingController(text: '${h?.port ?? _protocol.defaultPort}');
    _username = TextEditingController(text: h?.username ?? '');
    _password = TextEditingController();
    _mac = TextEditingController(text: h?.macAddress ?? '');
    _tags = TextEditingController(text: h?.tags.join(', ') ?? '');
    _portTouched = h != null && h.port != h.protocol.defaultPort;
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _label,
      _address,
      _port,
      _username,
      _password,
      _mac,
      _tags,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onProtocolChanged(Protocol p) {
    setState(() {
      _protocol = p;
      if (!_portTouched) _port.text = '${p.defaultPort}';
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final scope = AppScope.of(context);
    final tags = _tags.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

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
        tags: tags,
        sshKeyId: _protocol == Protocol.ssh ? _sshKeyId : null,
        resolution: _protocol == Protocol.rdp ? _resolution : null,
        jumpHostId: _protocol == Protocol.ssh ? null : _jumpHostId,
      );
      id = created.id;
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
          tags: tags,
          sshKeyId: _protocol == Protocol.ssh ? _sshKeyId : null,
          clearSshKey: _protocol != Protocol.ssh || _sshKeyId == null,
          resolution: _protocol == Protocol.rdp ? _resolution : null,
          clearResolution: _protocol != Protocol.rdp || _resolution == null,
          jumpHostId: _protocol == Protocol.ssh ? null : _jumpHostId,
          clearJumpHost: _protocol == Protocol.ssh || _jumpHostId == null,
        ),
      );
    }

    // Only overwrite the stored secret when the field was actually filled in,
    // so editing a host without retyping the password does not wipe it.
    if (_password.text.isNotEmpty) {
      await scope.vault.setPassword(id, _password.text);
    }

    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _delete() async {
    final host = widget.existing;
    if (host == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Host?'),
        content: Text(
          '${host.label} will be removed, along with any saved password.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: PsColors.of(ctx).danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final scope = AppScope.of(context);
    await scope.vault.forget(host.id);
    await scope.previews.forget(host.id);
    await scope.hosts.remove(host.id);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final isEdit = widget.existing != null;

    return AlertDialog(
      title: Text(isEdit ? 'Edit Host' : 'Add Host'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextFormField(
                  controller: _label,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: Tk.s3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _address,
                        style: monoStyle(
                          context,
                          size: 14,
                          color: c.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Host or IP',
                          hintText: '198.51.100.159',
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                    ),
                    const SizedBox(width: Tk.s2),
                    Expanded(
                      child: TextFormField(
                        controller: _port,
                        onChanged: (_) => _portTouched = true,
                        keyboardType: TextInputType.number,
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        style: monoStyle(
                          context,
                          size: 14,
                          color: c.textPrimary,
                        ),
                        decoration: const InputDecoration(labelText: 'Port'),
                        validator: (v) {
                          final n = int.tryParse(v ?? '');
                          if (n == null || n < 1 || n > 65535) {
                            return '1-65535';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Tk.s4),
                _Label(text: 'Protocol'),
                const SizedBox(height: Tk.s2),
                SegmentedButton<Protocol>(
                  segments: <ButtonSegment<Protocol>>[
                    for (final p in Protocol.values)
                      ButtonSegment<Protocol>(value: p, label: Text(p.label)),
                  ],
                  selected: <Protocol>{_protocol},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => _onProtocolChanged(s.first),
                ),
                const SizedBox(height: Tk.s4),
                TextFormField(
                  controller: _username,
                  decoration: const InputDecoration(labelText: 'Username'),
                ),
                const SizedBox(height: Tk.s3),
                PasswordField(
                  controller: _password,
                  hintText: isEdit ? 'Unchanged' : null,
                  helperText:
                      'Stored in the system keychain, not in hosts.json',
                ),
                const SizedBox(height: Tk.s3),
                TextFormField(
                  controller: _mac,
                  style: monoStyle(context, size: 14, color: c.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'MAC Address',
                    hintText: '00:00:5e:00:53:11',
                    helperText: 'Enables Wake-on-LAN. Any separator works.',
                    helperMaxLines: 2,
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    return normalizeMac(v) == null
                        ? 'Needs 12 hex digits'
                        : null;
                  },
                ),
                if (_protocol == Protocol.ssh) ...<Widget>[
                  const SizedBox(height: Tk.s4),
                  _Label(text: 'Key'),
                  const SizedBox(height: Tk.s2),
                  _KeyPicker(
                    value: _sshKeyId,
                    onChanged: (id) => setState(() => _sshKeyId = id),
                  ),
                ],
                if (_protocol != Protocol.ssh) ...<Widget>[
                  const SizedBox(height: Tk.s4),
                  _Label(text: 'Connect Through'),
                  const SizedBox(height: Tk.s2),
                  _JumpPicker(
                    value: _jumpHostId,
                    excludeId: widget.existing?.id,
                    onChanged: (id) => setState(() => _jumpHostId = id),
                  ),
                ],
                if (_protocol == Protocol.rdp) ...<Widget>[
                  const SizedBox(height: Tk.s4),
                  _Label(text: 'Authentication'),
                  const SizedBox(height: Tk.s2),
                  DropdownButtonFormField<AuthMode>(
                    initialValue: _authMode,
                    items: <DropdownMenuItem<AuthMode>>[
                      for (final m in AuthMode.values)
                        DropdownMenuItem<AuthMode>(
                          value: m,
                          child: Text(m.label),
                        ),
                    ],
                    onChanged: (m) =>
                        setState(() => _authMode = m ?? AuthMode.auto),
                  ),
                  const SizedBox(height: Tk.s1),
                  Text(
                    'Leave on Automatic unless the server refuses. KDE hosts '
                    'need TLS only; most Windows hosts need NLA.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: Tk.s4),
                  _Label(text: 'Resolution'),
                  const SizedBox(height: Tk.s2),
                  DropdownButtonFormField<Resolution?>(
                    initialValue: _resolution,
                    items: <DropdownMenuItem<Resolution?>>[
                      const DropdownMenuItem<Resolution?>(
                        child: Text('Match This Device'),
                      ),
                      for (final r in <Resolution>{
                        ...Resolution.presets,
                        ?_resolution,
                      })
                        DropdownMenuItem<Resolution?>(
                          value: r,
                          child: Text(r.label),
                        ),
                    ],
                    onChanged: (r) => setState(() => _resolution = r),
                  ),
                  const SizedBox(height: Tk.s1),
                  Text(
                    _resolution == null
                        ? 'Sized to this window, and resized with it where '
                              'the server allows. KDE hosts always use their '
                              'own screen size.'
                        : 'Always this size; the window scales it to fit.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: Tk.s3),
                TextFormField(
                  controller: _tags,
                  decoration: const InputDecoration(
                    labelText: 'Tags',
                    hintText: 'homelab, work',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        if (isEdit)
          TextButton(
            onPressed: _saving ? null : _delete,
            style: TextButton.styleFrom(foregroundColor: c.danger),
            child: const Text('Delete'),
          ),
        const Spacer(),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(isEdit ? 'Save' : 'Add'),
        ),
      ],
      actionsPadding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s3),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelSmall);
}

/// Chooses the SSH key a host signs in with, with a way to go and make one.
class _KeyPicker extends StatelessWidget {
  const _KeyPicker({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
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
            DropdownButtonFormField<String?>(
              initialValue: current,
              items: <DropdownMenuItem<String?>>[
                const DropdownMenuItem<String?>(
                  child: Text('None, Password Only'),
                ),
                for (final k in keys)
                  DropdownMenuItem<String?>(value: k.id, child: Text(k.label)),
              ],
              onChanged: onChanged,
            ),
            const SizedBox(height: Tk.s1),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    keys.isEmpty
                        ? 'No keys yet. A key signs in without a password.'
                        : 'The key is tried first, then the password.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const KeysScreen()),
                  ),
                  child: const Text('Manage Keys'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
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
    final ssh = AppScope.of(context).hosts.hosts
        .where((h) => h.protocol == Protocol.ssh && h.id != excludeId)
        .toList();
    final current = ssh.any((h) => h.id == value) ? value : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        DropdownButtonFormField<String?>(
          initialValue: current,
          items: <DropdownMenuItem<String?>>[
            const DropdownMenuItem<String?>(child: Text('Direct')),
            for (final h in ssh)
              DropdownMenuItem<String?>(
                value: h.id,
                child: Text('${h.label} (SSH)'),
              ),
          ],
          onChanged: onChanged,
        ),
        const SizedBox(height: Tk.s1),
        Text(
          ssh.isEmpty
              ? 'Add an SSH host to tunnel through, for servers that only '
                    'listen on localhost or sit behind a bastion.'
              : 'Tunnelled through SSH: the address is resolved from that '
                    'host, so localhost means the SSH host itself.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
