/// Running work later or one at a time: a debounce timer, and a task that
/// runs again with fresh inputs instead of piling up.
library;

import 'dart:async';

/// Runs [action] once [delay] has passed without another [start].
class Debouncer {
  Debouncer(this.delay, this.action);

  final Duration delay;
  final void Function() action;
  Timer? _timer;

  bool get isActive => _timer?.isActive ?? false;

  void start([Duration? delayOverride]) {
    _timer?.cancel();
    _timer = Timer(delayOverride ?? delay, action);
  }

  void stop() => _timer?.cancel();

  /// Runs the action now if it was waiting.
  void flush() {
    if (!isActive) return;
    stop();
    action();
  }
}

/// A task such as rendering the card being typed: at most one run at a time,
/// and a request made during a run starts one more run afterwards, whose
/// result is the one reported. Runs in between are dropped, since their
/// inputs are already out of date. Once closed, it reports nothing, so a run
/// that ends after its owner is gone does not reach it.
class Coalescer<T> {
  Coalescer(this.job, {required this.onDone, required this.onError});

  /// Called afresh for each run, so it reads the inputs as they are then.
  final Future<T> Function() job;
  final void Function(T result) onDone;
  final void Function(Object error) onError;

  bool _running = false;
  bool _again = false;
  bool _closed = false;

  bool get isRunning => _running;

  bool get isClosed => _closed;

  void request() {
    if (_closed) return;
    if (_running) {
      _again = true;
      return;
    }
    _run();
  }

  Future<void> _run() async {
    _running = true;
    T? result;
    Object? failure;
    try {
      result = await job();
    } catch (error) {
      failure = error;
    }
    _running = false;
    if (_closed) return;
    if (_again) {
      _again = false;
      unawaited(_run());
    } else if (failure != null) {
      onError(failure);
    } else {
      onDone(result as T);
    }
  }

  void close() => _closed = true;
}
