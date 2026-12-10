/// Runs async work one piece at a time, in the order it was asked for.
library;

class SerialQueue {
  Future<void> _last = Future.value();

  /// Runs [work] once everything queued before it has finished, whether that
  /// succeeded or failed.
  Future<T> run<T>(Future<T> Function() work) {
    final result = _last.then((_) => work());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
