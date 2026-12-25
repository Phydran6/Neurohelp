/// Liest einen Enum-Wert aus seinem gespeicherten Namen.
///
/// Unbekanntes wird zu [fallback] statt zu einem Absturz. Das ist kein
/// theoretischer Fall: Eine Sicherung aus einer neueren App darf Werte
/// enthalten, die diese Version noch nicht kennt (docs/BACKUP.md). Ohne den
/// Ersatzwert ließe eine einzige solche Zeile jede Liste scheitern, in der
/// sie vorkommt – und damit den ganzen Ablauf, dauerhaft.
T enumByName<T extends Enum>(
  List<T> values,
  Object? name, {
  required T fallback,
}) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}
