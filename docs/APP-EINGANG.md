# App-Eingang: Aufgaben aus anderen Apps

Nur Android. Neurohelp kann Benachrichtigungen anderer Apps mitlesen und
daraus Aufgaben machen – pro App einstellbar.

## Pro App drei Stufen

Einstellungen → **Am Telefon** → **Aufgaben aus anderen Apps**:

| Stufe | Was passiert |
|---|---|
| **Aus** (Standard für jede App) | Nichts wird gespeichert |
| **Vorschlagen** | Die Meldung erscheint oben in „Aufgabe zerlegen" als Vorschlag. Antippen macht eine Aufgabe daraus, Wegwischen verwirft sie |
| **Immer als Aufgabe** | Jede Meldung wird beim nächsten Öffnen der Aufgaben still zur Aufgabe |

Damit wird z. B. jede Mail oder jede WhatsApp-Nachricht zur Aufgabe, ohne
dass man sie abtippen muss. Der volle Text landet als Notiz in der Historie
der Aufgabe.

## Wie die App mitliest

Android erlaubt das nur über einen **Benachrichtigungs-Zugriff**
(`NotificationListenerService`), den man in den Systemeinstellungen selbst
freigibt. Die App führt dorthin. Mitgelesen wird, was die andere App in ihre
Benachrichtigung schreibt – bei Messengern alle Nachrichten einer
Unterhaltung, bei Mail-Apps Betreff und Vorschau.

Nicht mitgelesen werden laufende Meldungen (Musik, Navigation, Downloads),
Anrufe, Wecker, Systemmeldungen und Sammelmeldungen („3 neue Nachrichten").

## Datenschutz

- **Alles bleibt auf dem Gerät.** Gesammelt wird in einer eigenen, kleinen
  Datenbank (`capture.db`) im App-Speicher. Nichts geht an einen Server,
  auch nicht an die KI
- **Nur Apps, die man selbst einschaltet.** Alle anderen Meldungen werden
  im selben Moment verworfen
- **Begrenzt:** höchstens 500 Einträge, Text auf 2000 Zeichen gekürzt,
  doppelte Meldungen zählen einmal
- **Weg ist weg:** Ausschalten löscht das Gesammelte. „Alles löschen" und
  „Konto löschen" räumen auch diese Datenbank leer
- Die App fragt nicht nach `QUERY_ALL_PACKAGES`. Die App-Liste kennt nur
  Apps mit Startsymbol

## Warum nicht auf iOS

iOS gibt Apps keinen Zugriff auf die Benachrichtigungen anderer Apps. Es gibt
dafür keine Berechtigung, die man erteilen könnte.
