import 'package:flutter/material.dart';

import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/rentals/domain/usecases/change_rental_quantity.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/widgets/quantity_stepper.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';

/// What the driver chose to change a rental's quantity with.
typedef ChangeRentalQuantityChoice = ({int quantity, int dispensersMoved});

/// Opens the [ChangeRentalQuantitySheet]; null when the driver closes it.
Future<ChangeRentalQuantityChoice?> showChangeRentalQuantitySheet(
  BuildContext context, {
  required int currentQuantity,
  required int? feePerDispenser,
  required int held,
  TruckContainers? truck,
}) => showModalBottomSheet<ChangeRentalQuantityChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => ChangeRentalQuantitySheet(
    currentQuantity: currentQuantity,
    feePerDispenser: feePerDispenser,
    held: held,
    truck: truck,
  ),
);

/// "Cambiar cantidad" (S14, S15): the new quantity of dispensers (1..20,
/// another than the current one), the new fee "desde el próximo cobro"
/// (one dispenser's fee × the new quantity; nothing is charged now), and
/// how many dispensers move now: delivered going up, taken back going down
/// (0 up to the difference, all by default; going down, no more than the
/// [held] ones). Delivering more than today's [truck] carries warns with
/// "Sin dispensers cargados en el camión" (field test 5, S12), as does any
/// delivery without a count (L8); the driver can still confirm it after
/// "Confirmar igual" (S18). Delivering none or going down never warns.
class ChangeRentalQuantitySheet extends StatefulWidget {
  const ChangeRentalQuantitySheet({
    super.key,
    required this.currentQuantity,
    required this.feePerDispenser,
    required this.held,
    this.truck,
  });

  final int currentQuantity;

  /// Fee of one dispenser; null when unknown.
  final int? feePerDispenser;

  /// Dispensers of the rental's type the customer holds now.
  final int held;

  /// The dispensers of the rental's type on today's truck; null without a
  /// route today or when the count cannot be read, which warns on any
  /// delivery (L8).
  final TruckContainers? truck;

  static const confirmKey = Key('change-rental-quantity-confirm');
  static const noTruckDispensersKey = Key(
    'change-rental-quantity-no-truck-dispensers',
  );
  static const quantityCountKey = Key('change-rental-quantity');
  static const quantityFewerKey = Key('change-rental-quantity-fewer');
  static const quantityMoreKey = Key('change-rental-quantity-more');
  static const movedCountKey = Key('change-rental-quantity-moved');
  static const movedFewerKey = Key('change-rental-quantity-moved-fewer');
  static const movedMoreKey = Key('change-rental-quantity-moved-more');

  @override
  State<ChangeRentalQuantitySheet> createState() =>
      _ChangeRentalQuantitySheetState();
}

class _ChangeRentalQuantitySheetState extends State<ChangeRentalQuantitySheet> {
  /// One more by default; one fewer when it is already at the most.
  late int _quantity = widget.currentQuantity < StartRentalUseCase.maxQuantity
      ? widget.currentQuantity + 1
      : widget.currentQuantity - 1;
  late int _moved = _maxMoved;

  int get _maxMoved => ChangeRentalQuantityUseCase.maxMoved(
    widget.currentQuantity,
    _quantity,
    widget.held,
  );

  bool get _up => _quantity > widget.currentQuantity;
  bool get _changed => _quantity != widget.currentQuantity;

  /// Going up, the truck does not carry the dispensers delivered now.
  bool get _lacksTruckDispensers =>
      _up && StartRentalSheet.lacksTruckDispensers(widget.truck, _moved);

  /// Pops the choice; without the dispensers on the truck, only after the
  /// driver confirms it anyway (S18).
  Future<void> _confirm() async {
    if (_lacksTruckDispensers) {
      final proceed = await confirmWithoutTruckDispensers(
        context,
        proceedLabel: 'Confirmar igual',
      );
      if (!proceed || !mounted) return;
    }
    Navigator.of(context).pop((quantity: _quantity, dispensersMoved: _moved));
  }

  void _setQuantity(int quantity) => setState(() {
    _quantity = quantity;
    _moved = _maxMoved;
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fee = widget.feePerDispenser;
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cambiar cantidad', style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Hoy tiene ${StartRentalUseCase.dispensersPhrase(widget.currentQuantity)}.',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text('Cantidad de dispensers', style: textTheme.labelLarge),
            const SizedBox(height: 4),
            QuantityStepper(
              value: _quantity,
              min: 1,
              max: StartRentalUseCase.maxQuantity,
              onChanged: _setQuantity,
              countKey: ChangeRentalQuantitySheet.quantityCountKey,
              fewerKey: ChangeRentalQuantitySheet.quantityFewerKey,
              moreKey: ChangeRentalQuantitySheet.quantityMoreKey,
            ),
            if (_changed) ...[
              const SizedBox(height: 12),
              if (fee != null)
                Text(
                  'Cuota nueva: ${formatMoney(fee * _quantity)} desde el '
                  'próximo cobro',
                  style: textTheme.titleMedium,
                ),
              Text('No se cobra nada ahora.', style: textTheme.bodySmall),
              const SizedBox(height: 16),
              Text(
                _up
                    ? 'Dispensers que se entregan ahora'
                    : 'Dispensers que devuelve ahora',
                style: textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              QuantityStepper(
                value: _moved,
                max: _maxMoved,
                onChanged: (v) => setState(() => _moved = v),
                countKey: ChangeRentalQuantitySheet.movedCountKey,
                fewerKey: ChangeRentalQuantitySheet.movedFewerKey,
                moreKey: ChangeRentalQuantitySheet.movedMoreKey,
              ),
            ],
            if (_changed && _lacksTruckDispensers) ...[
              const SizedBox(height: 16),
              const NoTruckDispensersNote(
                key: ChangeRentalQuantitySheet.noTruckDispensersKey,
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: ChangeRentalQuantitySheet.confirmKey,
                onPressed: _changed ? _confirm : null,
                child: const Text('Cambiar cantidad'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
