#!/usr/bin/env bash
# Startet den iOS-Upload neu, wenn GitHub keinen Mac-Rechner hatte.
#
# Xcode-27-Rechner sind knapp. Findet GitHub nach rund einer Viertelstunde
# keinen, bricht es den Job ab, bevor ein einziger Schritt lief. Genau dann –
# und nur dann – ist ein neuer Versuch gefahrlos: Es wurde nichts gebaut und
# nichts hochgeladen. Echte Fehler, Zeitüberschreitungen und ein Abbruch von
# Hand bleiben liegen, damit sie jemand ansieht.
#
# Erwartet: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT,
#           GITHUB_REF_NAME, ATTEMPT. Mit DRY_RUN=1 wird nichts gestartet.
set -euo pipefail

JOB_NAME="App Store / TestFlight"
MAX_ATTEMPTS=12

attempt="${ATTEMPT:-1}"
if ! [[ "$attempt" =~ ^[0-9]{1,3}$ ]]; then
  echo "::error::Kein gültiger Versuchszähler: erwartet wird eine Zahl."
  exit 1
fi
attempt=$((10#$attempt))

job_id=$(gh api \
  "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/attempts/$GITHUB_RUN_ATTEMPT/jobs?per_page=100" \
  --jq ".jobs[] | select(.name == \"$JOB_NAME\") | .id")
if [ -z "$job_id" ]; then
  echo "::error::Job \"$JOB_NAME\" nicht gefunden. Umbenannt? Dann auch hier anpassen."
  exit 1
fi

reason=$(gh api "repos/$GITHUB_REPOSITORY/check-runs/$job_id/annotations" --jq '.[].message')
if [[ "$reason" != *"not acquired by Runner"* ]]; then
  echo "::notice::iOS wurde aus einem anderen Grund abgebrochen – kein neuer Versuch."
  exit 0
fi

# Gibt es schon eine neuere Version, bringt die ihren eigenen Upload mit.
# Die alte hinterherzuschicken würde sie bei Apple nur überholen lassen.
latest=$(gh api "repos/$GITHUB_REPOSITORY/releases/latest" --jq .tag_name)
if [[ "$GITHUB_REF_NAME" == v* && "$GITHUB_REF_NAME" != *-* && "$GITHUB_REF_NAME" != "$latest" ]]; then
  echo "::notice::$GITHUB_REF_NAME ist überholt, neueste Version ist $latest – kein neuer Versuch."
  exit 0
fi

if [ "$attempt" -ge "$MAX_ATTEMPTS" ]; then
  echo "::error::Nach $attempt Versuchen kein Mac-Rechner. Später von Hand: Actions → Deploy → Run workflow, Tag $GITHUB_REF_NAME, Ziel ios."
  exit 1
fi

next=$((attempt + 1))
echo "::notice::Kein Mac-Rechner frei – Versuch $next von $MAX_ATTEMPTS für $GITHUB_REF_NAME."
if [ "${DRY_RUN:-}" = "1" ]; then exit 0; fi
gh workflow run deploy.yml --repo "$GITHUB_REPOSITORY" \
  --ref "$GITHUB_REF_NAME" -f target=ios -f attempt="$next"
