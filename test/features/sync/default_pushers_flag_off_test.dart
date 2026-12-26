import 'package:app/core/services/database.helper.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('with the round-2 flags off the push order is the one before them '
      '(#15, #16, #7)', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(
      SyncEngine.defaultPushers(
        db,
        rentalDeliveries: true,
      ).map((p) => p.wireKey),
      [
        'customers',
        'customer_addresses',
        'customer_preferences',
        'customer_agreements',
        'route_stops',
        'scheduled_visits',
        'route_stop_orders',
        'folder_orders',
        'visits',
        'customer_rental_starts',
        'customer_rental_quantity_changes',
        'sales',
        'rental_deliveries',
        'container_movements',
        'payments',
        'sale_cancellations',
        'payment_cancellations',
        'rental_delivery_cancellations',
        'balance_corrections',
        'customer_rental_endings',
        'customer_rental_schedules',
      ],
    );
  });
}
