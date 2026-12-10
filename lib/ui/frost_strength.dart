/// "Frost strength…" in the menu, for the Cosmic Glass theme: how much of the
/// desktop shows through the window, from 5% to 50%.
///
/// The setting itself is how opaque the window stays (settings.dart), so the
/// slider shows one minus that, which is what you see change.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/settings.dart';
import 'app_state.dart';
import 'look.dart';
import 'widgets.dart';

const _percentStep = 1.0;

/// Shows the slider near [globalPosition], over the app, until a click
/// outside it or Escape. Changes apply, and are saved, as it moves.
Future<void> showFrostStrength(BuildContext context, Offset globalPosition, AppState app) {
  final look = Look.of(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: const Color(0x00000000),
    transitionDuration: Duration.zero,
    pageBuilder: (dialogContext, _, _) => LookScope(
      look: look,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(dialogContext).pop(),
        },
        child: CustomSingleChildLayout(
          delegate: PlaceAt(globalPosition),
          child: FrostStrength(app: app),
        ),
      ),
    ),
  );
}

class FrostStrength extends StatelessWidget {
  const FrostStrength({super.key, required this.app});

  final AppState app;

  /// The share of the desktop showing through, in percent.
  static double percentFor(double opacity) => ((1 - opacity) * 100).roundToDouble();

  static double opacityFor(double percent) => 1 - percent / 100;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final percent = percentFor(app.frostOpacity);
        return Container(
          width: 300,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          decoration: BoxDecoration(
            color: look.theme.raised,
            borderRadius: BorderRadius.circular(panelRadius),
            border: Border.all(color: look.theme.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Frost strength', style: look.ui)),
                  Text('${percent.round()}%', style: look.muted),
                ],
              ),
              const SizedBox(height: 2),
              Text('How much of the desktop shows through', style: look.muted),
              const SizedBox(height: 10),
              ValueSlider(
                key: const ValueKey('frost-slider'),
                value: percent,
                min: percentFor(highestFrostOpacity),
                max: percentFor(lowestFrostOpacity),
                step: _percentStep,
                autofocus: true,
                onChanged: (value) => app.setFrostOpacity(opacityFor(value)),
              ),
            ],
          ),
        );
      },
    );
  }
}
