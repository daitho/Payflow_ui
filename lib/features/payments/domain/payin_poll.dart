import 'dart:async';

/// One bounded sequence per screen. Covering a route pauses its budget.
class PayinPoll {
  Timer? _timer;
  Future<void> Function()? _next;
  int _remaining = 12;
  bool _visible = true;

  void setVisible(bool value) {
    if (_visible == value) return;
    _visible = value;
    _timer?.cancel();
    _arm();
  }

  void cancel({bool reset = false}) {
    _timer?.cancel();
    _next = null;
    if (reset) _remaining = 12;
  }

  void schedule(Future<void> Function() next) {
    cancel();
    _next = next;
    _arm();
  }

  void _arm() {
    final next = _next;
    if (!_visible || next == null || _remaining <= 0) return;
    _timer = Timer(const Duration(seconds: 5), () {
      _next = null;
      _remaining--;
      unawaited(next());
    });
  }
}
