# Supabase-Backend

Umsetzung von Abschnitt 17 des [Konzepts](KONZEPT.md). Supabase deckt genau drei
Dinge ab — mehr gehört nicht ins Backend:

| Funktion | Warum zentral |
|---|---|
| Benutzerkonten & Login | braucht eine zentrale Instanz |
| Reset-Mails | braucht einen vertrauenswürdigen Absender |
| KI-Proxy | die App darf nie direkt mit einem KI-Anbieter reden |

**Alles andere bleibt lokal auf dem Gerät.** Die Migration enthält bewusst keine
Tabellen für Historie, Aufgaben, Nachrichten oder Kontakte.

---

## Aufbau

```
supabase/
├─ config.toml                Lokale Entwicklungsumgebung
├─ templates/                 Mail-Vorlagen, deutsch, Code statt Link
│  ├─ confirmation.html        Registrierung bestätigen
│  ├─ recovery.html            Passwort zurücksetzen
│  └─ email_change.html        Adresswechsel bestätigen
├─ migrations/                Schema, append-only
│  ├─ 20260808120000_init.sql  Profile, Wiederherstellungs-Codes, RLS
│  └─ 20261221090000_ai_quota.sql  Kostenbremse für die KI, engere Rechte
└─ functions/
   ├─ _shared/cors.ts
   ├─ _shared/assurance.ts    Zweiter Faktor bei heiklen Aktionen
   ├─ ai-proxy/               Anbieteragnostischer KI-Proxy
   │  ├─ index.ts
   │  ├─ request.ts           Prüfung der Anfrage
   │  └─ prompts.ts           Prompt-Register (ohne App-Update änderbar)
   └─ delete-account/         Konto restlos löschen, mit Bestätigungs-Mail
      └─ index.ts
```

---

## Einmalige Einrichtung

CLI installieren:

```bash
npm install -g supabase
```

Projekt auf [supabase.com](https://supabase.com) anlegen (kostenloses Kontingent
reicht für die Alpha-Phase), dann verknüpfen:

```bash
supabase link --project-ref <project-ref>
```

Schema einspielen:

```bash
supabase db push
```

---

## Auth einrichten (Dashboard)

`supabase/config.toml` gilt **nur lokal**. Am gehosteten Projekt müssen
dieselben Werte im Dashboard stehen, sonst greifen sie nicht.

### URL Configuration

Ein frisches Supabase-Projekt hat als Site-URL `http://localhost:3000`. Steht
sie so, zeigt jeder Link aus einer Bestätigungs- oder Reset-Mail dorthin – auf
dem Handy öffnet sich ein Browser, findet nichts und endet mit:

```
?error=access_denied&error_code=otp_expired
```

Das ist kein abgelaufener Code, sondern eine falsche Adresse. Unter
**Authentication → URL Configuration** eintragen:

| Feld | Wert |
|---|---|
| Site URL | `will.neurohelp.help://login-callback` |
| Redirect URLs | `will.neurohelp.help://login-callback` |

### Mailversand (Voraussetzung für alles Weitere)

Der eingebaute Mailversand von Supabase ist **kein Produktivweg**:

- rund zwei Mails pro Stunde
- nur an Adressen, die im Projekt-Team stehen — Tester bekommen nichts
- **die Vorlagen sind gesperrt.** Im Dashboard steht dann oben „Set up custom
  SMTP to edit templates", und Betreff wie Inhalt lassen sich nicht ändern

Ohne eigenen SMTP verschickt Supabase also seine englische Standard-Mail mit
Link statt Code. Die App fängt das ab („Kein Code drin? Ich hab den Link
angetippt" beim Bestätigen **und** beim Zurücksetzen des Passworts), aber das
ist der Notausgang, nicht der gedachte Weg.

Beim Zurücksetzen heißt das: Der Link legt über das App-Schema eine Sitzung
an, danach setzt die App das Passwort mit `updateUser` – ohne Code. Die App
nimmt dabei nur Links mit Einmal-Code an (PKCE, siehe
[auth_link.dart](../lib/core/account/auth_link.dart)), nie fertige Tokens: Der
Link muss deshalb auf dem Gerät geöffnet werden, das die Mail angefordert hat.
Damit das
klappt, muss die Site-URL auf `will.neurohelp.help://login-callback` stehen
(siehe oben). Steht sie auf `localhost:3000`, endet der Link im Browser und
die App bekommt keine Sitzung.

Unter **Authentication → Emails → SMTP Settings** einen eigenen Absender
eintragen. Erst danach sind die Vorlagen editierbar. So läuft es aktuell
(Strato):

| Feld | Wert |
|---|---|
| Enable custom SMTP | an |
| Sender email address | `neurohelp@phytech.de` |
| Sender name | `Neurohelp` |
| Host | `smtp.strato.de` |
| Port | `587` |
| Username | `neurohelp@phytech.de` – **die volle Adresse**, nicht der Host |
| Password | Passwort dieses Postfachs |

Die Falle, in die wir getreten sind: Steht unter *Username* der Host
(`smtp.strato.de`), speichert das Dashboard das ohne Murren – aber keine Mail
geht raus, und die App meldet beim Zurücksetzen nur einen allgemeinen Fehler.
Ob der Versand klemmt, steht unter **Logs → Auth Logs**.

**Prüfen, ob alles steht:** In der App „Passwort vergessen" antippen und die
eigene Adresse eintragen. Kommt eine deutsche Mail mit Code, passen SMTP und
Vorlage. Kommt eine englische Mail mit Link, fehlt die Vorlage. Kommt nichts,
klemmt der SMTP-Zugang.

### Mail-Vorlagen

Unter **Authentication → Emails → Templates** die Vorlagen aus
[supabase/templates/](../supabase/templates/) einfügen. Sie sind deutsch und
stellen **den Code voran**, nicht den Link.

Das ist Absicht: Ein Link muss aus der Mail-App über den Browser zurück in die
App finden. Das scheitert regelmäßig – falscher Browser, Link-Vorschau des
Mail-Anbieters, Weiterleitung. Ein Code wird abgetippt und funktioniert immer.
Die App verlangt deshalb den Code (`verifyOTP`), der Link ist nur die Zugabe.

Wichtig: `{{ .Token }}` muss in der Vorlage stehen. Ohne diesen Platzhalter
verschickt Supabase den Code gar nicht erst.

### Zwei-Faktor

Unter **Authentication → Multi-Factor** muss TOTP aktiviert sein. Ohne das
antwortet `auth.mfa.enroll` mit einem Fehler, und die Einrichtung in der App
bricht ab.

---

## Lokal entwickeln

```bash
supabase start
```

```bash
supabase functions serve ai-proxy --env-file supabase/.env.local
```

Reset-Mails landen im lokalen Mail-Catcher unter http://localhost:54324.

`supabase/.env.local` ist über [.gitignore](../.gitignore) ausgeschlossen:

```
ANTHROPIC_API_KEY=sk-ant-...
OPENAI_API_KEY=sk-...
AI_PROVIDER=anthropic
```

---

## Deployen

**Reihenfolge zählt:** erst die Datenbank, dann die Funktionen. `ai-proxy`
zählt Anfragen in der Datenbank mit und antwortet ohne die Migration mit 503.

```bash
supabase db push
```

```bash
supabase functions deploy ai-proxy
```

```bash
supabase functions deploy delete-account
```

Secrets setzen (liegen nur im Backend, nie in der App):

```bash
supabase secrets set ANTHROPIC_API_KEY=sk-ant-...
```

```bash
supabase secrets set OPENAI_API_KEY=sk-...
```

```bash
supabase secrets set AI_PROVIDER=anthropic
```

| Variable | Zweck | Standard |
|---|---|---|
| `AI_PROVIDER` | `anthropic` oder `openai` | `anthropic` |
| `ANTHROPIC_API_KEY` | API-Zugang Claude | — |
| `ANTHROPIC_MODEL` | Modell-ID | `claude-opus-5` |
| `OPENAI_API_KEY` | API-Zugang ChatGPT | — |
| `OPENAI_MODEL` | Modell-ID | `gpt-5` |
| `AI_MAX_PER_HOUR` | KI-Anfragen je Konto und Stunde | `40` |
| `AI_MAX_PER_DAY` | KI-Anfragen je Konto und Tag | `150` |
| `ALLOWED_ORIGIN` | CORS, nur für Web/lokale Tests | `*` |
| `SMTP_HOST` | Mailversand für die Löschbestätigung | — |
| `SMTP_PORT` | Port des Mailservers | `465` |
| `SMTP_USER` | Benutzer am Mailserver | — |
| `SMTP_PASS` | Passwort am Mailserver | — |
| `SMTP_FROM` | Absenderadresse | `SMTP_USER` |
| `SMTP_TLS` | `false` schaltet TLS ab | `true` |

`SUPABASE_URL`, `SUPABASE_ANON_KEY` und `SUPABASE_SERVICE_ROLE_KEY` setzt
Supabase für Edge Functions von selbst; sie müssen nicht gesetzt werden.

> Ohne SMTP löscht `delete-account` trotzdem – es geht dann nur keine
> Bestätigungs-Mail raus, und die App sagt „Konto gelöscht." statt „Die
> Bestätigung liegt gleich in deinem Postfach.". Ein fehlender Mailversand
> darf ein erfolgreiches Löschen nicht in einen Fehler verwandeln.

> **Wichtig:** Ein Claude-Chat-Abo ist **nicht** dasselbe wie ein API-Zugang.
> Für die App wird ein getrennter, nutzungsbasierter API-Zugang gebraucht
> (Konzept, Abschnitt 17). Bei Testmengen sind die Kosten sehr gering.

---

## KI-Proxy

Die App kennt **keinen** Anbieter und **kein** Modell. Sie schickt einen
Aufgabentyp und Kontext:

```json
POST /functions/v1/ai-proxy
Authorization: Bearer <supabase-jwt>

{
  "task": "task.split",
  "input": "Ich muss meinen Umzug organisieren.",
  "tone": "locker"
}
```

```json
{ "text": "Kartons besorgen\nKündigung schreiben\n..." }
```

Abgelehnt wird mit `401` ohne angemeldeten User, `413` über 20 000 Zeichen,
`429` über der Obergrenze je Konto. Die App geht dann still ihren Weg ohne KI.

Bekannte Aufgaben (siehe [prompts.ts](../supabase/functions/ai-proxy/prompts.ts)):

| `task` | Feature |
|---|---|
| `task.split` | Aufgabe sortieren – Zerlegung in Mikroschritte |
| `message.compose` | Nachricht schreiben – Text formulieren |
| `call.prepare` | Anruf erledigen – Ziel, Ansprechpartner, Stichpunkte |
| `appointment.route` | Termin klären – Buchungsweg vorschlagen |
| `help.ask` | Hilfe-Bereich – freie Frage, wenn der Katalog nichts hergibt |

**Ein Anbieterwechsel ist eine Änderung an dieser Funktion, nie an der App.**
Ein neuer Anbieter braucht nur eine weitere `callX()`-Funktion und einen Zweig
in der Weiche.

In der App taucht die KI an genau vier Stellen auf, jeweils als Knopf mit
Vorschlagsliste: neue Aufgabe (Mikroschritte), Nachricht formulieren, Anruf
vorbereiten, Buchungsweg. Übernommen wird nur, was der User antippt. Ist die
KI aus oder nicht erreichbar, verschwindet der Knopf – der Ablauf bleibt
vollständig.

---

## Konto löschen

```json
POST /functions/v1/delete-account
Authorization: Bearer <supabase-jwt>
```

```json
{ "deleted": true, "emailed": true }
```

Wer gelöscht wird, entscheidet **ausschließlich das Token** – nie eine Id aus
dem Body. Die Funktion räumt in dieser Reihenfolge auf:
`ai_usage` → `recovery_codes` → `profiles` → `auth.users`. Hat das Konto einen
zweiten Faktor, verlangt die Funktion vorher den Code (`403`,
`insufficient_aal`), und die App fragt danach. Danach geht, sofern SMTP
eingerichtet ist, eine Bestätigung an die hinterlegte Adresse.

Der Service-Role-Schlüssel liegt ausschließlich in dieser Funktion. Die App
kennt ihn nicht und darf ihn nie kennen.

---

## Wach halten

Im kostenlosen Kontingent pausiert Supabase ein Projekt nach sieben Tagen ohne
Datenbankzugriff. Danach antworten Login, Reset-Mails und Konto-Löschen mit
`521 Web server is down`, bis das Projekt im Dashboard wiederhergestellt wird.

Der Workflow [supabase-keepalive.yml](../.github/workflows/supabase-keepalive.yml)
greift deshalb täglich lesend zu und prüft dabei, ob Auth, Datenbank und Edge
Functions antworten ([scripts/supabase_keepalive.sh](../scripts/supabase_keepalive.sh)).
Er schreibt nichts, ruft keine KI auf und nutzt nur den öffentlichen Schlüssel
aus der App.

- **Rot?** Meist ist das Projekt schon pausiert: einmal im Dashboard
  wiederherstellen, danach hält der Lauf es wach.
- **Von Hand prüfen:** `bash scripts/supabase_keepalive.sh` oder unter
  *Actions → Supabase wach halten → Run workflow*.
- **Kein Lauf mehr?** GitHub schaltet geplante Läufe nach 60 Tagen ohne
  Aktivität im Repository ab. Unter *Actions* wieder aktivieren.
- Mit einem bezahlten Plan pausiert nichts; dann kann der Workflow als reine
  Gesundheitsprüfung bleiben.

---

## Sicherheit

- `verify_jwt = true` — kein KI-Aufruf und kein Löschen ohne angemeldeten
  Nutzer
- Row Level Security auf allen Tabellen, jeder sieht nur seine eigenen Zeilen
- API-Schlüssel liegen ausschließlich in Supabase-Secrets, nie in der App
- Wiederherstellungs-Codes werden nur als Hash gespeichert
- Zwei-Faktor über TOTP, freiwillig – die App weist einmal darauf hin und
  danach nie wieder

---

## Offen

- Wiederherstellungs-Codes ausgeben und einlösen (Tabelle steht, Ablauf fehlt)
- Eigener Absender für die Löschbestätigung statt eines geliehenen Postfachs
