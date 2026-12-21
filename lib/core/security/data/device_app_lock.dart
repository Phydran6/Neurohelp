import 'dart:convert';
import 'dart:isolate';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../../logging/app_logger.dart';
import '../app_lock.dart';
import '../pin_credential.dart';
import '../recovery_codes.dart';
import '../unlock_attempts.dart';

/// Die App-Sperre auf dem echten Gerät.
///
/// Die PIN liegt als Salt und Hash im sicheren Speicher des Geräts
/// (Android Keystore, iOS Keychain) – nie in der Datenbank, nie im
/// Klartext.
class DeviceAppLock implements AppLock {
  const DeviceAppLock({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
    LocalAuthentication? biometrics,
  }) : _storage = storage,
       _biometrics = biometrics;

  final FlutterSecureStorage _storage;
  final LocalAuthentication? _biometrics;

  static const String _key = 'pin_credential';
  static const String _recoveryKey = 'recovery_codes';
  static const String _attemptsKey = 'unlock_attempts';

  LocalAuthentication get _auth => _biometrics ?? LocalAuthentication();

  @override
  Future<bool> get isBiometricAvailable async {
    try {
      return await _auth.canCheckBiometrics && await _auth.isDeviceSupported();
    } on Exception {
      return false;
    }
  }

  @override
  Future<UnlockResult> unlockWithBiometrics() async {
    if (!await isBiometricAvailable) return UnlockResult.unavailable;

    try {
      // local_auth 3 nimmt die Optionen direkt entgegen; `stickyAuth` heißt
      // jetzt `persistAcrossBackgrounding`. Die Systemdialoge bei Fehlern
      // („keine Biometrie eingerichtet") gibt es dort nicht mehr – die
      // Anfrage kommt stattdessen mit einem Fehler zurück. Für uns ist das
      // der bessere Weg: Er führt still auf die PIN, statt den User in die
      // Systemeinstellungen zu schicken.
      final ok = await _auth.authenticate(
        localizedReason: 'Entsperre Neurohelp',
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
      return ok ? UnlockResult.success : UnlockResult.failed;
    } on Exception catch (error) {
      // Abbruch durch den User oder Biometrie gesperrt – beides ist kein
      // Fehler, sondern führt auf die PIN zurück.
      AppLogger.info('Biometrie nicht möglich: $error', scope: 'security');
      return UnlockResult.unavailable;
    }
  }

  @override
  Future<UnlockResult> unlockWithPin(String pin) async {
    final stored = await _read();
    if (stored == null) return UnlockResult.unavailable;

    // In einem eigenen Isolate: Die Ableitung ist absichtlich teuer. Im
    // Haupt-Isolate stünde dabei die ganze Oberfläche still.
    final fits = await Isolate.run(() => stored.matches(pin));
    return fits ? UnlockResult.success : UnlockResult.failed;
  }

  @override
  Future<void> setPin(String pin) async {
    // Ohne Leerzeichen am Rand – so prüft auch der Sperrbildschirm. Sonst
    // sperrte ein mitgetipptes Leerzeichen den User aus.
    final trimmed = pin.trim();
    final credential = await Isolate.run(() => PinCredential.fromPin(trimmed));
    await _storage.write(key: _key, value: jsonEncode(credential.toJson()));
  }

  @override
  Future<void> clearPin() async {
    await _storage.delete(key: _key);
    await _storage.delete(key: _attemptsKey);
  }

  @override
  Future<UnlockAttempts> readAttempts() async {
    try {
      final raw = await _storage.read(key: _attemptsKey);
      return raw == null
          ? UnlockAttempts.none
          : UnlockAttempts.fromJson(jsonDecode(raw));
    } on Exception catch (error, stackTrace) {
      AppLogger.error(
        'Fehlversuche nicht lesbar',
        scope: 'security',
        error: error,
        stackTrace: stackTrace,
      );
      return UnlockAttempts.none;
    }
  }

  @override
  Future<void> saveAttempts(UnlockAttempts attempts) async {
    try {
      await _storage.write(
        key: _attemptsKey,
        value: jsonEncode(attempts.toJson()),
      );
    } on Exception catch (error, stackTrace) {
      // Der Bildschirm zählt trotzdem weiter, nur eben bis zum Schließen.
      AppLogger.error(
        'Fehlversuche nicht gespeichert',
        scope: 'security',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Future<bool> get hasPin async => await _read() != null;

  @override
  Future<void> setRecoveryCodes(RecoveryCodes codes) =>
      _storage.write(key: _recoveryKey, value: jsonEncode(codes.toJson()));

  @override
  Future<int> get remainingRecoveryCodes async =>
      (await _readRecovery())?.remaining ?? 0;

  @override
  Future<UnlockResult> unlockWithRecoveryCode(String code) async {
    final stored = await _readRecovery();
    if (stored == null || stored.isEmpty) return UnlockResult.unavailable;

    final left = stored.consume(code);
    if (left == null) return UnlockResult.failed;

    // Verbraucht ist verbraucht: Erst schreiben, dann entsperren. Andersherum
    // bliebe der Code nach einem Absturz gültig.
    await setRecoveryCodes(left);
    return UnlockResult.success;
  }

  @override
  Future<void> clearRecoveryCodes() => _storage.delete(key: _recoveryKey);

  Future<RecoveryCodes?> _readRecovery() async {
    try {
      final raw = await _storage.read(key: _recoveryKey);
      if (raw == null) return null;
      return RecoveryCodes.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } on Object catch (error, stackTrace) {
      AppLogger.error(
        'Gespeicherte Wiederherstellungs-Codes sind unlesbar',
        scope: 'security',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<PinCredential?> _read() async {
    // `Object`: Der Schlüsselspeicher selbst kann streiken (Exception), und
    // ein Eintrag in falscher Form wirft einen TypeError. Beides darf den
    // Sperrbildschirm nicht wortlos stehen lassen.
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return null;
      return PinCredential.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } on Object catch (error, stackTrace) {
      AppLogger.error(
        'Gespeicherte PIN ist unlesbar',
        scope: 'security',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}

/// App-Sperre im Arbeitsspeicher – für Tests und den Fall, dass der User
/// keine Sperre eingerichtet hat.
class InMemoryAppLock implements AppLock {
  InMemoryAppLock({this.biometricAvailable = false});

  final bool biometricAvailable;
  PinCredential? _credential;
  RecoveryCodes? _recovery;
  UnlockAttempts _attempts = UnlockAttempts.none;

  @override
  Future<bool> get isBiometricAvailable async => biometricAvailable;

  @override
  Future<UnlockResult> unlockWithBiometrics() async =>
      biometricAvailable ? UnlockResult.success : UnlockResult.unavailable;

  @override
  Future<UnlockResult> unlockWithPin(String pin) async {
    final credential = _credential;
    if (credential == null) return UnlockResult.unavailable;
    return credential.matches(pin) ? UnlockResult.success : UnlockResult.failed;
  }

  @override
  Future<void> setPin(String pin) async {
    // Wenige Runden: Tests sollen nicht an der Schlüsselableitung hängen.
    _credential = PinCredential.fromPin(pin.trim(), iterations: 100);
  }

  @override
  Future<void> clearPin() async {
    _credential = null;
    _attempts = UnlockAttempts.none;
  }

  @override
  Future<UnlockAttempts> readAttempts() async => _attempts;

  @override
  Future<void> saveAttempts(UnlockAttempts attempts) async =>
      _attempts = attempts;

  @override
  Future<bool> get hasPin async => _credential != null;

  @override
  Future<void> setRecoveryCodes(RecoveryCodes codes) async => _recovery = codes;

  @override
  Future<int> get remainingRecoveryCodes async => _recovery?.remaining ?? 0;

  @override
  Future<UnlockResult> unlockWithRecoveryCode(String code) async {
    final stored = _recovery;
    if (stored == null || stored.isEmpty) return UnlockResult.unavailable;

    final left = stored.consume(code);
    if (left == null) return UnlockResult.failed;

    _recovery = left;
    return UnlockResult.success;
  }

  @override
  Future<void> clearRecoveryCodes() async => _recovery = null;
}
