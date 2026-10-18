import 'dart:async';

/// Tracks the currently authoritative read independently from older Futures.
/// Account boundaries can invalidate an in-flight read and release its waiters
/// without waiting for the underlying IO to finish.
final class LatestReadGate {
  int _version = 0;
  Completer<void>? _pending;
  bool _disposed = false;

  bool get isDisposed => _disposed;
  int get version => _version;

  int begin() {
    assert(!_disposed);
    _pending?.complete();
    _pending = Completer<void>();
    return ++_version;
  }

  bool isCurrent(int version) => !_disposed && version == _version;

  void finish(int version) {
    if (!isCurrent(version)) return;
    final pending = _pending;
    _pending = null;
    pending?.complete();
  }

  void invalidate() {
    _version++;
    final pending = _pending;
    _pending = null;
    pending?.complete();
  }

  Future<void> get settled async {
    while (_pending != null) {
      await _pending!.future;
    }
  }

  void dispose() {
    _disposed = true;
    invalidate();
  }
}
