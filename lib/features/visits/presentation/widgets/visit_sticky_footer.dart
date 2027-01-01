import 'package:flutter/material.dart';
import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/motion/pressable.dart';

/// Presentational sticky footer for [VisitScreen].
class VisitStickyFooter extends StatelessWidget {
  const VisitStickyFooter({
    super.key,
    required this.isDone,
    required this.hasSales,
    required this.isSaleSelected,
    required this.hasSoloResult,
    required this.onBackToRoute,
    required this.onPrimaryPressed,
    this.isBusy = false,
  });

  final bool isDone;
  final bool hasSales;
  final bool isSaleSelected;
  final bool hasSoloResult;
  final VoidCallback onBackToRoute;
  final VoidCallback? onPrimaryPressed;

  /// True while the close is being saved: the primary button is disabled and
  /// shows a spinner instead of its icon.
  final bool isBusy;

  bool get _needsSoloResult => !hasSales && !isSaleSelected && !hasSoloResult;

  String get _primaryLabel {
    if (hasSales) return 'Cerrar visita';
    if (isSaleSelected) return 'Cargar la venta';
    return 'Cerrar visita';
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final tokens = MarilinTokens.of(context);
    final primaryEnabled =
        !_needsSoloResult && !isBusy && onPrimaryPressed != null;

    return Container(
      decoration: BoxDecoration(
        color: context.marilin.surface,
        border: Border(top: BorderSide(color: context.marilin.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bottomInset),
      child: isDone
          ? SizedBox(
              width: double.infinity,
              height: 52,
              child: OutlinedButton(
                onPressed: onBackToRoute,
                child: const Text('Volver a la ruta'),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_needsSoloResult) ...[
                  Text(
                    'Elegí qué pasó para cerrar la visita',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tokens.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                // A disabled button does not react to the press.
                Pressable(
                  scale: primaryEnabled ? MarilinMotion.pressedScale : 1,
                  child: SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: MarilinColors.brandBlue,
                        minimumSize: const Size(double.infinity, 56),
                      ),
                      onPressed: primaryEnabled ? onPrimaryPressed : null,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _primaryLabel,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(width: 8),
                          if (isBusy)
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          else
                            const Icon(Icons.arrow_forward_rounded, size: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
