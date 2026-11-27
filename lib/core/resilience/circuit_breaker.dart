/// Circuit breaker for third-party calls (F8).
///
/// SMS, payment and directions calls are the ones that fail slowly: a hung
/// gateway turns every tap into a 30-second spinner and the app looks broken.
/// After [failureThreshold] consecutive failures the breaker opens and calls
/// fail immediately for [resetTimeout]; then one trial request is allowed
/// (half-open). A success closes it, a failure opens it again.
///
/// Deliberately tiny: no timers, no background work. State is computed from the
/// clock on read, so the object can live for the whole process.
enum CircuitState { closed, open, halfOpen }

class CircuitOpenException implements Exception {
  const CircuitOpenException([this.name = 'circuit']);

  final String name;

  @override
  String toString() => 'CircuitOpenException($name)';
}

class CircuitBreaker {
  CircuitBreaker({
    this.name = 'circuit',
    this.failureThreshold = 5,
    this.resetTimeout = const Duration(seconds: 30),
    DateTime Function()? clock,
  })  : assert(failureThreshold > 0),
        _clock = clock ?? DateTime.now;

  final String name;
  final int failureThreshold;
  final Duration resetTimeout;
  final DateTime Function() _clock;

  int _failures = 0;
  DateTime? _openedAt;
  bool _trialInFlight = false;

  int get failures => _failures;

  CircuitState get state {
    final DateTime? openedAt = _openedAt;
    if (openedAt == null) return CircuitState.closed;
    if (_clock().difference(openedAt) >= resetTimeout) return CircuitState.halfOpen;
    return CircuitState.open;
  }

  Future<T> call<T>(Future<T> Function() action) async {
    final CircuitState current = state;
    if (current == CircuitState.open) {
      throw CircuitOpenException(name);
    }
    if (current == CircuitState.halfOpen) {
      if (_trialInFlight) throw CircuitOpenException(name);
      _trialInFlight = true;
    }

    try {
      final T result = await action();
      _failures = 0;
      _openedAt = null;
      _trialInFlight = false;
      return result;
    } catch (_) {
      _failures++;
      _trialInFlight = false;
      if (current == CircuitState.halfOpen || _failures >= failureThreshold) {
        _openedAt = _clock();
      }
      rethrow;
    }
  }

  /// Manual reset, e.g. when the user taps "إعادة المحاولة".
  void reset() {
    _failures = 0;
    _openedAt = null;
    _trialInFlight = false;
  }
}
