/// Was gerade mit einem angestoßenen Update passiert.
enum InstallState { idle, downloading, installing, confirm, done, failed }

/// Der Stand der Installation, gemeldet von Android.
class InstallStatus {
  const InstallStatus(
    this.state, {
    this.received = 0,
    this.total = 0,
    this.waiting = false,
    this.message,
  });

  factory InstallStatus.fromMap(Map<Object?, Object?> map) {
    final received = map['received'];
    final total = map['total'];
    final message = map['message'];
    return InstallStatus(
      InstallState.values.firstWhere(
        (state) => state.name == map['state'],
        orElse: () => InstallState.idle,
      ),
      received: received is int ? received : 0,
      total: total is int ? total : 0,
      waiting: map['waiting'] == true,
      message: message is String ? message : null,
    );
  }

  static const InstallStatus idle = InstallStatus(InstallState.idle);

  final InstallState state;
  final int received;
  final int total;

  /// Der Download wartet auf Netz. Android setzt ihn selbst fort.
  final bool waiting;

  /// Bei [InstallState.failed]: was los war, für den User.
  final String? message;

  /// 0 bis 1, oder `null`, wenn die Größe nicht bekannt ist.
  double? get progress =>
      total > 0 ? (received / total).clamp(0, 1).toDouble() : null;

  /// Läuft etwas, das ein zweiter Start nicht stören darf?
  ///
  /// Die Rückfrage von Android zählt nicht dazu: Geht sie verloren (App
  /// geschlossen, Benachrichtigung weggewischt), muss ein neuer Versuch
  /// möglich sein.
  bool get isBusy =>
      state == InstallState.downloading || state == InstallState.installing;

  /// Ob sich am Stand noch etwas ändern kann.
  bool get isActive => isBusy || state == InstallState.confirm;
}
