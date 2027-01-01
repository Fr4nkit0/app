import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';
import 'package:app/features/folders/presentation/widgets/folder_reorder_tile.dart';
import 'package:app/features/route/presentation/widgets/lifted_drag_proxy.dart';

/// Lets the driver drag the customers of [dayOfWeek]'s folder into their
/// order and save it (FT7 S5), like "Ordenar paradas" in Ruta. Works
/// offline: the order shows in Carpetas at once and is queued for the next
/// sync.
class FolderReorderScreen extends ConsumerStatefulWidget {
  const FolderReorderScreen({super.key, required this.dayOfWeek});

  /// 1 (Monday) to 6 (Saturday).
  final int dayOfWeek;

  @override
  ConsumerState<FolderReorderScreen> createState() =>
      _FolderReorderScreenState();
}

class _FolderReorderScreenState extends ConsumerState<FolderReorderScreen> {
  /// The day's customers in the order the driver is building; null until
  /// the folders first arrive.
  List<FolderCustomer>? _customers;
  List<int> _initialIds = const [];
  bool _saving = false;
  Object? _loadError;

  /// False while [initState] runs: the first value may arrive
  /// synchronously, before the first build, where [setState] is not needed.
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    // Snapshot the day once: a later download must not undo the order the
    // driver is dragging.
    ref.listenManual<AsyncValue<FolderSnapshot?>>(folderSnapshotProvider, (
      _,
      next,
    ) {
      if (_customers != null) return;
      next.when(
        data: (folders) {
          if (folders != null) _takeSnapshot(folders);
        },
        error: (error, _) => _update(() => _loadError = error),
        loading: () {},
      );
    }, fireImmediately: true);
    _initialized = true;
  }

  void _update(VoidCallback change) =>
      _initialized ? setState(change) : change();

  void _takeSnapshot(FolderSnapshot folders) {
    final customers = [...folders.customersOf(widget.dayOfWeek)];
    _update(() {
      _customers = customers;
      _initialIds = [for (final c in customers) c.serverCustomerId];
      _loadError = null;
    });
  }

  bool get _changed {
    final customers = _customers;
    if (customers == null) return false;
    for (var i = 0; i < customers.length; i++) {
      if (customers[i].serverCustomerId != _initialIds[i]) return true;
    }
    return false;
  }

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      // ReorderableListView reports the index before removing the item.
      final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
      final customers = _customers!;
      customers.insert(target, customers.removeAt(oldIndex));
    });
  }

  Future<void> _save() async {
    final customers = _customers;
    if (customers == null || _saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(reorderFolderDayUseCaseProvider)(widget.dayOfWeek, [
        for (final c in customers) c.serverCustomerId,
      ]);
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
        content: const Text('Los clientes quedan en el orden que tenían.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Seguir ordenando'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: context.marilin.vivid(MarilinColors.destructive),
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
    final customers = _customers;

    return PopScope(
      canPop: !changed || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Ordenar ${folderDayTitle(widget.dayOfWeek)}'),
        ),
        body: customers == null
            ? _loadError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No pudimos cargar la carpeta.',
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
                      customers.isEmpty
                          ? 'Esta carpeta no tiene clientes para ordenar.'
                          : 'Arrastrá cada cliente desde la manija para '
                                'ponerlos en el orden en que los visitás.',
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
                      itemCount: customers.length,
                      onReorder: _onReorder,
                      onReorderStart: (_) => HapticFeedback.selectionClick(),
                      proxyDecorator: LiftedDragProxy.decorate,
                      itemBuilder: (context, i) => FolderReorderTile(
                        key: ValueKey(customers[i].serverCustomerId),
                        customer: customers[i],
                        index: i,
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
