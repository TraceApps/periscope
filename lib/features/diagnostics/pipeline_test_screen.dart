import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:irondash_engine_context/irondash_engine_context.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../../src/rust/api/texture.dart' as rust;
import '../../core/widgets/spinner.dart';

/// Measures the frame pipeline that VNC and RDP will use.
///
/// Rust renders an animated pattern into a platform texture on its own thread
/// and Flutter composites it directly. Nothing but the frame *count* crosses
/// the bridge, so the numbers here reflect the real path a decoded remote
/// desktop frame will take.
class PipelineTestScreen extends StatefulWidget {
  const PipelineTestScreen({super.key});

  @override
  State<PipelineTestScreen> createState() => _PipelineTestScreenState();
}

class _PipelineTestScreenState extends State<PipelineTestScreen> {
  // Overridable so throughput can be measured at the resolution that matters
  // for a given host rather than one hardcoded size.
  static final int _width =
      int.tryParse(Platform.environment['PERISCOPE_TEST_WIDTH'] ?? '') ?? 1280;
  static final int _height =
      int.tryParse(Platform.environment['PERISCOPE_TEST_HEIGHT'] ?? '') ?? 720;

  int? _textureId;
  String? _error;
  rust.TextureStats? _stats;
  Timer? _poll;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _create();
  }

  @override
  void dispose() {
    _poll?.cancel();
    final id = _textureId;
    if (id != null) {
      // Fire and forget: the screen is going away regardless, and the Rust
      // side stops its producer thread as part of disposing.
      unawaited(rust.disposeTexture(textureId: id));
    }
    super.dispose();
  }

  Future<void> _create() async {
    try {
      final handle = await EngineContext.instance.getEngineHandle();
      final id = await rust.createFrameTexture(
        engineHandle: handle,
        width: _width,
        height: _height,
      );
      if (!mounted) return;
      setState(() => _textureId = id);
      await _start();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _start() async {
    final id = _textureId;
    if (id == null) return;
    await rust.startTestPattern(textureId: id);
    if (!mounted) return;
    setState(() => _running = true);
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      final s = await rust.textureStats(textureId: id);
      // Printed as well as shown, so a scripted run can measure throughput
      // without a human reading the panel.
      debugPrint(
        'PIPELINE produced=${s.framesProduced} drawn=${s.framesRasterized} '
        'producedFps=${s.producedFps.toStringAsFixed(1)} '
        'rasterizedFps=${s.rasterizedFps.toStringAsFixed(1)}',
      );
      if (mounted) setState(() => _stats = s);
    });
  }

  Future<void> _stop() async {
    final id = _textureId;
    if (id == null) return;
    await rust.stopTestPattern(textureId: id);
    _poll?.cancel();
    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.pipelineTitle),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: Tk.s4),
            child: _running
                ? OutlinedButton.icon(
                    onPressed: _stop,
                    icon: const Icon(PsIcons.stopFill, size: 16),
                    label: Text(context.l10n.pipelineStop),
                  )
                : FilledButton.icon(
                    onPressed: _start,
                    icon: const Icon(PsIcons.play, size: 16),
                    label: Text(context.l10n.pipelineStart),
                  ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(Tk.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: c.mono,
                  borderRadius: BorderRadius.circular(Tk.radius),
                  border: Border.all(color: c.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: switch ((_error, _textureId)) {
                  (final String e, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(Tk.s5),
                      child: Text(
                        '${context.l10n.pipelineNoTexture}\n\n$e',
                        textAlign: TextAlign.center,
                        style: monoStyle(context, size: 12),
                      ),
                    ),
                  ),
                  (null, final int id) => AspectRatio(
                    aspectRatio: _width / _height,
                    child: Texture(textureId: id),
                  ),
                  _ => const Center(child: PsSpinner()),
                },
              ),
            ),
            const SizedBox(height: Tk.s4),
            _StatsPanel(stats: _stats, width: _width, height: _height),
          ],
        ),
      ),
    );
  }
}

class _StatsPanel extends StatelessWidget {
  const _StatsPanel({
    required this.stats,
    required this.width,
    required this.height,
  });

  final rust.TextureStats? stats;
  final int width;
  final int height;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final s = stats;

    // Bytes a naive implementation would have pushed across the FFI boundary,
    // which is the cost this architecture exists to avoid.
    final perFrame = width * height * 4;
    // u64 crosses the bridge as BigInt; a frame count fits an int comfortably.
    final avoided = s == null
        ? 0.0
        : (perFrame * s.framesRasterized.toInt()) / (1024 * 1024);

    return Container(
      padding: const EdgeInsets.all(Tk.s4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.pipelineThroughput,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: Tk.s3),
          if (s == null)
            Text(context.l10n.pipelineWaiting, style: Theme.of(context).textTheme.bodyMedium)
          else ...<Widget>[
            _Stat(
              label: context.l10n.pipelineProduced,
              value: '${s.producedFps.toStringAsFixed(1)} fps',
            ),
            _Stat(
              label: context.l10n.pipelineRasterized,
              value: '${s.rasterizedFps.toStringAsFixed(1)} fps',
            ),
            _Stat(
              label: context.l10n.pipelineFrames,
              value:
                  '${s.framesProduced} produced, ${s.framesRasterized} drawn',
            ),
            _Stat(
              label: context.l10n.pipelineSurface,
              value: '${s.width}x${s.height}',
            ),
            _Stat(
              label: context.l10n.pipelineNotCopied,
              value: '${avoided.toStringAsFixed(0)} MB',
            ),
          ],
          const SizedBox(height: Tk.s3),
          Text(
            context.l10n.pipelineBody,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Tk.s2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 170,
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          Expanded(
            child: Text(
              value,
              style: monoStyle(context, size: 13, color: c.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
