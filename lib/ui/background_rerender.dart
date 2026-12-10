/// Re-rendering stale cards in the background, after the header or fonts
/// change, with progress for the status bar.
library;

import 'package:flutter/foundation.dart';

import '../core/rerender.dart';
import 'background.dart';

class BackgroundRerender extends ChangeNotifier {
  BackgroundRerender(this.rerenderer) {
    _task = Coalescer<RerenderReport?>(_job, onDone: _finished, onError: (_) => _finished(null));
  }

  final Rerenderer rerenderer;
  late final Coalescer<RerenderReport?> _task;
  bool _cancelled = false;

  int done = 0;
  int total = 0;

  /// Cards the last full run could not re-render.
  int failed = 0;

  /// Starts over: stops a run in progress at its next chunk, then looks for
  /// stale cards again.
  void request() {
    _cancelled = true;
    _task.request();
  }

  /// Stops at the next chunk, for closing the app.
  void cancel() => _cancelled = true;

  Future<RerenderReport?> _job() async {
    _cancelled = false;
    final stale = (await rerenderer.staleness()).staleNoteIds;
    if (stale.isEmpty) return null;
    return rerenderer.run(
      stale,
      apply: true,
      onProgress: (progress) {
        if (_task.isClosed) return;
        done = progress.done;
        total = progress.total;
        notifyListeners();
      },
      isCancelled: () => _cancelled,
    );
  }

  void _finished(RerenderReport? report) {
    done = total = 0;
    if (report == null) {
      failed = 0;
    } else if (!report.cancelled) {
      failed = report.failures.length;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    cancel();
    _task.close();
    super.dispose();
  }
}
