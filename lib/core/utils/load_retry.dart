import 'dart:async';
import 'dart:math' as math;

/// Tries a failed page load again by itself: after 3, 6, 12 and 24 seconds,
/// then every 30 seconds, until it works or the page closes.
///
/// Why: the home pages loaded communities and media once. When that one try
/// failed (the app opened while the phone was asleep or offline, or one
/// request timed out) the lists stayed empty — "NO COMMUNITIES YET" — until
/// the app was restarted, although the server had them all along.
///
/// Use: call [failed] with the reload when a load fails, [succeeded] when it
/// works, and [dispose] in the page's dispose.
class LoadRetry {
  LoadRetry({this.delays = defaultDelays});

  static const defaultDelays = [
    Duration(seconds: 3),
    Duration(seconds: 6),
    Duration(seconds: 12),
    Duration(seconds: 24),
    Duration(seconds: 30),
  ];

  /// Wait before each try; the last one repeats.
  final List<Duration> delays;

  Timer? _timer;
  int _attempt = 0;
  bool _disposed = false;

  /// Whether a retry is waiting to run.
  bool get pending => _timer?.isActive ?? false;

  /// The load failed: run [retry] after the next wait (one retry at a time).
  void failed(void Function() retry) {
    if (_disposed || pending) return;
    final wait = delays[math.min(_attempt, delays.length - 1)];
    _attempt++;
    _timer = Timer(wait, () {
      _timer = null;
      if (!_disposed) retry();
    });
  }

  /// The load worked: stop retrying and start from the short wait next time.
  void succeeded() {
    _attempt = 0;
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
