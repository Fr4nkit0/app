import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/models/history_entry.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/history/domain/models/history_filter.dart';

/// A customer's records from memory, newest first, as the history merges
/// local and downloaded records, remembering each window asked for.
class MemoryCustomerRecords implements HistoryRepository {
  MemoryCustomerRecords(List<CustomerRecord> records)
    : records = [...records]..sort((a, b) => b.date.compareTo(a.date));

  final List<CustomerRecord> records;
  final limits = <int?>[];

  @override
  Stream<List<CustomerRecord>> watchCustomerRecords(
    String customerId, {
    int? limit,
  }) {
    limits.add(limit);
    return Stream.value(limit == null ? records : records.take(limit).toList());
  }

  @override
  Stream<List<HistoryEntry>> watchHistory({
    HistoryFilter filter = const HistoryFilter(),
    int? limit,
  }) => throw UnimplementedError();

  @override
  Stream<Map<HistoryEntryType, int>> watchCountsByType({
    required DateTime Function() since,
  }) => throw UnimplementedError();
}
