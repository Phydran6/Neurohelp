/// Fehlversuche an der App-Sperre und die Pause, die daraus folgt.
///
/// Eine vierstellige PIN hat zehntausend Möglichkeiten. Der einzige Schutz
/// davor, sie durchzuprobieren, ist Zeit – und die darf sich nicht durch
/// Schließen und Neuöffnen der App zurücksetzen lassen. Deshalb liegt dieser
/// Stand im sicheren Speicher und nicht im Bildschirm.
///
/// Keine Strafe: Die ersten Fehlversuche kosten nichts, die Pause wächst nur
/// langsam und hört bei einer Viertelstunde auf. Ganz aussperren kann sich
/// niemand, und gelöscht wird auch nichts.
class UnlockAttempts {
  const UnlockAttempts({this.failures = 0, this.pausedAt, this.pause});

  static const UnlockAttempts none = UnlockAttempts();

  /// Nach so vielen Fehlversuchen kommt jeweils eine Pause.
  static const int attemptsBeforePause = 5;

  static const List<Duration> _pauses = [
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

  /// Fehlversuche seit dem letzten Entsperren.
  final int failures;

  /// Wann die laufende Pause begonnen hat, oder `null`.
  final DateTime? pausedAt;

  final Duration? pause;

  /// Der Stand nach einem weiteren Fehlversuch.
  UnlockAttempts afterFailure(DateTime now) {
    final count = failures + 1;
    if (count % attemptsBeforePause != 0) {
      return UnlockAttempts(failures: count);
    }

    final step = count ~/ attemptsBeforePause - 1;
    return UnlockAttempts(
      failures: count,
      pausedAt: now,
      pause: _pauses[step < _pauses.length ? step : _pauses.length - 1],
    );
  }

  /// Wie lange noch gewartet werden muss. [Duration.zero] heißt: gar nicht.
  Duration remaining(DateTime now) {
    final since = pausedAt;
    final length = pause;
    if (since == null || length == null) return Duration.zero;

    final passed = now.difference(since);
    // Uhr zurückgestellt: Die Pause gilt weiter, wird dadurch aber nie
    // länger als vorgesehen – [clampedTo] setzt den Beginn neu.
    if (passed.isNegative) return length;
    return passed >= length ? Duration.zero : length - passed;
  }

  /// Zieht den Beginn der Pause nach, wenn er in der Zukunft liegt.
  ///
  /// Sonst stünde der User nach einer korrigierten Uhr womöglich Tage vor
  /// einer Pause von einer halben Minute.
  UnlockAttempts clampedTo(DateTime now) {
    final since = pausedAt;
    if (since == null || !since.isAfter(now)) return this;
    return UnlockAttempts(failures: failures, pausedAt: now, pause: pause);
  }

  Map<String, Object?> toJson() => {
    'failures': failures,
    'paused_at': pausedAt?.millisecondsSinceEpoch,
    'pause_ms': pause?.inMilliseconds,
  };

  static UnlockAttempts fromJson(Object? json) {
    if (json is! Map) return none;
    final failures = json['failures'];
    final pausedAt = json['paused_at'];
    final pause = json['pause_ms'];

    return UnlockAttempts(
      failures: failures is int && failures > 0 ? failures : 0,
      pausedAt: pausedAt is int
          ? DateTime.fromMillisecondsSinceEpoch(pausedAt)
          : null,
      pause: pause is int ? Duration(milliseconds: pause) : null,
    );
  }
}
