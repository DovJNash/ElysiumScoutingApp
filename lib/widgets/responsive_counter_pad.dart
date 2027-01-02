import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Counter with ±1 controls and optional extra deltas, clamped to 0..9999.
/// Tapping the number lets the scout type it (V1.4.7).
class ResponsiveCounterPad extends StatelessWidget {
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final Color accentColor;
  final List<int> extraDeltas;

  const ResponsiveCounterPad({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.accentColor = Elysium.primary,
    this.extraDeltas = const [],
  });

  void _applyDelta(int delta) {
    HapticFeedback.lightImpact();
    onChanged((value + delta).clamp(0, 9999));
  }

  /// The typed number, or null when [text] is not a whole number of 0 or
  /// more (it is kept at 9999 at most). Null changes nothing.
  static int? parseTyped(String text) {
    final n = int.tryParse(text.trim());
    if (n == null || n < 0) return null;
    return n.clamp(0, 9999);
  }

  Future<void> _typeValue(BuildContext context) async {
    final controller = TextEditingController(text: '$value')
      ..selection = TextSelection(baseOffset: 0, extentOffset: '$value'.length);
    final typed = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            // With the minus: "-3" must not turn into 3.
            FilteringTextInputFormatter.allow(RegExp(r'[\d-]')),
            LengthLimitingTextInputFormatter(4),
          ],
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
          onSubmitted: (v) => Navigator.of(context).pop(parseTyped(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.of(context).pop(parseTyped(controller.text)),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // The controller is not disposed here: the dialog still uses it while it
    // closes.
    if (typed != null && typed != value) {
      HapticFeedback.lightImpact();
      onChanged(typed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final controlSurface = dark ? Elysium.darkRaisedNow : Elysium.surface2;
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 4,
                child: SizedBox(
                  height: 56,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: controlSurface,
                      foregroundColor: Elysium.danger,
                    ),
                    onPressed: value > 0 ? () => _applyDelta(-1) : null,
                    child: const Text('-1',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 22)),
                  ),
                ),
              ),
              Expanded(
                flex: 3,
                child: Center(
                  child: Tooltip(
                    message: LocaleService.instance.text(
                      'Tap the number to type it',
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Elysium.radius),
                      onTap: () => _typeValue(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: controlSurface,
                          borderRadius: BorderRadius.circular(Elysium.radius),
                          border: Border.all(color: accentColor.fade(0.6)),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$value',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: dark
                                  ? theme.colorScheme.onSurface
                                  : accentColor,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 4,
                child: SizedBox(
                  height: 56,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accentColor,
                      foregroundColor: Elysium.onColor(accentColor),
                    ),
                    onPressed: () => _applyDelta(1),
                    child: const Text('+1',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 22)),
                  ),
                ),
              ),
            ],
          ),
          if (extraDeltas.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                for (var i = 0; i < extraDeltas.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _extra(extraDeltas[i]),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _extra(int delta) {
    final negative = delta < 0;
    final color = negative ? Elysium.danger : Elysium.success;
    final disabled = negative && value == 0;
    return Expanded(
      child: SizedBox(
        height: 44,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.zero,
            foregroundColor: color,
            side: BorderSide(color: color.fade(0.45)),
          ),
          onPressed: disabled ? null : () => _applyDelta(delta),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${delta > 0 ? '+' : ''}$delta',
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ),
      ),
    );
  }
}
