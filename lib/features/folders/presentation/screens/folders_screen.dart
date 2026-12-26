import 'package:flutter/material.dart';

import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/presentation/screens/create_customer_screens.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/customers/presentation/widgets/new_customer_button.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/presentation/screens/folder_reorder_screen.dart';
import 'package:app/features/folders/presentation/widgets/folder_browser.dart';
import 'package:app/features/folders/presentation/widgets/folder_header.dart';
import 'package:app/features/sync/presentation/widgets/sync_status_button_container.dart';

/// The Carpetas tab (S6): the driver's weekly folders, a weekday at a time,
/// in the server's route order. Shows the cached snapshot and downloads a
/// new one on open and on pull to refresh. Tapping a customer opens its
/// profile; "Ordenar" lets the driver reorder the shown day (FT7 S5), which
/// "Sumar parada" does not offer.
class FoldersScreen extends StatelessWidget {
  const FoldersScreen({super.key});

  void _openCustomer(BuildContext context, FolderCustomer customer) {
    final localId = customer.localCustomerId;
    if (localId == null) {
      TopToast.showWarning(context, folderCustomerNotOnPhoneMessage);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CustomerProfileScreen(customerId: localId),
      ),
    );
  }

  void _openReorder(BuildContext context, int dayOfWeek) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FolderReorderScreen(dayOfWeek: dayOfWeek),
        ),
      );

  void _openNewCustomer(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const CreateCustomerScreen()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FolderBrowser(
          // Like Ruta's (S14); the filter bar is the only search (L22).
          header: (context, day, count) => FolderHeader(
            syncControl: const SyncStatusButtonContainer(),
            dayOfWeek: day,
            count: count,
            onReorder: day == null ? null : () => _openReorder(context, day),
          ),
          onCustomerTap: (customer) => _openCustomer(context, customer),
        ),
      ),
      floatingActionButton: NewCustomerButton(
        onTap: () => _openNewCustomer(context),
      ),
    );
  }
}
