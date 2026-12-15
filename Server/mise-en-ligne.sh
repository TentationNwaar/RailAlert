#!/bin/bash
# Met le serveur Rail Alert en ligne sur Fly.io, puis branche l'app dessus.
# Les clés ne sont jamais affichées. Le script peut être relancé sans risque.
set -euo pipefail
cd "$(dirname "$0")"
SECRETS="../Shared/Secrets.swift"

stop() { echo "❌ $*" >&2; exit 1; }
swift_value() { sed -nE "s/.*static let $1[^\"]*\"([^\"]*)\".*/\1/p" "$SECRETS"; }

command -v fly >/dev/null || stop "L'outil fly n'est pas installé : brew install flyctl"
fly auth whoami >/dev/null 2>&1 || stop "Pas connecté à Fly.io : lance d'abord « fly auth login »."
[ -f "$SECRETS" ] || stop "Fichier Shared/Secrets.swift introuvable."

GTFS_KEY="$(swift_value openTransportDataKey)"
OJP_KEY="$(swift_value ojpKey)"
[ -n "$GTFS_KEY" ] && [ -n "$OJP_KEY" ] || stop "Clés d'horaires introuvables dans Secrets.swift."

# 1. La clé de notifications créée chez Apple.
read -p "Glisse ici ton fichier AuthKey_….p8 puis appuie sur Entrée : " P8
P8="${P8#\'}"; P8="${P8%\'}"
[ -f "$P8" ] || stop "Fichier introuvable : $P8"
grep -q "BEGIN PRIVATE KEY" "$P8" || stop "Ce fichier n'est pas une clé .p8."
NAME="$(basename "$P8" .p8)"; GUESS="${NAME#AuthKey_}"
read -p "Key ID [$GUESS] : " KEY_ID; KEY_ID="${KEY_ID:-$GUESS}"
[ ${#KEY_ID} -eq 10 ] || stop "Le Key ID fait 10 caractères."
read -p "Team ID (developer.apple.com → Membership, 10 caractères) : " TEAM_ID
[ ${#TEAM_ID} -eq 10 ] || stop "Le Team ID fait 10 caractères."

# 2. L'application chez Fly.io (créée une seule fois).
if [ -f .fly-app ]; then
  APP="$(cat .fly-app)"
else
  APP="railalert-$(openssl rand -hex 3)"
  fly apps create "$APP"
  echo "$APP" > .fly-app
fi
if ! fly volumes list -a "$APP" 2>/dev/null | grep -qw data; then
  fly volumes create data -a "$APP" --region fra --size 1 --yes
fi

# 3. Les clés, enregistrées chez Fly.io.
APP_KEY="$(swift_value serverAppKey)"
[ -n "$APP_KEY" ] || APP_KEY="$(openssl rand -hex 32)"
fly secrets set -a "$APP" --stage \
  APP_KEY="$APP_KEY" OTD_GTFS_SA_KEY="$GTFS_KEY" OTD_OJP_KEY="$OJP_KEY" \
  APNS_KEY_ID="$KEY_ID" APNS_TEAM_ID="$TEAM_ID" APNS_KEY="$(cat "$P8")" >/dev/null

# 4. Mise en ligne (une seule machine, sinon chaque alerte partirait en double).
fly deploy -a "$APP" --ha=false

URL="https://$APP.fly.dev"
HEALTH=""
for _ in $(seq 1 20); do
  HEALTH="$(curl -fsS "$URL/health" 2>/dev/null || true)"
  [[ "$HEALTH" == *'"ok":true'* ]] && break
  sleep 3
done
[[ "$HEALTH" == *'"ok":true'* ]] || stop "Le serveur ne répond pas. Regarde le journal : fly logs -a $APP"
[[ "$HEALTH" == *'"dryRun":false'* ]] || stop "Le serveur est en mode essai : la clé Apple n'a pas été prise en compte."

# 5. L'app apprend l'adresse du serveur.
sed -i '' -E "s|(static let serverURL[^\"]*)\"[^\"]*\"|\1\"$URL\"|; s|(static let serverAppKey[^\"]*)\"[^\"]*\"|\1\"$APP_KEY\"|" "$SECRETS"
[ "$(swift_value serverURL)" = "$URL" ] || stop "Serveur en ligne, mais Secrets.swift n'a pas été modifié."

echo
echo "✅ Serveur en ligne : $URL"
echo "   $HEALTH"
echo "   Secrets.swift est à jour. Reviens dire à Claude « c'est en ligne »."
