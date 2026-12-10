import 'dart:async';

import 'package:app/features/history/data/remote/customer_history_remote.dart';

/// The server history in memory: each request takes the next answer (a
/// page body, a failure or a [Completer] to answer later) and is recorded.
class FakeCustomerHistoryRemote implements CustomerHistoryRemote {
  FakeCustomerHistoryRemote([Iterable<Object> answers = const []])
    : _answers = [...answers],
      _whenNoneLeft = null;

  /// A server that has no history for any customer.
  FakeCustomerHistoryRemote.alwaysEmpty()
    : _answers = [],
      _whenNoneLeft = _emptyPage;

  final List<Object> _answers;
  final Map<String, dynamic>? _whenNoneLeft;

  static const _emptyPage = <String, dynamic>{
    'data': <String, dynamic>{},
    'meta': {'next_before': null},
    'message': null,
  };

  /// The (server customer id, before) of each request, in order.
  final requests = <(int, String?)>[];

  void answer(Object next) => _answers.add(next);

  @override
  Future<CustomerHistoryPage> fetchPage(
    int serverCustomerId, {
    String? before,
  }) async {
    requests.add((serverCustomerId, before));
    if (_answers.isEmpty && _whenNoneLeft == null) {
      throw StateError('No answer left for $before');
    }
    final next = _answers.isEmpty ? _whenNoneLeft! : _answers.removeAt(0);
    final body = switch (next) {
      final Completer<Map<String, dynamic>> later => await later.future,
      final Map<String, dynamic> body => body,
      final Object failure => throw failure,
    };
    return CustomerHistoryPage.fromJson(body);
  }
}
