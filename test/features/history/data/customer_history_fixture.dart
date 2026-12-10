import 'package:drift/drift.dart' show Value;

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/remote/customer_history_remote.dart';

/// Server id of the customer `cus-1` whose history the fixture is.
const historyCustomerServerId = 10;

/// Local time of a server instant.
DateTime local(String iso) => DateTime.parse(iso).toLocal();

/// A page of the history contract (S3, L5) with a record of every list: a
/// visit with its sales (one cancelled), payment, container movements
/// (with the reversal of the cancelled sale's delivery) and balance
/// correction, an off-route rental delivery, and two visits that tie at
/// the page's edge, the instant [historyPageFixture]'s next_before names.
Map<String, dynamic> historyPageFixture({
  String? nextBefore = '2026-11-10T09:00:00Z',
}) => {
  'data': {
    'visits': [
      {
        'id': 501,
        'client_uuid': 'visit-uuid-501',
        'customer_id': historyCustomerServerId,
        'route_stop_id': 900,
        'outcome_id': 1,
        'arrived_at': '2026-11-20T12:00:00Z',
        'notes': 'Dejó en portería',
      },
      {
        'id': 503,
        'client_uuid': null,
        'customer_id': historyCustomerServerId,
        'route_stop_id': 902,
        'outcome_id': 2,
        'arrived_at': '2026-11-10T09:00:00Z',
        'notes': null,
      },
      {
        'id': 502,
        'client_uuid': null,
        'customer_id': historyCustomerServerId,
        'route_stop_id': 901,
        'outcome_id': 2,
        'arrived_at': '2026-11-10T09:00:00Z',
        'notes': null,
      },
    ],
    'sales': [
      {
        'id': 602,
        'client_uuid': 'sale-uuid-602',
        'customer_id': historyCustomerServerId,
        'visit_id': 501,
        'date': '2026-11-20T12:10:00Z',
        'total': '5200.00',
        'is_credit_sale': false,
        'status': 'cancelled',
        'cancelled_at': '2026-11-20T12:30:00Z',
        'cancellation_reason': 'Error de carga',
        'details': [
          {'id': 2, 'product_id': 77, 'quantity': 1, 'unit_price': '5200.00'},
        ],
      },
      {
        'id': 601,
        'client_uuid': 'sale-uuid-601',
        'customer_id': historyCustomerServerId,
        'visit_id': 501,
        'date': '2026-11-20T12:05:00Z',
        'total': '10400.00',
        'is_credit_sale': false,
        'status': 'confirmed',
        'details': [
          {
            'id': 1,
            'product_id': 77,
            'quantity': '2.000',
            'unit_price': '5200.00',
          },
        ],
      },
    ],
    'rental_deliveries': [
      {
        'id': 901,
        'client_uuid': 'delivery-uuid-901',
        'customer_id': historyCustomerServerId,
        'visit_id': null,
        'date': '2026-11-18T15:00:00Z',
        'notes': null,
        'cancelled_at': null,
        'details': [
          {'product_id': 77, 'quantity': 3},
        ],
      },
    ],
    'payments': [
      {
        'id': 701,
        'client_uuid': 'payment-uuid-701',
        'customer_id': historyCustomerServerId,
        'visit_id': 501,
        'sale_id': 601,
        'payment_method_id': 2,
        'amount': '10400.00',
        'paid_at': '2026-11-20T12:06:00Z',
        'transfer_date': '2026-11-19',
        'status': 'confirmed',
      },
    ],
    'container_movements': [
      {
        'id': 805,
        'client_uuid': null,
        'customer_id': historyCustomerServerId,
        'visit_id': 501,
        'sale_id': 602,
        'container_type_id': 1,
        'movement_type': 'DELIVERED',
        'quantity': 1,
        'reverses_movement_id': 804,
        'created_at': '2026-11-20T12:30:00Z',
      },
      {
        'id': 804,
        'client_uuid': 'movement-uuid-804',
        'customer_id': historyCustomerServerId,
        'visit_id': 501,
        'sale_id': 602,
        'container_type_id': 1,
        'movement_type': 'DELIVERED',
        'quantity': 1,
        'reverses_movement_id': null,
        'created_at': '2026-11-20T12:10:00Z',
      },
      {
        'id': 802,
        'client_uuid': 'movement-uuid-802',
        'customer_id': historyCustomerServerId,
        'visit_id': 501,
        'sale_id': 601,
        'container_type_id': 1,
        'movement_type': 'RETURNED',
        'quantity': 3,
        'reverses_movement_id': null,
        'created_at': '2026-11-20T12:05:30Z',
      },
      {
        'id': 801,
        'client_uuid': 'movement-uuid-801',
        'customer_id': historyCustomerServerId,
        'visit_id': 501,
        'sale_id': 601,
        'container_type_id': 1,
        'movement_type': 'DELIVERED',
        'quantity': 2,
        'reverses_movement_id': null,
        'created_at': '2026-11-20T12:05:00Z',
      },
    ],
    'balance_corrections': [
      {
        'id': 1001,
        'client_uuid': 'correction-uuid-1001',
        'customer_id': historyCustomerServerId,
        'visit_id': 501,
        'target': 'containers',
        'container_type_id': 1,
        'product_id': null,
        'counted': '5',
        'seen_balance': '3',
        'previous_balance': '3',
        'difference': '2.00',
        'reason': 'Conteo en el depósito',
        'corrected_at': '2026-11-20T12:15:00Z',
        'container_movement_id': null,
        'customer_account_entry_id': null,
        'product_credit_movement_id': null,
        'created_by': 4,
        'needs_review': false,
        'review_reasons': <String>[],
        'created_at': '2026-11-20T12:15:00Z',
        'updated_at': '2026-11-20T12:15:00Z',
      },
    ],
  },
  'meta': {'next_before': nextBefore},
  'message': null,
};

/// An empty page: the server has nothing (more) for the customer.
Map<String, dynamic> emptyHistoryPage() => {
  'data': {
    'visits': <Object>[],
    'sales': <Object>[],
    'rental_deliveries': <Object>[],
    'payments': <Object>[],
    'container_movements': <Object>[],
    'balance_corrections': <Object>[],
  },
  'meta': {'next_before': null},
  'message': null,
};

CustomerHistoryPage parsedFixture({
  String? nextBefore = '2026-11-10T09:00:00Z',
}) => CustomerHistoryPage.fromJson(historyPageFixture(nextBefore: nextBefore));

/// The customer `cus-1` (server id 10) and the catalogs the fixture
/// references: product 77, container type 1, outcomes 1 and 2, payment
/// methods 1 (cash) and 2 (transfer).
Future<void> seedHistoryCatalogs(AppDatabase db) async {
  await db
      .into(db.customerTable)
      .insert(
        CustomerTableCompanion.insert(
          customerId: const Value('cus-1'),
          name: 'Sanatorio',
          serverId: const Value(historyCustomerServerId),
        ),
      );
  await db
      .into(db.productTable)
      .insert(
        ProductTableCompanion.insert(
          productId: const Value('p-1'),
          name: 'Agua 20L',
          price: 5200,
          serverId: const Value(77),
        ),
      );
  await db
      .into(db.containerTypeTable)
      .insert(
        ContainerTypeTableCompanion.insert(
          id: const Value(1),
          code: 'B20',
          description: const Value('Bidón 20L'),
        ),
      );
  for (final (id, code, name) in [
    (1, 'delivered', 'Entregado'),
    (2, 'absent', 'Ausente'),
  ]) {
    await db
        .into(db.visitOutcomeTable)
        .insert(
          VisitOutcomeTableCompanion.insert(
            id: Value(id),
            code: Value(code),
            name: name,
          ),
        );
  }
  for (final (id, code, name) in [
    (1, 'CASH', 'Efectivo'),
    (2, 'TRANSFER', 'Transferencia'),
  ]) {
    await db
        .into(db.paymentMethodTable)
        .insert(
          PaymentMethodTableCompanion.insert(
            id: Value(id),
            code: code,
            name: name,
          ),
        );
  }
}
