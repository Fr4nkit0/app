import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/product_credits.dart';
import 'pull_applier.dart';

/// Units in favor: the server balance replaces the local one, minus the
/// prepaid units the server has not received yet ([ProductCredits]).
class ProductCreditApplier implements PullApplier {
  ProductCreditApplier(AppDatabase db) : _credits = ProductCredits(db);

  final ProductCredits _credits;

  @override
  Future<void> applyChanges(
    Map<String, List<Json>> rows,
    PullContext context,
  ) async {
    for (final c in rows['customer_product_credits'] ?? const <Json>[]) {
      final customerId = await context.ids.customer(c['customer_id'] as int?);
      if (customerId == null) continue;
      await _store(customerId, c, context);
    }
  }

  /// Replaces the units of [customerId], stored locally, with the ones the
  /// bootstrap nests in the customer; a product it does not list has none.
  /// Absent ([credits] null, an older server) changes nothing.
  Future<void> replaceForCustomer(
    String customerId,
    List<Json>? credits,
    PullContext context,
  ) async {
    if (credits == null) return;
    final kept = <String>{};
    for (final c in credits) {
      final productId = await _store(customerId, c, context);
      if (productId != null) kept.add(productId);
    }
    await _credits.dropOthers(customerId, kept);
  }

  Future<String?> _store(
    String customerId,
    Json c,
    PullContext context,
  ) async {
    final productId = await context.ids.product(c['product_id'] as int?);
    if (productId == null) return null;
    await _credits.reconcile(
      customerId,
      productId,
      toDouble(c['balance']).round(),
      serverId: c['id'] as int?,
      lastMovementId: c['last_movement_id'] as int?,
    );
    return productId;
  }
}
