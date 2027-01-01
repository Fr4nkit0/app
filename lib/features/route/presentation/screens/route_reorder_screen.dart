import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/widgets/lifted_drag_proxy.dart';
import 'package:app/features/route/presentation/widgets/reorder_stop_tile.dart';

/// Lets the driver put today's pending stops in the order of their stack of
/// delivery cards. The whole route is listed: closed stops stay in their
/// place with their number and cannot be dragged (S1). Works offline: the repository saves the order locally and
/// queues it for the next sync.
class RouteReorderScreen extends ConsumerStatefulWidget {
  const RouteReorderScreen({super.key});

  @override
  ConsumerState<RouteReorderScreen> createState() => _RouteReorderScreenState();
}

class _RouteReorderScreenState extends ConsumerState<RouteReorderScreen> {
  /// Every stop of the route in the order the driver is building; null
  /// until the day's stops first arrive. Closed stops stay at their place in
  /// the route order (S1); only the pending ones move among the remaining
  /// places.
  List<RouteStop>? _stops;

  List<String> _initialPendingIds = const [];

  /// The route numbers the pending stops hold, ascending: the pending stop
  /// at each pending place gets the number at that place, so the visited
  /// stops keep theirs (S4). Empty when a stop has no route number; the list
  /// is then numbered from 1 by place.
  List<int> _pendingNumbers = const [];
  bool _saving = false;
  Object? _loadError;

  /// False while [initState] runs: the first value may arrive synchronously,
  /// before the first build, where [setState] is not needed.
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    // Snapshot the stops once: a later emission (e.g. a sync) must not undo
    // the order the driver is dragging.
    ref.listenManual<AsyncValue<List<RouteStop>>>(routeAllStopsProvider, (
      _,
      next,
    ) {
      if (_stops != null) return;
      next.when(
        data: _takeSnapshot,
        error: (error, _) => _update(() => _loadError = error),
        loading: () {},
      );
    }, fireImmediately: true);
    _initialized = true;
  }

  void _update(VoidCallback change) =>
      _initialized ? setState(change) : change();

  static bool _isPending(RouteStop stop) => stop.status == StopStatus.pending;

  void _takeSnapshot(List<RouteStop> stops) {
    // The route list comes pending-first (a pending reschedule lists with the
    // visited ones); the screen shows the route order, so closed stops sit in
    // their place (S1). Stops sharing a number (several routes) keep their
    // incoming relative order.
    final ordered = [...stops];
    if (stops.every((s) => s.routeNumber != null)) {
      final index = {for (var i = 0; i < stops.length; i++) stops[i].id: i};
      ordered.sort((a, b) {
        final byNumber = a.routeNumber!.compareTo(b.routeNumber!);
        return byNumber != 0 ? byNumber : index[a.id]!.compareTo(index[b.id]!);
      });
    }
    // The initial pending order is the shown one, so nothing is to save
    // until the driver moves a stop.
    final pending = ordered.where(_isPending).toList();
    final numbers = [for (final s in pending) ?s.routeNumber];
    final closedNumbered = stops.every(
      (s) => _isPending(s) || s.routeNumber != null,
    );
    _update(() {
      _stops = ordered;
      _initialPendingIds = pending.map((s) => s.id).toList();
      _pendingNumbers = numbers.length == pending.length && closedNumbered
          ? (numbers..sort())
          : const [];
      _loadError = null;
    });
  }

  List<RouteStop> get _pending =>
      _stops?.where(_isPending).toList() ?? const [];

  List<RouteStop> get _closed =>
      _stops?.where((s) => !_isPending(s)).toList() ?? const [];

  bool get _changed {
    if (_stops == null) return false;
    final pending = _pending;
    for (var i = 0; i < pending.length; i++) {
      if (pending[i].id != _initialPendingIds[i]) return true;
    }
    return false;
  }

  /// Moves the dragged pending stop and keeps every closed stop at its
  /// index: the result is the relative order of the pending stops in the
  /// list after the drop, laid back into the places the pending stops hold.
  void _onReorder(int oldIndex, int newIndex) {
    final stops = _stops!;
    if (!_isPending(stops[oldIndex])) return;
    setState(() {
      // ReorderableListView reports the index before removing the item.
      final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
      final moved = [...stops];
      moved.insert(target, moved.removeAt(oldIndex));
      final pendingInOrder = moved.where(_isPending).iterator;
      for (var i = 0; i < stops.length; i++) {
        if (_isPending(stops[i])) {
          pendingInOrder.moveNext();
          stops[i] = pendingInOrder.current;
        }
      }
    });
  }

  /// The number shown for the stop at [index]: closed stops keep their own,
  /// pending stops take the free numbers in their order (S4).
  int? _numberAt(List<RouteStop> stops, int index) {
    if (_pendingNumbers.isEmpty) return null;
    final stop = stops[index];
    if (!_isPending(stop)) return stop.routeNumber;
    final pendingPlace = stops.take(index).where(_isPending).length;
    return _pendingNumbers[pendingPlace];
  }

  static const _weekdays = [
    '',
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábados',
    'domingos',
  ];

  /// Asks whether the order is a one-off for today or the driver's pile for
  /// the coming routes of the same weekday; null when dismissed.
  Future<bool?> _askScope(List<RouteStop> stops) {
    final routeDay = stops.isEmpty ? DateTime.now() : stops.first.scheduledAt;
    final weekday = _weekdays[routeDay.weekday];
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('¿Para qué días es este orden?'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: const Text('Solo hoy'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: Text('Hoy y los próximos $weekday'),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final stops = _stops;
    if (stops == null || _saving) return;
    final pending = _pending;
    final closed = _closed;
    final applyToTemplate = await _askScope(stops);
    if (applyToTemplate == null || !mounted) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(reorderDayStopsUseCaseProvider).execute([
        ...pending.map((s) => s.id),
        ...closed.map((s) => s.id),
      ], applyToTemplate: applyToTemplate);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No pudimos guardar el orden. Probá de nuevo.'),
        ),
      );
      return;
    }
    if (!mounted) return;
    navigator.pop();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Orden guardado. Se sube en la próxima sincronización.'),
      ),
    );
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Descartar el nuevo orden?'),
        content: const Text('Las paradas quedan en el orden que tenían.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Seguir ordenando'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: MarilinColors.destructive,
            ),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final changed = _changed;
    final stops = _stops;
    final pending = _pending;
    final hasClosed = pending.length != (stops?.length ?? 0);

    return PopScope(
      canPop: !changed || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Ordenar paradas')),
        body: stops == null
            ? _loadError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No pudimos cargar las paradas de hoy.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.marilin.textMuted),
                        ),
                      ),
                    )
                  : const SkeletonListPlaceholder(rows: 8)
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                    child: Text(
                      pending.isEmpty
                          ? 'No quedan paradas pendientes para ordenar.'
                          : 'Arrastrá cada parada desde la manija para '
                                'ponerlas en el orden de tu pila. '
                                'La hora es solo informativa.'
                                '${!hasClosed ? '' : '\n\nLas visitadas conservan su número; las pendientes usan los que quedan libres, en el orden que elijas.'}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: context.marilin.textMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: stops.length,
                      onReorder: _onReorder,
                      onReorderStart: (_) => HapticFeedback.selectionClick(),
                      proxyDecorator: LiftedDragProxy.decorate,
                      itemBuilder: (context, i) => ReorderStopTile(
                        key: ValueKey(stops[i].id),
                        stop: stops[i],
                        index: i,
                        number: _numberAt(stops, i),
                        fixed: !_isPending(stops[i]),
                      ),
                    ),
                  ),
                ],
              ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: FilledButton(
            onPressed: changed && !_saving ? _save : null,
            child: const Text('Guardar'),
          ),
        ),
      ),
    );
  }
}
