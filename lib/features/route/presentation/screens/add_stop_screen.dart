import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/presentation/widgets/route_visit_choice.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/presentation/widgets/folder_browser.dart';
import 'package:app/features/route/domain/usecases/visit_now.usecase.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/widgets/on_route_today_label.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';

/// "Sumar parada" (S4): the driver finds a customer in the Carpetas folders
/// (FT7 S4: same day selector, search, neighborhood filter and cards) and
/// visits it now, as the profile's "Visitar ahora" does (S3): its stop of
/// today when it has one, else a new stop on today's route.
class AddStopScreen extends ConsumerStatefulWidget {
  const AddStopScreen({super.key});

  @override
  ConsumerState<AddStopScreen> createState() => _AddStopScreenState();
}

class _AddStopScreenState extends ConsumerState<AddStopScreen> {
  /// A visit is being opened: further taps are ignored, so a double tap
  /// never adds the customer twice.
  bool _visiting = false;

  Future<void> _visit(FolderCustomer customer) async {
    if (_visiting) return;
    final localId = customer.localCustomerId;
    if (localId == null) {
      TopToast.showWarning(context, folderCustomerNotOnPhoneMessage);
      return;
    }
    _visiting = true;
    try {
      final result = await ref.read(visitNowUseCaseProvider).execute(localId);
      if (!mounted) return;
      switch (result) {
        case VisitNowExistingStop(:final stopId) ||
            VisitNowAddedStop(:final stopId):
          // Back from the visit goes to Ruta, not to the search.
          await Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => VisitScreen(stopId: stopId),
            ),
          );
          return;
        case VisitNowNoRouteToday():
          TopToast.showError(context, RouteVisitChoice.noRouteToday);
      }
    } catch (e) {
      if (!mounted) return;
      TopToast.showError(
        context,
        failureMessage(e, fallback: 'No se pudo sumar a la ruta. Reintentá.'),
      );
    }
    _visiting = false;
  }

  @override
  Widget build(BuildContext context) {
    final todayCustomerIds = {
      for (final stop in ref.watch(routeAllStopsProvider).value ?? const [])
        stop.customer.id,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Sumar parada')),
      body: SafeArea(
        top: false,
        child: FolderBrowser(
          onCustomerTap: _visit,
          markerOf: (customer) =>
              todayCustomerIds.contains(customer.localCustomerId)
              ? const OnRouteTodayLabel()
              : null,
        ),
      ),
    );
  }
}
