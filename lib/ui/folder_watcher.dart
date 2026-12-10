/// Noticing files change on disk: the header edited in another editor, fonts
/// added, or an agent drafting a card for review.
library;

import 'dart:async';
import 'dart:io';

import 'background.dart';

const watchDebounce = Duration(milliseconds: 150);

/// Calls [onChanged] once a burst of changes inside [directory] settles. An
/// atomic save replaces the file, so the folder is watched, not the file.
class FolderWatcher {
  FolderWatcher(this.directory, this.onChanged, {this.recursive = false}) {
    _debounce = Debouncer(watchDebounce, onChanged);
    if (!directory.existsSync()) directory.createSync(recursive: true);
    _subscription = directory
        .watch(recursive: recursive)
        .listen((_) => _debounce.start(), onError: (_) {});
  }

  final Directory directory;
  final void Function() onChanged;
  final bool recursive;
  late final Debouncer _debounce;
  late final StreamSubscription<FileSystemEvent> _subscription;

  Future<void> close() async {
    _debounce.stop();
    await _subscription.cancel();
  }
}
