import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/core/widgets/suggestion_chips.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/payments/presentation/widgets/amount_field.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';

/// Called with what the driver corrects ([containerType] only for
/// containers, [productId] only for units), the real balance they counted
/// (debt: negative is credit; units: negative is owed) and the trimmed
/// reason.
typedef BalanceCorrectionConfirm =
    FutureOr<void> Function(
      BalanceTarget target,
      String? containerType,
      String? productId,
      int counted,
      String reason,
    );

/// Bottom sheet where the driver loads the REAL balance they counted for
/// the debt, one container type or the units in favor of one product of a
/// customer, with a required reason.
///
/// Presentational: the caller supplies the balances and saves on
/// [onConfirm]; the sheet stays open until the caller closes it.
class BalanceCorrectionSheet extends StatefulWidget {
  const BalanceCorrectionSheet({
    super.key,
    required this.debt,
    required this.containerTypes,
    required this.custody,
    required this.onConfirm,
    this.initialTarget = BalanceTarget.debt,
    this.initialContainerType,
    this.units = const [],
    this.initialProductId,
  });

  static const countFieldKey = Key('balance-correction-count');
  static const reasonFieldKey = Key('balance-correction-reason');

  static const minReasonLength = 3;
  static const maxReasonLength = 500;

  /// Quick reasons offered for the debt (S1).
  static const debtReasons = [
    'Pago no registrado',
    'Error en la carga anterior',
    'Acuerdo con el cliente',
  ];

  /// Quick reasons offered for a container type (S1).
  static const containerReasons = [
    'Conteo en el domicilio',
    'Devolvió envases sin registrar',
    'Entrega no registrada',
  ];

  /// Quick reasons offered for the units in favor of a product (S4).
  static const unitsReasons = [
    'Conteo en el domicilio',
    'Entrega no registrada',
    'Error en la carga anterior',
  ];

  /// The most units in favor (or owed) a correction takes.
  static const maxUnits = 999;

  /// The customer account the device shows (positive: the customer owes).
  final int debt;

  /// The catalog container types.
  final List<ContainerType> containerTypes;

  /// Containers the customer holds, by catalog code.
  final Map<String, int> custody;
  final BalanceCorrectionConfirm onConfirm;
  final BalanceTarget initialTarget;

  /// The container type selected on open when [initialTarget] is
  /// containers; the first offered type when null or unknown.
  final String? initialContainerType;

  /// The customer's units in favor, one per product; each can be corrected.
  final List<UnitsInFavor> units;

  /// The product selected on open when [initialTarget] is units; the first
  /// offered product when null or unknown.
  final String? initialProductId;

  @override
  State<BalanceCorrectionSheet> createState() => _BalanceCorrectionSheetState();
}

/// One thing the driver can correct, with the balance shown for it.
class _TargetOption {
  const _TargetOption.debt(this.current)
    : target = BalanceTarget.debt,
      code = null,
      label = 'Deuda';

  const _TargetOption.containers(this.code, this.label, this.current)
    : target = BalanceTarget.containers;

  _TargetOption.units(UnitsInFavor u)
    : target = BalanceTarget.units,
      code = u.productId,
      label = 'Bidones a favor · ${u.productName}',
      current = u.units;

  final BalanceTarget target;

  /// The container type code, or the product id for units.
  final String? code;
  final String label;
  final int current;
}

class _BalanceCorrectionSheetState extends State<BalanceCorrectionSheet> {
  static final _wholeNumber = RegExp(r'^\d+$');

  final _countController = TextEditingController();
  final _reasonController = TextEditingController();
  late BalanceTarget _target;

  /// The selected container type code, or product id for units.
  String? _code;

  /// Debt: the counted amount is in the customer's favor.
  late bool _credit;

  /// Units: the counted units are owed by the customer.
  bool _owes = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final codes = [
      for (final o in _options)
        if (o.target == widget.initialTarget && o.code != null) o.code!,
    ];
    final asked = widget.initialTarget == BalanceTarget.units
        ? widget.initialProductId
        : widget.initialContainerType;
    if (widget.initialTarget != BalanceTarget.debt && codes.isNotEmpty) {
      _target = widget.initialTarget;
      _code = codes.contains(asked) ? asked : codes.first;
    } else {
      _target = BalanceTarget.debt;
    }
    _credit = widget.debt < 0;
    if (_target == BalanceTarget.units) _owes = _current < 0;
  }

  @override
  void dispose() {
    _countController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  /// The debt and every catalog type. A code the customer holds that the
  /// catalog no longer lists is left out: the server could never take its
  /// correction.
  List<_TargetOption> get _options => [
    _TargetOption.debt(widget.debt),
    for (final type in widget.containerTypes)
      _TargetOption.containers(
        type.code,
        type.label,
        widget.custody[type.code] ?? 0,
      ),
    for (final u in widget.units) _TargetOption.units(u),
  ];

  bool _isSelected(_TargetOption option) =>
      option.target == _target && option.code == _code;

  int get _current => switch (_target) {
    BalanceTarget.debt => widget.debt,
    BalanceTarget.containers => widget.custody[_code] ?? 0,
    BalanceTarget.units =>
      widget.units.where((u) => u.productId == _code).firstOrNull?.units ?? 0,
  };

  /// The counted balance typed so far; null while it does not parse.
  int? get _counted {
    final text = _countController.text.trim();
    switch (_target) {
      case BalanceTarget.containers:
        return _wholeNumber.hasMatch(text) ? int.parse(text) : null;
      case BalanceTarget.units:
        if (!_wholeNumber.hasMatch(text)) return null;
        final units = int.parse(text);
        if (units > BalanceCorrectionSheet.maxUnits) return null;
        return _owes ? -units : units;
      case BalanceTarget.debt:
        final amount = AmountField.parseAmount(text);
        if (amount == null) return null;
        return _credit && amount != 0 ? -amount : amount;
    }
  }

  String get _reason => _reasonController.text.trim();

  bool get _canConfirm =>
      !_saving &&
      _counted != null &&
      _reason.length >= BalanceCorrectionSheet.minReasonLength &&
      _reason.length <= BalanceCorrectionSheet.maxReasonLength;

  List<String> get _reasonSuggestions => switch (_target) {
    BalanceTarget.debt => BalanceCorrectionSheet.debtReasons,
    BalanceTarget.containers => BalanceCorrectionSheet.containerReasons,
    BalanceTarget.units => BalanceCorrectionSheet.unitsReasons,
  };

  void _applyReason(String reason) {
    SuggestionChips.applyTo(_reasonController, reason);
    setState(() {});
  }

  String _format(int value) => _formatFor(_target, value);

  static String _formatFor(BalanceTarget target, int value) =>
      switch (target) {
        BalanceTarget.debt => formatAccountBalance(value),
        BalanceTarget.containers => '$value',
        BalanceTarget.units => value < 0 ? 'Debe ${-value}' : '$value',
      };

  void _select(_TargetOption option) {
    if (_isSelected(option)) return;
    setState(() {
      _target = option.target;
      _code = option.code;
      if (_target == BalanceTarget.units) _owes = _current < 0;
      _countController.clear();
    });
  }

  Future<void> _confirm() async {
    final counted = _counted;
    if (counted == null || !_canConfirm) return;
    setState(() => _saving = true);
    try {
      await widget.onConfirm(
        _target,
        _target == BalanceTarget.containers ? _code : null,
        _target == BalanceTarget.units ? _code : null,
        counted,
        _reason,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final counted = _counted;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.marilin.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Corregir saldo',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: context.marilin.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Cargá el saldo real que contaste, no la diferencia.',
              style: TextStyle(fontSize: 13, color: context.marilin.textMuted),
            ),
            const SizedBox(height: 20),
            _sectionLabel('¿Qué corregís?'),
            const SizedBox(height: 8),
            for (final option in _options) ...[
              _TargetTile(
                label: option.label,
                value: _formatFor(option.target, option.current),
                selected: _isSelected(option),
                onTap: _saving ? null : () => _select(option),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 12),
            _sectionLabel('Saldo real que contaste'),
            const SizedBox(height: 8),
            if (_target == BalanceTarget.debt) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Debe')),
                  ButtonSegment(value: true, label: Text('Saldo a favor')),
                ],
                selected: {_credit},
                showSelectedIcon: false,
                onSelectionChanged: _saving
                    ? null
                    : (selection) => setState(() => _credit = selection.single),
              ),
              const SizedBox(height: 12),
              AmountField(
                key: BalanceCorrectionSheet.countFieldKey,
                label: 'Monto',
                controller: _countController,
                onChanged: (_) => setState(() {}),
              ),
            ] else if (_target == BalanceTarget.units) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('A favor')),
                  ButtonSegment(value: true, label: Text('Debe')),
                ],
                selected: {_owes},
                showSelectedIcon: false,
                onSelectionChanged: _saving
                    ? null
                    : (selection) => setState(() => _owes = selection.single),
              ),
              const SizedBox(height: 12),
              _ContainerCountField(
                controller: _countController,
                onChanged: (_) => setState(() {}),
                label: 'Bidones',
                max: BalanceCorrectionSheet.maxUnits,
              ),
            ] else
              _ContainerCountField(
                controller: _countController,
                onChanged: (_) => setState(() {}),
              ),
            if (counted != null) ...[
              const SizedBox(height: 10),
              Text(
                'Pasa de ${_format(_current)} a ${_format(counted)}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.marilin.ink,
                ),
              ),
            ],
            const SizedBox(height: 20),
            _sectionLabel('Motivo'),
            const SizedBox(height: 8),
            SuggestionChips(
              suggestions: _reasonSuggestions,
              onSelected: _saving ? null : _applyReason,
            ),
            const SizedBox(height: 10),
            TextField(
              key: BalanceCorrectionSheet.reasonFieldKey,
              controller: _reasonController,
              onChanged: (_) => setState(() {}),
              minLines: 2,
              maxLines: 4,
              maxLength: BalanceCorrectionSheet.maxReasonLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: _inputDecoration(
                context,
                hintText: 'Ej.: el cliente devolvió 2 bidones sin registrar',
                helperText:
                    'Obligatorio, al menos '
                    '${BalanceCorrectionSheet.minReasonLength} caracteres.',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: context.marilin.textMuted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Se aplica ahora y la oficina la revisa.',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.marilin.textMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _canConfirm ? _confirm : null,
              style: FilledButton.styleFrom(
                backgroundColor: MarilinColors.brandBlue,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(52),
              ),
              child: const Text(
                'Guardar corrección',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w800,
      color: context.marilin.ink,
    ),
  );
}

InputDecoration _inputDecoration(
  BuildContext context, {
  String? labelText,
  String? hintText,
  String? helperText,
  String? errorText,
}) => InputDecoration(
  labelText: labelText,
  hintText: hintText,
  helperText: helperText,
  errorText: errorText,
  filled: true,
  fillColor: context.marilin.fill,
  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: context.marilin.border),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: context.marilin.border),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: MarilinColors.brandBlue, width: 1.5),
  ),
);

/// Whole count; flags anything with decimals instead of silently dropping
/// the separator, and anything above [max] when there is one.
class _ContainerCountField extends StatelessWidget {
  const _ContainerCountField({
    required this.controller,
    required this.onChanged,
    this.label = 'Envases',
    this.max,
  });

  static final _wholeNumber = RegExp(r'^\d+$');

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String label;
  final int? max;

  @override
  Widget build(BuildContext context) {
    final text = controller.text.trim();
    final invalid = text.isNotEmpty && !_wholeNumber.hasMatch(text);
    final tooMany =
        !invalid && max != null && text.isNotEmpty && int.parse(text) > max!;
    return TextField(
      key: BalanceCorrectionSheet.countFieldKey,
      controller: controller,
      onChanged: onChanged,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      decoration: _inputDecoration(
        context,
        labelText: label,
        errorText: invalid
            ? 'Ingresá un número entero, sin decimales.'
            : tooMany
            ? 'Hasta $max bidones.'
            : null,
      ),
    );
  }
}

/// A selectable row: what can be corrected and its current balance.
class _TargetTile extends StatelessWidget {
  const _TargetTile({
    required this.label,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String value;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? MarilinColors.brandBlue : context.marilin.border;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? context.marilin.soft(
                MarilinColors.brandBlue.withValues(alpha: 0.08),
              )
            : context.marilin.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color, width: selected ? 1.5 : 1),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: selected
                      ? MarilinColors.brandBlue
                      : context.marilin.textMuted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: context.marilin.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: context.marilin.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
