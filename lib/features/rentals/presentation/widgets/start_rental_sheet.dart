import 'package:flutter/material.dart';

import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/inventory/presentation/widgets/skeleton_exchange.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/presentation/widgets/amount_field.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/rental_summary.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/presentation/widgets/payment_method_icon.dart';

/// What the driver chose to start a rental with.
typedef StartRentalChoice = ({
  String productId,
  bool dispenserDelivered,
  int bidones,

  /// Containers the customer hands back now, by container code; only
  /// quantities above zero (S6 a).
  Map<String, int> returns,

  /// The first fee paid now, the whole fee (S6 b); null leaves it as debt,
  /// or for the system to charge when the fee is unknown.
  PaymentSplit? feePayment,
});

/// Opens the [StartRentalSheet]; null when the driver closes it.
Future<StartRentalChoice?> showStartRentalSheet(
  BuildContext context, {
  required List<RentalOffer> offers,
  required List<ContainerType> containerTypes,
  required Map<String, int> custody,
  required Map<String, int> fees,
  Map<String, TruckContainers> truck = const {},
}) => showModalBottomSheet<StartRentalChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => StartRentalSheet(
    offers: offers,
    containerTypes: containerTypes,
    custody: custody,
    fees: fees,
    truck: truck,
  ),
);

/// "Dar de alta el alquiler" (S17 a): confirms the rental product and how
/// many of the included bidones the driver leaves now (0 up to the included
/// quantity; the rest stays in favor).
///
/// The dispenser is not a choice (S12 a): "Se entrega el Dispenser Frío y
/// Calor", or "Ya tiene el dispenser en comodato" when the customer holds
/// one of the rental's type before the start, and then none goes. A
/// dispenser that goes shows "En el camión: N" when today's route is known,
/// in the destructive color when the truck runs short: a warning, never a
/// limit (S13).
///
/// "Primera cuota" (S6 b, S9) shows the first fee of the chosen product and
/// requires paying it now (efectivo, transferencia or mixto, the whole fee)
/// or leaving it as debt. Without a known fee there is nothing to choose:
/// the system charges it.
///
/// "Envases que devuelve" (S6 a) lists only the container of the rental's
/// included bidones (the 20L bidón), from 0 up to what the customer held
/// before the start; hidden when they hold none.
class StartRentalSheet extends StatefulWidget {
  const StartRentalSheet({
    super.key,
    required this.offers,
    required this.containerTypes,
    required this.custody,
    required this.fees,
    this.truck = const {},
  }) : assert(offers.length > 0);

  final List<RentalOffer> offers;

  /// The container types catalog, in its order.
  final List<ContainerType> containerTypes;

  /// Containers of each code the customer holds before the start.
  final Map<String, int> custody;

  /// The first fee of each offer, by its product id; absent when unknown.
  final Map<String, int> fees;

  /// The containers on today's truck, by container code; a code is absent
  /// without a route today.
  final Map<String, TruckContainers> truck;

  static const confirmKey = Key('start-rental-confirm');
  static const bidonesCountKey = Key('start-rental-bidones');
  static const fewerKey = Key('start-rental-fewer');
  static const moreKey = Key('start-rental-more');
  static Key returnCountKey(String code) =>
      ValueKey('start-rental-return-$code');
  static Key returnFewerKey(String code) =>
      ValueKey('start-rental-return-fewer-$code');
  static Key returnMoreKey(String code) =>
      ValueKey('start-rental-return-more-$code');
  static const payNowKey = Key('start-rental-pay-now');
  static const debtKey = Key('start-rental-debt');
  static Key methodKey(PaymentMethod method) =>
      ValueKey('start-rental-method-${method.name}');
  static const cashKey = Key('start-rental-cash');
  static const transferKey = Key('start-rental-transfer');

  /// The methods the first fee can be paid with.
  static const feeMethods = [
    PaymentMethod.cash,
    PaymentMethod.transfer,
    PaymentMethod.mixed,
  ];

  @override
  State<StartRentalSheet> createState() => _StartRentalSheetState();
}

class _StartRentalSheetState extends State<StartRentalSheet> {
  late RentalOffer _offer = widget.offers.first;
  late int _bidones = _offer.includedQuantity;
  final _returns = <String, int>{};

  /// Set by the first "Dar de alta": the sheet closes once (S10).
  bool _confirmed = false;

  /// Null until the driver chooses: true pays now, false leaves it as debt.
  bool? _payNow;
  PaymentMethod? _method;
  final _cash = TextEditingController();
  final _transfer = TextEditingController();

  /// The start always delivers the dispenser, unless the customer already
  /// holds one of the rental's type: then none goes again (S12 a).
  bool get _dispenserDelivered =>
      (widget.custody[_offer.containerType] ?? 0) <= 0;

  int? get _fee => widget.fees[_offer.productId];
  int get _cashPart => AmountField.parseAmount(_cash.text) ?? 0;
  int get _transferPart => AmountField.parseAmount(_transfer.text) ?? 0;

  /// The payment of the whole fee as chosen; null when not paying now or
  /// while the choice is incomplete.
  PaymentSplit? get _feePayment {
    final fee = _fee;
    if (fee == null || _payNow != true) return null;
    return switch (_method) {
      PaymentMethod.cash => PaymentSplit(cash: fee),
      PaymentMethod.transfer => PaymentSplit(transfer: fee),
      PaymentMethod.mixed when _cashPart + _transferPart == fee => PaymentSplit(
        cash: _cashPart,
        transfer: _transferPart,
      ),
      _ => null,
    };
  }

  bool get _canConfirm =>
      _fee == null || _payNow == false || _feePayment != null;

  void _choosePayNow(bool payNow) => setState(() {
    _payNow = payNow;
    _resetMethod(null);
  });

  void _chooseMethod(PaymentMethod method) =>
      setState(() => _resetMethod(method));

  /// [method] with no amounts typed yet.
  void _resetMethod(PaymentMethod? method) {
    _method = method;
    _cash.clear();
    _transfer.clear();
  }

  @override
  void dispose() {
    _cash.dispose();
    _transfer.dispose();
    super.dispose();
  }

  /// The container the selected rental lends with its bidones (the 20L
  /// bidón), when the customer held some before the start, with that
  /// custody: nobody hands back more than they hold, nor other types.
  List<(ContainerType, int)> get _returnable => [
    for (final type in widget.containerTypes)
      if (type.code == _offer.includedContainerType)
        if ((widget.custody[type.code] ?? 0) case final held when held > 0)
          (type, held),
  ];

  void _select(RentalOffer offer) => setState(() {
    _offer = offer;
    _bidones = offer.includedQuantity;
    // Another product may lend another container.
    _returns.clear();
    // Another product has another fee: the driver chooses again.
    _payNow = null;
    _resetMethod(null);
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final max = _offer.includedQuantity;
    // Scrolls when the returnable types make it taller than the screen.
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
            Text('Dar de alta el alquiler', style: textTheme.titleLarge),
            const SizedBox(height: 16),
            Text('Producto', style: textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final offer in widget.offers)
                  ChoiceChip(
                    label: Text(offer.productName),
                    selected: offer == _offer,
                    onSelected: (_) => _select(offer),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.kitchen_outlined),
              title: Text(
                _dispenserDelivered
                    ? 'Se entrega el Dispenser Frío y Calor'
                    : 'Ya tiene el dispenser en comodato',
              ),
              subtitle: switch (widget.truck[_offer.containerType]) {
                final truck? when _dispenserDelivered => TruckCountLabel(
                  truck: truck,
                  delivered: 1,
                  returned: 0,
                ),
                _ => null,
              },
            ),
            if (max > 0) ...[
              const SizedBox(height: 8),
              Text('Bidones que deja ahora', style: textTheme.labelLarge),
              const SizedBox(height: 4),
              _QuantityStepper(
                value: _bidones,
                max: max,
                onChanged: (v) => setState(() => _bidones = v),
                countKey: StartRentalSheet.bidonesCountKey,
                fewerKey: StartRentalSheet.fewerKey,
                moreKey: StartRentalSheet.moreKey,
              ),
              const SizedBox(height: 4),
              Text(switch (bidonesPhrase(max - _bidones)) {
                final rest? => 'Incluye $max por mes. Quedan $rest.',
                null => 'Incluye $max por mes.',
              }, style: textTheme.bodySmall),
            ],
            if (_returnable.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Envases que devuelve', style: textTheme.labelLarge),
              for (final (type, held) in _returnable)
                Row(
                  children: [
                    Expanded(
                      child: Text(type.label, style: textTheme.bodyLarge),
                    ),
                    _QuantityStepper(
                      value: _returns[type.code] ?? 0,
                      max: held,
                      onChanged: (v) => setState(() => _returns[type.code] = v),
                      countKey: StartRentalSheet.returnCountKey(type.code),
                      fewerKey: StartRentalSheet.returnFewerKey(type.code),
                      moreKey: StartRentalSheet.returnMoreKey(type.code),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 16),
            _FirstFeeSection(
              fee: _fee,
              payNow: _payNow,
              method: _method,
              cash: _cash,
              transfer: _transfer,
              onPayNow: _choosePayNow,
              onMethod: _chooseMethod,
              onAmountChanged: () => setState(() {}),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: StartRentalSheet.confirmKey,
                onPressed: !_canConfirm || _confirmed
                    ? null
                    : () {
                        // A second tap before the sheet closes pops nothing
                        // else.
                        if (_confirmed) return;
                        _confirmed = true;
                        Navigator.of(context).pop((
                          productId: _offer.productId,
                          dispenserDelivered: _dispenserDelivered,
                          bidones: _bidones,
                          returns: {
                            for (final entry in _returns.entries)
                              if (entry.value > 0) entry.key: entry.value,
                          },
                          feePayment: _feePayment,
                        ));
                      },
                child: const Text('Dar de alta'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Primera cuota": the fee and the required choice to pay it now (with
/// its method; mixto asks both parts) or leave it as debt; without a [fee],
/// only that the system charges it.
class _FirstFeeSection extends StatelessWidget {
  const _FirstFeeSection({
    required this.fee,
    required this.payNow,
    required this.method,
    required this.cash,
    required this.transfer,
    required this.onPayNow,
    required this.onMethod,
    required this.onAmountChanged,
  });

  final int? fee;
  final bool? payNow;
  final PaymentMethod? method;
  final TextEditingController cash;
  final TextEditingController transfer;
  final ValueChanged<bool> onPayNow;
  final ValueChanged<PaymentMethod> onMethod;
  final VoidCallback onAmountChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fee = this.fee;
    if (fee == null) {
      return Text(
        'La primera cuota la carga el sistema y aparece en la cuenta al '
        'sincronizar.',
        style: textTheme.bodyMedium,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Primera cuota: ${formatMoney(fee)}',
          style: textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: StartRentalSheet.payNowKey,
              label: const Text('Paga la cuota ahora'),
              selected: payNow == true,
              onSelected: (_) => onPayNow(true),
            ),
            ChoiceChip(
              key: StartRentalSheet.debtKey,
              label: const Text('Queda como deuda'),
              selected: payNow == false,
              onSelected: (_) => onPayNow(false),
            ),
          ],
        ),
        if (payNow == true) ...[
          const SizedBox(height: 12),
          Text('Forma de pago', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in StartRentalSheet.feeMethods)
                ChoiceChip(
                  key: StartRentalSheet.methodKey(m),
                  avatar: Icon(paymentMethodIcon(m)),
                  label: Text(m.label),
                  selected: method == m,
                  onSelected: (_) => onMethod(m),
                ),
            ],
          ),
          if (method == PaymentMethod.mixed) ...[
            const SizedBox(height: 12),
            AmountField(
              key: StartRentalSheet.cashKey,
              label: 'Efectivo',
              controller: cash,
              onChanged: (_) => onAmountChanged(),
            ),
            const SizedBox(height: 8),
            AmountField(
              key: StartRentalSheet.transferKey,
              label: 'Transferencia',
              controller: transfer,
              onChanged: (_) => onAmountChanged(),
            ),
            const SizedBox(height: 4),
            Text(switch (fee -
                (AmountField.parseAmount(cash.text) ?? 0) -
                (AmountField.parseAmount(transfer.text) ?? 0)) {
              0 => 'Cubierto',
              < 0 => 'Excede la cuota',
              final rest => 'Restante: ${formatMoney(rest)}',
            }, style: textTheme.bodySmall),
          ],
        ],
      ],
    );
  }
}

/// A −/+ counter from 0 up to [max].
class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({
    required this.value,
    required this.max,
    required this.onChanged,
    required this.countKey,
    required this.fewerKey,
    required this.moreKey,
  });

  final int value;
  final int max;
  final ValueChanged<int> onChanged;
  final Key countKey;
  final Key fewerKey;
  final Key moreKey;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.filledTonal(
        key: fewerKey,
        onPressed: value > 0
            ? () => onChanged((value - 1).clamp(0, max))
            : null,
        icon: const Icon(Icons.remove_rounded),
        tooltip: 'Uno menos',
      ),
      SizedBox(
        width: 48,
        child: Text(
          '$value',
          key: countKey,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      IconButton.filledTonal(
        key: moreKey,
        onPressed: value < max
            ? () => onChanged((value + 1).clamp(0, max))
            : null,
        icon: const Icon(Icons.add_rounded),
        tooltip: 'Uno más',
      ),
    ],
  );
}
