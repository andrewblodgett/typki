/// Shown on first run until Anki answers: how to install AnkiConnect, or how
/// to update it when it is too old. "Continue offline" (or Escape) skips it.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/anki/gateway.dart';
import 'look.dart';
import 'widgets.dart';

const ankiConnectCode = '2055492159';
const ankiDownloadSite = 'apps.ankiweb.net';

const installSteps = [
  "Open Anki. If you don't have it, get it from $ankiDownloadSite.",
  'In Anki, choose Tools → Add-ons → Get Add-ons… and enter this code:',
  'Restart Anki.',
];
const updateSteps = [
  'In Anki, choose Tools → Add-ons, select AnkiConnect, and click Check for Updates.',
  'Restart Anki.',
];

List<String> stepsFor(Object? error) =>
    error is AnkiConnectTooOldError ? updateSteps : installSteps;

String statusFor(Object? error) => switch (error) {
  null || AnkiUnavailableError() || AnkiConnectTooOldError() => 'Waiting for Anki…',
  NotAnkiConnectError() => '$error. Waiting for Anki…',
  _ => '$error',
};

class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.error, required this.onDismiss});

  final Object? error;
  final VoidCallback onDismiss;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final steps = stepsFor(widget.error);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onDismiss},
      child: Focus(
        autofocus: true,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Connect Typki to Anki',
                  style: look.ui.copyWith(fontSize: 28, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 24),
                for (final (index, step) in steps.indexed) ...[
                  Text('${index + 1}.  $step', style: look.ui.copyWith(fontSize: 16)),
                  if (steps == installSteps && index == 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 28, top: 10),
                      child: Row(
                        children: [
                          Text(ankiConnectCode, style: look.code.copyWith(fontSize: 21)),
                          const SizedBox(width: 12),
                          Button(
                            _copied ? 'Copied' : 'Copy',
                            onTap: () {
                              Clipboard.setData(const ClipboardData(text: ankiConnectCode));
                              setState(() => _copied = true);
                            },
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                ],
                const SizedBox(height: 10),
                Text(statusFor(widget.error), style: look.muted),
                const SizedBox(height: 24),
                Button('Continue offline', kind: ButtonKind.flat, onTap: widget.onDismiss),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
