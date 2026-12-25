import 'dart:async';

import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/domain/models/folder.dart';

/// A [FoldersRemote] that answers from memory and counts the downloads.
class FakeFoldersRemote implements FoldersRemote {
  FakeFoldersRemote(this._answer);

  /// Answers [body] (a GET /sync/folders response) to every download.
  factory FakeFoldersRemote.answering(Map<String, dynamic> body) =>
      FakeFoldersRemote(() async => parseFolders(body));

  /// Fails every download with [error].
  factory FakeFoldersRemote.failing(Object error) =>
      FakeFoldersRemote(() async => throw error);

  /// Never answers: the download stays running.
  factory FakeFoldersRemote.pending() =>
      FakeFoldersRemote(() => Completer<List<FolderDay>>().future);

  Future<List<FolderDay>> Function() _answer;
  int calls = 0;

  /// Changes what the next downloads answer.
  void answer(Future<List<FolderDay>> Function() next) => _answer = next;

  @override
  Future<List<FolderDay>> fetch() {
    calls++;
    return _answer();
  }
}
