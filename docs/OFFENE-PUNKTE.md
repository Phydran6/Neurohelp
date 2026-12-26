# Offene Punkte für die nächsten Sitzungen

**Stand:** 26. Dezember 2026, Version 0.8.1

Arbeitsliste, damit eine neue Sitzung ohne Vorwissen weitermachen kann. Was die
App werden soll, steht im [Konzept](KONZEPT.md). Erledigtes hier abhaken oder
löschen.

> Dieses Repository ist öffentlich. Privatanschrift, Verträge, Zugangsdaten und
> der ausführliche Entwurf des Datenschutzkonzepts gehören nicht hierher.

---

## 1. Fragen an den Betreiber

Diese Antworten braucht die Arbeit am Datenschutz (Abschnitt 2).

- [ ] **Welcher KI-Anbieter läuft auf dem Server?** Supabase → Edge Functions →
      Secrets → `AI_PROVIDER`. Fehlt der Eintrag, ist es Anthropic. Wird OpenAI
      nicht gebraucht: aus Code und Datenschutzerklärung streichen?
- [ ] **Welches Mindestalter gilt?** Datenschutzerklärung und Store-Angaben
      nennen verschiedene Grenzen. Vorschlag: 18, überall gleich
- [ ] **Wer ist verantwortlich**, Privatperson oder Firma? Davon hängt ab, welche
      Anschrift in die Datenschutzerklärung kommt. Die Anschrift selbst erst
      eintragen, wenn der Betreiber das ausdrücklich will
- [ ] **In welcher Region liegt das Supabase-Projekt?** Supabase → Project
      Settings → General
- [ ] **Verträge zur Auftragsverarbeitung** mit Supabase, Strato (Mailversand) und
      dem KI-Anbieter: vorhanden und abgelegt?
- [ ] **Wer prüft das Datenschutzkonzept fachlich?** Der Entwurf ist keine
      Rechtsberatung

## 2. Datenschutz

Vom ausführlichen Entwurf des Datenschutzkonzepts hat der Betreiber eine private
Kopie. Zum Weiterarbeiten in die neue Sitzung hochladen lassen.

- [ ] **Zustimmung zur KI genauer machen** (nächster Schritt, braucht Anbieter und
      Mindestalter). Im Onboarding (`OnboardingStep.aiChoice` in
      `onboarding_page.dart`) und in den Einstellungen: Anbieter, USA und mögliche
      Gesundheitsangaben nennen. Zeitpunkt und Textfassung auf dem Gerät
      speichern, Bestandsnutzer einmal neu fragen. Zwei gleich große Knöpfe,
      keine Voreinstellung
- [ ] **Datenschutzerklärung ergänzen:** Kontakt per E-Mail, Strato als
      Mailversand, Serverprotokolle und Standort bei Supabase
- [ ] **Löschaussage prüfen:** Passt „sofort und vollständig" in
      [KONTO-LOESCHEN.md](KONTO-LOESCHEN.md) zu den Protokollfristen bei Supabase?
- [ ] **Store-Angaben abgleichen:** Einordnung der KI-Texte in
      [STORE.md](STORE.md) und [RELEASE-CHECKLISTE.md](RELEASE-CHECKLISTE.md)
- [ ] **Android-Sicherung:** `disableIfNoEncryptionCapabilities` prüfen, damit die
      Cloud-Sicherung nur verschlüsselt läuft. Nebenwirkung: ohne Displaysperre
      keine Cloud-Sicherung
- [ ] **Hinweis beim App-Eingang:** Übernommene Benachrichtigungen können Daten
      Dritter enthalten, die bei KI-Nutzung mitgehen
- [ ] **Folgenabschätzung** (Art. 35 DSGVO) ausarbeiten und prüfen lassen
- [ ] **Entscheidung `OPENROUTER_SHARED_KEY`:** In der Android-App 0.7.0 von GitHub
      steckte kein gemeinsamer Schlüssel. Vor dem Einschalten Anbieter mit Training
      ausschließen (`provider.data_collection: deny`) und die Zustimmung anpassen

## 3. Technik

- [ ] **Eigener KI-Zugang nicht lesbar:** Kann das Gerät ihn beim Start nicht
      lesen, gilt er als nicht verbunden, und die KI der App antwortet. Besser:
      Bescheid sagen (`custom_endpoint_store.dart`, `openrouter_key_store.dart`)
- [ ] **iPhone-Upload, automatischer Neustart:** seit 0.8.1 korrigiert, aber noch
      nicht im Ernstfall erlebt. Beim nächsten fehlenden Mac-Rechner nachsehen, ob
      der Job „iOS erneut versuchen" in `deploy.yml` wirklich neu startet
- [ ] **Dependabot-PRs #53 bis #58** prüfen. Bei #57 scheiterte der Android-Build
      an der Prüfsumme von `libsqlite3.arm.android.so`

## 4. Auf einem echten Handy testen

- [ ] **App-Update** (neu gebaut, bisher nur mit automatischen Tests geprüft):
      laden, App währenddessen schließen, Rückfrage von Android, Erinnerung
      antippen, Meldung nach dem Update ([UPDATES.md](UPDATES.md))
- [ ] Claude mit eigenem API-Schlüssel
- [ ] Eigener KI-Zugang ohne Internet: Die App sagt Bescheid, und es geht ohne KI
      weiter
- [ ] Fehlerprotokoll unter Hilfe → Fehlerprotokoll weitergeben (Android)
- [ ] App-Store-Prüfung von 0.8.1: Hat Apple sie freigegeben?
