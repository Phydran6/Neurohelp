# Datenschutzkonzept Neurohelp – Entwurf

**Stand:** 26. Dezember 2026, App-Version 0.8.1
**Status:** Entwurf, nicht rechtlich geprüft. Grundlage ist der Code, nicht die bisherige Doku.
**Öffentlich lesbar.** Privatanschrift, Verträge und Zugangsdaten gehören nicht hier hinein. Für Nutzer gilt die [Datenschutzerklärung](DATENSCHUTZ.md), die nächsten Schritte stehen in [OFFENE-PUNKTE.md](OFFENE-PUNKTE.md).

---

## 1. Kurzfassung

Neurohelp speichert Aufgaben, Nachrichten, Anrufe und Termine nur auf dem Gerät. Das ist der stärkste Schutz, den die App hat, und er ist technisch umgesetzt: Auf dem Server gibt es dafür keine Tabellen.

Das eigentliche Risiko ist die **KI**. Wer sie einschaltet, schickt Texte ins Netz, und in dieser App handeln sie oft von Ärzten, Kassen und Diagnosen. Das sind Gesundheitsdaten. Für sie gelten strengere Regeln (Art. 9 DSGVO), und dafür reicht die heutige Zustimmung beim ersten Start wahrscheinlich nicht.

## 2. Was zu tun ist

### Vor einem größeren Nutzerkreis

| # | Lücke | Beleg | Lösung | Wer |
|:--|:--|:--|:--|:--|
| 1 | **Zustimmung zur KI ist zu ungenau.** Sie nennt weder Gesundheitsdaten noch Anbieter noch USA. Der Zeitpunkt wird nicht festgehalten | `onboarding_page.dart`, Schritt `aiChoice` | Text ergänzen, Zustimmung mit Datum und Textfassung auf dem Gerät speichern, Bestandsnutzer einmal neu fragen | Entwicklung |
| 2 | ✅ **Erledigt in 0.8.1:** Mit eigenem KI-Zugang geht der Text nur noch dorthin | `layered_ai_client.dart` | Rest: Ist der gespeicherte Zugang beim Start nicht lesbar, antwortet noch die KI der App | Entwicklung |
| 3 | **Kontakt des Verantwortlichen fehlt.** Genannt sind ein Name und öffentliche GitHub-Issues. Niemand sollte eine Datenschutzanfrage öffentlich stellen müssen | `DATENSCHUTZ.md` | Postanschrift und E-Mail eintragen | Betreiber |
| 4 | **Verträge mit Dienstleistern** sind nirgends belegt | – | Auftragsverarbeitung mit Supabase, Strato und dem KI-Anbieter prüfen und ablegen, siehe Abschnitt 5 | Betreiber |
| 5 | **Altersangaben widersprechen sich.** Erklärung: Erwachsene und Jugendliche, keine Kinder unter 13. Play-Checkliste: 18+. In Deutschland können Jugendliche bei Online-Diensten erst ab 16 selbst einwilligen (Art. 8 DSGVO) | `DATENSCHUTZ.md`, `RELEASE-CHECKLISTE.md` | Eine Grenze festlegen. Empfehlung: 18+, überall gleich | Betreiber |
| 6 | **Datenschutz-Folgenabschätzung** fehlt | – | Vorprüfung in Abschnitt 8 fachlich bestätigen lassen und ausarbeiten | Betreiber mit Beratung |

### Danach

| # | Lücke | Lösung |
|:--|:--|:--|
| 7 | Strato (Mailversand), Serverprotokolle mit IP-Adressen und der Serverstandort fehlen in der Erklärung | Ergänzen, sobald der Standort feststeht |
| 8 | Die Sicherungsdatei ist unverschlüsselt und geht automatisch in die Google- bzw. iCloud-Sicherung | Auf Android 12+ in `data_extraction_rules.xml` verlangen, dass die Cloud-Sicherung verschlüsselt ist (`disableIfNoEncryptionCapabilities`). Folge: Ohne Displaysperre keine Cloud-Sicherung |
| 9 | App-Store-Formular: KI-Text „nicht mit Identität verknüpft". Die Anfrage kommt aber mit Anmeldung beim Server an | Einordnung prüfen. Der Text selbst wird nicht gespeichert |
| 10 | `KONTO-LOESCHEN.md` verspricht „sofort und vollständig". Serverprotokolle bei Supabase können länger bestehen | Fristen bei Supabase klären, Aussage anpassen |
| 11 | Gemeinsamer OpenRouter-Schlüssel ist vorbereitet. **In der APK von 0.7.0 ist keiner enthalten.** Mit ihm gingen Texte in unserem Namen an kostenlose Modelle, die damit oft trainieren dürfen | Nicht einschalten. Falls doch: nur mit Anbietern ohne Training (`data_collection: deny`) und neuer Zustimmung |

## 3. Verzeichnis der Verarbeitungen (Art. 30 DSGVO)

**Verantwortlicher:** Philipp Fischer · Anschrift: *offen* · E-Mail: *offen, in der App steht bereits eine Support-Adresse*

| | Konto | Mails | KI über unseren Server | Kostenbremse |
|:--|:--|:--|:--|:--|
| **Zweck** | Anmelden, Gerätewechsel | Bestätigung, neues Passwort, Löschung | Texte formulieren, Aufgaben zerlegen | Schutz vor Missbrauch |
| **Daten** | E-Mail, Passwort als Hash, Benutzername, Zeitpunkte, Zwei-Faktor-Angaben | E-Mail, Einmal-Code | Eingegebener Text, Art der Aufgabe, Tonfall | Konto-Kennung, Anzahl je Stunde und Tag |
| **Gesundheitsdaten** | nein | nein | **möglich und wahrscheinlich** | nein |
| **Grundlage (Vorschlag)** | Art. 6 (1) b | Art. 6 (1) b | Art. 6 (1) a **und** Art. 9 (2) a | Art. 6 (1) f |
| **Empfänger** | Supabase | Supabase, Strato | Supabase, dann Anthropic **oder** OpenAI | Supabase |
| **Löschung** | mit dem Konto | *Postfach und Protokolle: offen* | bei uns keine Speicherung, beim Anbieter siehe Abschnitt 5 | mit dem Konto |

Dazu kommen die **Update-Abfrage** bei GitHub oder Apple (nur IP-Adresse, Art. 6 (1) f) und **Support-Anfragen** per Mail (Löschfrist festlegen, Vorschlag: 12 Monate nach Abschluss).

## 4. Was nur auf dem Gerät liegt

| Daten | Schutz | Verlassen das Gerät |
|:--|:--|:--|
| Aufgaben, Nachrichten, Anrufe, Termine, Historie | privater App-Speicher, App-Sperre | nur über die Sicherungsdatei |
| PIN, KI-Schlüssel | Android Keystore, iOS-Schlüsselbund | nie an uns. Der KI-Schlüssel geht nur an den gewählten Anbieter |
| Benachrichtigungen anderer Apps (Android, freiwillig) | nur ausgewählte Apps, Ausschalten löscht | nie von selbst |
| Fehlerprotokoll (Android) | Fehlertexte aus Dart werden gefiltert, höchstens etwa 512 KB | nur, wenn der Nutzer es teilt |

Die Sicherung legt der Nutzer in seine eigene Cloud. Sie ist voreingestellt und abschaltbar. Beim Fehlerprotokoll laufen Abstürze im Android-eigenen Teil nicht durch den Filter.

**Übernommene Benachrichtigungen enthalten Daten Dritter**, etwa Absender und Betreff. Bittet jemand die KI, so eine Aufgabe zu zerlegen, kann dieser Text mitgehen. Der Hinweis in der App sollte das sagen.

## 5. Dienstleister

| Dienst | Rolle | Was belegt ist | Was der Betreiber prüfen muss |
|:--|:--|:--|:--|
| **Supabase** | Konto, Weiterleitung der KI | Der [Vertrag zur Auftragsverarbeitung](https://supabase.com/legal/dpa) ergänzt die Nutzungsbedingungen. Nach dem Ende löscht Supabase innerhalb von 30 Tagen, Serverprotokolle spätestens nach 365 Tagen | Muss der Vertrag eigens unterschrieben werden? Region des Projekts? Speicherdauer der Protokolle im laufenden Betrieb? |
| **Strato** | Mailversand | Eingetragen in `BACKEND.md` | Vertrag geschlossen? |
| **Anthropic** (Voreinstellung) | KI | [Löscht API-Daten in der Regel innerhalb von 30 Tagen](https://privacy.claude.com/en/articles/7996866-how-long-does-anthropic-store-my-organizations-data). Ausnahme: Texte, die wegen eines Regelverstoßes auffallen, bis zu 2 Jahre. Der Vertrag mit EU-Standardklauseln gehört laut Anthropic zu den Geschäftsbedingungen | Welches Modell läuft? Vertrag ablegen |
| **OpenAI** (Alternative) | KI | hier nicht geprüft | Wird es genutzt? Wenn nicht: aus Code und Erklärung streichen |

**Nur ein KI-Anbieter.** Zwei mögliche Empfänger machen jede Zustimmung ungenauer. Empfehlung: Anthropic behalten, OpenAI entfernen.

Verbindet ein Nutzer sein **eigenes** Konto (Anthropic, OpenAI, OpenRouter, eigener Server, Claude-App), wählt er den Empfänger selbst. Die App muss trotzdem vorher sagen, was das bedeutet. Das tut sie heute an den meisten Stellen.

## 6. Vorschlag für die Zustimmung zur KI

> **Willst du KI nutzen?**
>
> Dann schicke ich den Text, um den es gerade geht, über unseren Server an Anthropic in den USA. Das ist die Firma hinter Claude. Wir speichern ihn nicht, Anthropic löscht ihn in der Regel innerhalb von 30 Tagen.
>
> Schreibst du etwas über deine Gesundheit, zum Beispiel einen Arzttermin, geht auch das mit. Mit „Ja" bist du damit ausdrücklich einverstanden.
>
> Ohne KI bleibt alles auf deinem Gerät. Du kannst das jederzeit in den Einstellungen ändern.
>
> **[Ja, KI nutzen]** **[Nein, alles lokal]**

Beide Knöpfe bleiben gleich groß. Widerrufen geht über denselben Schalter wie bisher.

## 7. Schutzmaßnahmen (Art. 32 DSGVO)

**Vorhanden**

- Datensparsamkeit: keine Tabellen für Inhalte auf dem Server
- Zugriff: Zeilenschutz in der Datenbank, Löschen nur mit eigener Anmeldung und, falls eingerichtet, zweitem Faktor
- Übertragung: HTTPS. Unverschlüsselt nur zu einem selbst eingetragenen Server im Heimnetz
- Gerät: App-Sperre mit PIN oder Biometrie, wachsende Wartezeit nach Fehlversuchen, verdeckte Vorschau im App-Umschalter
- Schlüssel: nur in den Server-Geheimnissen, nicht im Repository
- Kein Tracking, keine Werbung, keine Analyse-Dienste

**Festzulegen**

- Zwei-Faktor-Anmeldung für die Betreiberkonten bei Supabase, GitHub, Google, Apple, Strato und Anthropic
- Wer außer dem Betreiber Zugriff auf diese Konten hat
- Halbjährlich prüfen: Dienstleister, Berechtigungen, Datenschutzerklärung

## 8. Folgenabschätzung: Vorprüfung (Art. 35 DSGVO)

**Dafür spricht:** mögliche Gesundheitsdaten, eine besonders schutzbedürftige Zielgruppe, KI als neue Technik, Übermittlung in die USA. Der [Prüfbogen der bayerischen Aufsicht](https://www.lda.bayern.de/media/pruefungen/DSFA_Schwellwert_Pruefbogen.pdf) nennt zwei Kategorien mit wahrscheinlich hohem Risiko, die hier passen:

- Punkt N: „Innovative Nutzung von Sensoren oder mobilen Anwendungen bei Gesundheitsdaten"
- Punkt P: „Nutzung von KI-Anwendungen (auch mittels Dienstleister/KI-as-a-Service) wie Große Sprachmodelle", wenn personenbezogene Daten eingegeben werden

**Dagegen spricht:** kleiner Nutzerkreis, keine Speicherung der Inhalte auf dem Server, KI freiwillig, keine Bewertung von Personen.

**Ergebnis:** Eine Folgenabschätzung ist wahrscheinlich nötig. Ob sie Pflicht ist, gehört fachlich geprüft.

| Risiko | Heute | Nach Umsetzung |
|:--|:--|:--|
| Gesundheitsangaben gehen ohne klare Zustimmung an die KI | hoch | niedrig (1) |
| Text landet bei einem unerwarteten Empfänger | niedrig, seit 0.8.1 | niedrig (2) |
| Fremde lesen die unverschlüsselte Sicherung | mittel | niedrig bis mittel (8) |
| Zugriff auf das verlorene Gerät | niedrig | niedrig |
| Fremde übernehmen ein Betreiberkonto | mittel | niedrig (Abschnitt 7) |

Die Zahlen verweisen auf Abschnitt 2. Die Einstufung ist eine Einschätzung, keine Messung.

## 9. Anfragen von Nutzern

Frist: ohne unnötige Verzögerung, spätestens ein Monat (Art. 12 DSGVO).

1. Anfrage kommt per Mail. Identität über die Adresse des Kontos bestätigen, keinen Ausweis verlangen
2. **Auskunft:** E-Mail, Benutzername, Zeitpunkte, KI-Zähler. Dazu der Hinweis, dass alles andere nur auf dem Gerät liegt
3. **Löschung:** in der App selbst oder von Hand im Supabase-Dashboard
4. **Mitnehmen der Daten:** Sicherungsdatei über „Datei erzeugen"
5. Datum von Anfrage und Antwort notieren

## 10. Wenn etwas passiert

1. **Stoppen:** Zugang sperren, Schlüssel tauschen, KI-Funktion abschalten
2. **Aufschreiben:** was, wann, welche Daten, wie viele Betroffene. Auch dann, wenn nicht gemeldet wird
3. **Melden:** innerhalb von 72 Stunden nach Bekanntwerden an die Aufsichtsbehörde des Bundeslands, außer ein Risiko ist unwahrscheinlich (Art. 33)
4. **Betroffene informieren**, wenn das Risiko hoch ist (Art. 34)

Zuständige Behörde: *offen, hängt vom Wohn- oder Firmensitz ab.*

## 11. Was nur der Betreiber beantworten kann

- [ ] Privatperson oder Firma: Wer ist rechtlich verantwortlich, mit welcher Anschrift?
- [ ] In welcher Region liegt das Supabase-Projekt?
- [ ] Läuft auf dem Server Anthropic oder OpenAI, und mit welchem Modell?
- [ ] Welche Verträge aus Abschnitt 5 gibt es schon?
- [ ] Welches Mindestalter gilt?
- [ ] Wer prüft diesen Entwurf fachlich?
