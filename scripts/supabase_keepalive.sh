#!/usr/bin/env bash
# Hält das Supabase-Projekt wach und prüft dabei, ob das Backend gesund ist.
#
# Im kostenlosen Kontingent pausiert Supabase ein Projekt nach sieben Tagen
# ohne Datenbankzugriff. Danach antworten Login, Reset-Mails und Konto-Löschen
# mit „521 Web server is down", bis jemand das Projekt im Dashboard von Hand
# wiederherstellt. In der Alpha kommt zu wenig echter Verkehr, um das zu
# verhindern.
#
# Der Lauf macht deshalb genau das, was die App auch tut, nur ohne Konto:
#
#   1. Auth-Dienst erreichbar?           GET  /auth/v1/health
#   2. Datenbank antwortet?              GET  /rest/v1/profiles (zählt als
#                                         Aktivität; Row Level Security gibt
#                                         ohne Anmeldung eine leere Liste)
#   3. Edge Functions ausgeliefert?      OPTIONS auf ai-proxy und
#                                         delete-account (kein KI-Aufruf,
#                                         keine Kosten)
#
# Es wird nichts geschrieben und nichts gespeichert. Adresse und Schlüssel
# sind dieselben öffentlichen Werte wie in der App (lib/core/config/
# app_config.dart); per SUPABASE_URL / SUPABASE_KEY lässt sich auf ein
# anderes Projekt zeigen.
#
# Aufruf: bash scripts/supabase_keepalive.sh
set -uo pipefail

config="lib/core/config/app_config.dart"

# Vorgabewert aus der App-Konfiguration lesen, damit es nur eine Quelle gibt.
default_from_config() {
  grep -A2 "'$1'" "$config" 2>/dev/null |
    sed -n "s/.*defaultValue: '\([^']*\)'.*/\1/p" | head -n1
}

url="${SUPABASE_URL:-$(default_from_config SUPABASE_URL)}"
key="${SUPABASE_KEY:-$(default_from_config SUPABASE_KEY)}"
url="${url%/}"

if [ -z "$url" ] || [ -z "$key" ]; then
  echo "::error::Supabase-Adresse oder -Schlüssel nicht gefunden ($config)."
  exit 1
fi

failed=0
paused=0

# Ein Aufruf mit Wiederholung: Ein einzelner Aussetzer soll keine
# Fehler-Mail auslösen, ein pausiertes Projekt bleibt auch nach drei
# Versuchen pausiert.
check() {
  local label="$1" expected="$2" method="$3" path="$4"
  local status
  status=$(curl -s -o /dev/null -w '%{http_code}' -m 20 \
    --retry 3 --retry-delay 10 --retry-all-errors \
    -X "$method" -H "apikey: $key" "$url$path")

  if [ "$status" = "$expected" ]; then
    echo "ok    $label ($status)"
    return
  fi

  failed=1
  case "$status" in
    521 | 540 | 544) paused=1 ;;
  esac
  echo "::error::$label: erwartet $expected, bekommen $status ($method $path)"
}

check "Auth" 200 GET "/auth/v1/health"
check "Datenbank" 200 GET "/rest/v1/profiles?select=id&limit=1"
check "KI-Proxy" 204 OPTIONS "/functions/v1/ai-proxy"
check "Konto löschen" 204 OPTIONS "/functions/v1/delete-account"

if [ "$paused" = 1 ]; then
  echo "::error::Das Supabase-Projekt ist vermutlich pausiert. Im Dashboard unter Project → Restore wiederherstellen; danach hält dieser Lauf es wach."
fi

exit "$failed"
