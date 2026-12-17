import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../print_logic.dart';

/// A printout from the computer (Remote Printing): its file's name, its
/// pages when the agent counted them, and the PDF.
class Printout {
  Printout({required this.name, required this.pages, required this.pdf});

  final String name;
  final int? pages;
  final Uint8List pdf;
}

/// A card over the desktop for the oldest printout from the computer, as
/// the browser viewer's: "Desk printed Report.pdf", its pages and size and
/// how many more wait, with Save and Print (and Open on Android, where
/// Print is the system's print dialog; elsewhere Print opens the PDF app,
/// as the browser viewer's opens the browser's PDF viewer, and says so).
class PrintedCard extends StatelessWidget {
  const PrintedCard({
    required this.hostLabel,
    required this.printout,
    required this.waiting,
    required this.onPrint,
    required this.onOpen,
    required this.onSave,
    required this.onDismiss,
    this.printTooltip,
    super.key,
  });

  final String hostLabel;
  final Printout printout;

  /// How many more wait behind it.
  final int waiting;
  final VoidCallback onPrint;

  /// Null where the device can't open a PDF (it's shown only where it can).
  final VoidCallback? onOpen;
  final VoidCallback onSave;
  final VoidCallback onDismiss;

  /// What Print does, where it opens the PDF app rather than printing.
  final String? printTooltip;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final print = FilledButton.tonal(
      onPressed: onPrint,
      child: Text(l.printedPrint),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Material(
        color: c.surface,
        elevation: 6,
        borderRadius: BorderRadius.circular(Tk.radius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s2, Tk.s2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(PsIcons.printer, color: c.accent),
                  const SizedBox(width: Tk.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          l.printedTitle(hostLabel, printout.name),
                          style: t.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          printedDetail(
                            l,
                            pages: printout.pages,
                            size: printout.pdf.length,
                            more: waiting,
                          ),
                          style: t.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l.commonClose,
                    onPressed: onDismiss,
                    icon: const Icon(PsIcons.x, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: Tk.s1),
              // Cancel-first order's cousin: the quieter actions, then the
              // one most come for.
              Wrap(
                alignment: WrapAlignment.end,
                spacing: Tk.s1,
                children: <Widget>[
                  TextButton(onPressed: onSave, child: Text(l.printedSave)),
                  if (onOpen != null)
                    TextButton(onPressed: onOpen, child: Text(l.printedOpen)),
                  if (printTooltip case final tip?)
                    Tooltip(message: tip, child: print)
                  else
                    print,
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
