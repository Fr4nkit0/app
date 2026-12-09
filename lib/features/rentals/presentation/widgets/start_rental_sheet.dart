import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/core/utils/money_input.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/inventory/presentation/widgets/skeleton_exchange.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/presentation/widgets/amount_field.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/rental_summary.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/widgets/quantity_stepper.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/presentation/widgets/payment_method_icon.dart';

/// What the driver chose to start a rental with.
typedef StartRentalChoice = ({
  String productId,

  /// Dispensers the rental covers (S14), 1..20; always 1 without
  /// RENTAL_DELIVERIES.
  int quantity,

  /// The dispensers the start delivers: the ones the customer lacks of
  /// [quantity].
  int dispensersDelivered,
  int bidones,

  /// Containers the customer hands back now, by container code; only
  /// quantities above zero (S6 a).
  Map<String, int> returns,

  /// The first fee paid now, whole or in part (S6 b, S4); null leaves it
  /// as debt, or for the system to charge when the fee is unknown.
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
  bool quantityEnabled = false,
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
    quantityEnabled: quantityEnabled,
  ),
);

/// "Dar de alta el alquiler" (S17 a): confirms the rental product, how many
/// dispensers it covers ("Cantidad de dispensers", 1..20, only with
/// [quantityEnabled], S14) and how many of the included bidones the driver
/// leaves now (0 up to the included quantity × the dispensers; the rest
/// stays in favor).
///
/// The dispensers are not a choice (S12 a, S14): the start delivers the
/// ones the customer lacks of that quantity ("Se entrega el Dispenser Frío
/// y Calor", "Se entregan 2 dispensers (ya tiene 1)"), or none when they
/// hold them all ("Ya tiene el dispenser en comodato", "Ya tiene los 3
/// dispensers en comodato"). Dispensers that go show "En el camión: N"
/// when today's route is known, in the destructive color when the truck
/// runs short of them (S13). A rental expects a dispenser on the truck
/// (field test 5, S12): delivering more than the truck carries, or any
/// delivery without a count (no route today, or it cannot be read, L8),
/// warns with [noTruckDispensersMessage]. The driver can still register it
/// after confirming "Dar de alta igual" (S18): the office may not have
/// registered the load and corrects it from the web. Delivering none needs
/// nothing.
///
/// "Primera cuota" (S6 b, S9) shows the first fee of the chosen product ×
/// the dispensers and requires paying it now (efectivo, transferencia or
/// mixto) or leaving it as debt. Paid now, "Monto que paga" starts at the
/// whole fee and takes any amount above 0 up to it (S4): a partial one
/// shows "Queda debiendo $X", what stays owed. Without a known fee there
/// is nothing to choose: the system charges it.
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
    this.quantityEnabled = false,
  }) : assert(offers.length > 0);

  final List<RentalOffer> offers;

  /// The container types catalog, in its order.
  final List<ContainerType> containerTypes;

  /// Containers of each code the customer holds before the start.
  final Map<String, int> custody;

  /// The fee of one dispenser of each offer, by its product id; absent
  /// when unknown.
  final Map<String, int> fees;

  /// Whether the driver can choose more than one dispenser
  /// (RENTAL_DELIVERIES, the server deploy of S15).
  final bool quantityEnabled;

  /// The containers on today's truck, by container code; a code is absent
  /// without a route today, which warns when delivering dispensers (L8).
  final Map<String, TruckContainers> truck;

  static const confirmKey = Key('start-rental-confirm');
  static const noTruckDispensersKey = Key('start-rental-no-truck-dispensers');

  /// The warning of a rental start or raise that delivers dispensers the
  /// truck does not carry (field test 5, S12, S18).
  static const noTruckDispensersMessage =
      'Sin dispensers cargados en el camión';

  /// Why it can still be registered: the office fixes the load (S18).
  static const noTruckDispensersHint =
      'La oficina corrige la carga desde la web';

  /// Whether delivering [delivered] dispensers needs more than [truck]
  /// carries. Without a count (null: no route today, or it cannot be read)
  /// nothing was loaded, so any delivery lacks them (L8); delivering none
  /// never does.
  static bool lacksTruckDispensers(TruckContainers? truck, int delivered) =>
      delivered > 0 && (truck == null || truck.remaining < delivered);
  static const bidonesCountKey = Key('start-rental-bidones');
  static const fewerKey = Key('start-rental-fewer');
  static const moreKey = Key('start-rental-more');
  static const quantityCountKey = Key('start-rental-quantity');
  static const quantityFewerKey = Key('start-rental-quantity-fewer');
  static const quantityMoreKey = Key('start-rental-quantity-more');

  /// "Se entrega el Dispenser Frío y Calor", "Se entregan 2 dispensers (ya
  /// tiene 1)", "Ya tiene los 3 dispensers en comodato": what a start of
  /// [quantity] delivers when the customer holds [held] of the type.
  static String dispensersText(int quantity, int held) {
    final toDeliver = StartRentalUseCase.dispensersToDeliverFor(quantity, held);
    if (quantity == 1) {
      return toDeliver > 0
          ? 'Se entrega el Dispenser Frío y Calor'
          : 'Ya tiene el dispenser en comodato';
    }
    if (toDeliver == 0) return 'Ya tiene los $quantity dispensers en comodato';
    final deliver = toDeliver == 1
        ? 'Se entrega 1 dispenser'
        : 'Se entregan $toDeliver dispensers';
    return held > 0 ? '$deliver (ya tiene $held)' : deliver;
  }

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
  static const amountKey = Key('start-rental-amount');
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
  int _quantity = 1;
  late int _bidones = _offer.includedQuantity;
  final _returns = <String, int>{};

  /// Set by the first "Dar de alta": the sheet closes once (S10).
  bool _confirmed = false;

  /// Null until the driver chooses: true pays now, false leaves it as debt.
  bool? _payNow;
  PaymentMethod? _method;
  final _amount = TextEditingController();
  final _cash = TextEditingController();
  final _transfer = TextEditingController();

  /// The dispensers of the rental's type the customer holds before it.
  int get _held => widget.custody[_offer.containerType] ?? 0;

  /// The start delivers the dispensers the customer lacks of the quantity
  /// (S12 a, S14).
  int get _dispensersDelivered =>
      StartRentalUseCase.dispensersToDeliverFor(_quantity, _held);

  /// The bidones included per month: the inclusion × the dispensers.
  int get _maxBidones => _offer.includedQuantity * _quantity;

  int? get _fee => switch (widget.fees[_offer.productId]) {
    final unit? => unit * _quantity,
    null => null,
  };

  /// Another quantity: the bidones left at the old maximum follow the new
  /// one; fewer chosen stay, below the new maximum.
  ///
  /// An amount paid at the whole fee follows the new one.
  void _setQuantity(int quantity) => setState(() {
    final atMax = _bidones == _maxBidones;
    final atFee = _amountPaid != null && _amountPaid == _fee;
    _quantity = quantity;
    _bidones = atMax ? _maxBidones : _bidones.clamp(0, _maxBidones);
    if (atFee) _resetAmount();
  });
  int? get _amountPaid => AmountField.parseAmount(_amount.text);
  int get _cashPart => AmountField.parseAmount(_cash.text) ?? 0;
  int get _transferPart => AmountField.parseAmount(_transfer.text) ?? 0;

  /// The payment of the amount paid now as chosen (above 0, up to the fee;
  /// mixto's parts add up to it); null when not paying now or while the
  /// choice is incomplete or out of range.
  PaymentSplit? get _feePayment {
    final fee = _fee;
    final amount = _amountPaid;
    if (fee == null || _payNow != true) return null;
    if (amount == null || amount <= 0 || amount > fee) return null;
    return switch (_method) {
      PaymentMethod.cash => PaymentSplit(cash: amount),
      PaymentMethod.transfer => PaymentSplit(transfer: amount),
      PaymentMethod.mixed when _cashPart + _transferPart == amount =>
        PaymentSplit(cash: _cashPart, transfer: _transferPart),
      _ => null,
    };
  }

  /// The amount paid back at the whole fee.
  void _resetAmount() => _amount.text = switch (_fee) {
    final fee? => formatMoneyInput(fee),
    null => '',
  };

  /// The truck does not carry the dispensers the start delivers (S12).
  bool get _lacksTruckDispensers => StartRentalSheet.lacksTruckDispensers(
    widget.truck[_offer.containerType],
    _dispensersDelivered,
  );

  bool get _canConfirm =>
      _fee == null || _payNow == false || _feePayment != null;

  /// Pops the choice; without the dispensers on the truck, only after the
  /// driver confirms it anyway (S18).
  Future<void> _confirm() async {
    // A second tap before the sheet closes pops nothing else.
    if (_confirmed) return;
    if (_lacksTruckDispensers) {
      final proceed = await confirmWithoutTruckDispensers(
        context,
        proceedLabel: 'Dar de alta igual',
      );
      if (!proceed || !mounted || _confirmed) return;
    }
    _confirmed = true;
    Navigator.of(context).pop((
      productId: _offer.productId,
      quantity: _quantity,
      dispensersDelivered: _dispensersDelivered,
      bidones: _bidones,
      returns: {
        for (final entry in _returns.entries)
          if (entry.value > 0) entry.key: entry.value,
      },
      feePayment: _feePayment,
    ));
  }

  void _choosePayNow(bool payNow) => setState(() {
    _payNow = payNow;
    _resetAmount();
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
    _amount.dispose();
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
    _bidones = _maxBidones;
    // Another product may lend another container.
    _returns.clear();
    // Another product has another fee: the driver chooses again.
    _payNow = null;
    _resetMethod(null);
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final max = _maxBidones;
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
            if (widget.quantityEnabled) ...[
              const SizedBox(height: 16),
              Text('Cantidad de dispensers', style: textTheme.labelLarge),
              const SizedBox(height: 4),
              QuantityStepper(
                value: _quantity,
                min: 1,
                max: StartRentalUseCase.maxQuantity,
                onChanged: _setQuantity,
                countKey: StartRentalSheet.quantityCountKey,
                fewerKey: StartRentalSheet.quantityFewerKey,
                moreKey: StartRentalSheet.quantityMoreKey,
              ),
            ],
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.kitchen_outlined),
              title: Text(StartRentalSheet.dispensersText(_quantity, _held)),
              subtitle: switch (widget.truck[_offer.containerType]) {
                final truck? when _dispensersDelivered > 0 => TruckCountLabel(
                  truck: truck,
                  delivered: _dispensersDelivered,
                  returned: 0,
                ),
                _ => null,
              },
            ),
            if (max > 0) ...[
              const SizedBox(height: 8),
              Text('Bidones que deja ahora', style: textTheme.labelLarge),
              const SizedBox(height: 4),
              QuantityStepper(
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
                    QuantityStepper(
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
              amount: _amount,
              cash: _cash,
              transfer: _transfer,
              onPayNow: _choosePayNow,
              onMethod: _chooseMethod,
              onAmountChanged: () => setState(() {}),
            ),
            if (_lacksTruckDispensers) ...[
              const SizedBox(height: 16),
              const NoTruckDispensersNote(
                key: StartRentalSheet.noTruckDispensersKey,
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: StartRentalSheet.confirmKey,
                onPressed: !_canConfirm || _confirmed ? null : _confirm,
                child: const Text('Dar de alta'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Sin dispensers cargados en el camión" in the warning tone, with the
/// hint that the office corrects the load: a rental start or raise
/// delivers dispensers the truck does not carry, which the driver can
/// still confirm (S12, S18).
class NoTruckDispensersNote extends StatelessWidget {
  const NoTruckDispensersNote({super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.marilin.warning;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.local_shipping_outlined, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                StartRentalSheet.noTruckDispensersMessage,
                style: textTheme.bodyMedium?.copyWith(color: color),
              ),
              Text(
                StartRentalSheet.noTruckDispensersHint,
                style: textTheme.bodySmall?.copyWith(
                  color: context.marilin.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Asks the driver to confirm a rental start or raise that delivers
/// dispensers the truck does not carry (S18): true only for
/// [proceedLabel] ("Dar de alta igual", "Confirmar igual"); "Cancelar" or
/// closing it is false.
Future<bool> confirmWithoutTruckDispensers(
  BuildContext context, {
  required String proceedLabel,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.local_shipping_outlined,
          color: context.marilin.warning,
        ),
        title: const Text('Sin dispensers en el camión'),
        content: const Text(
          'El camión no tiene dispensers cargados para esta entrega. Podés '
          'registrarlo igual: la oficina corrige la carga desde la web.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(proceedLabel),
          ),
        ],
      ),
    ) ??
    false;

/// "Primera cuota": the fee and the required choice to pay it now (the
/// [amount], whole or in part, and its method; mixto asks both parts adding
/// up to it) or leave it as debt; without a [fee], only that the system
/// charges it.
class _FirstFeeSection extends StatelessWidget {
  const _FirstFeeSection({
    required this.fee,
    required this.payNow,
    required this.method,
    required this.amount,
    required this.cash,
    required this.transfer,
    required this.onPayNow,
    required this.onMethod,
    required this.onAmountChanged,
  });

  final int? fee;
  final bool? payNow;
  final PaymentMethod? method;
  final TextEditingController amount;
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
          AmountField(
            key: StartRentalSheet.amountKey,
            label: 'Monto que paga',
            controller: amount,
            onChanged: (_) => onAmountChanged(),
          ),
          if (switch (AmountField.parseAmount(amount.text)) {
                final paid? when paid > fee => 'Excede la cuota',
                final paid? when paid > 0 && paid < fee =>
                  'Queda debiendo ${formatMoney(fee - paid)}',
                _ => null,
              }
              case final note?) ...[
            const SizedBox(height: 4),
            Text(note, style: textTheme.bodySmall),
          ],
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
            Text(switch ((AmountField.parseAmount(amount.text) ?? 0) -
                (AmountField.parseAmount(cash.text) ?? 0) -
                (AmountField.parseAmount(transfer.text) ?? 0)) {
              0 => 'Cubierto',
              < 0 => 'Excede el monto',
              final rest => 'Restante: ${formatMoney(rest)}',
            }, style: textTheme.bodySmall),
          ],
        ],
      ],
    );
  }
}
