#!/usr/bin/env bash
# Creates a private Android signing key and stores it in this repository's Actions secrets.
# Run it once, yourself (a GitHub Codespace works): bash scripts/new_signing_key.sh
# The key and its password are never printed and never written inside the repository.
set -euo pipefail
umask 077

REPO="${1:-yakov-ashgar27/DocMind}"
OUT="${DOCMIND_KEY_DIR:-$HOME/docmind-signing}"
ALIAS="docmind"

command -v openssl >/dev/null || { echo "openssl is required"; exit 1; }
command -v gh >/dev/null || { echo "GitHub CLI (gh) is required: https://cli.github.com"; exit 1; }
# The token that Codespaces provides cannot write secrets, so use your own sign-in.
unset GITHUB_TOKEN GH_TOKEN
gh auth status -h github.com >/dev/null 2>&1 || gh auth login -h github.com -p https -w -s repo

existing="$(gh secret list -R "$REPO")"   # stops here if the secrets can't be read
if grep -q '^DOCMIND_KEYSTORE_B64' <<<"$existing"; then
  echo "$REPO already has a signing key. Replacing it would break updates for installed apps, so nothing was changed."
  exit 1
fi

# If an earlier run stopped halfway, the key it made is reused.
if [ ! -e "$OUT/docmind-release.p12" ]; then
  mkdir -p "$OUT"
  openssl rand -hex 24 > "$OUT/password.txt"
  openssl req -x509 -newkey rsa:4096 -sha256 -days 10950 -nodes \
    -subj "/CN=DocMind/O=Yakov Ashgar" -keyout "$OUT/key.pem" -out "$OUT/cert.pem" 2>/dev/null
  openssl pkcs12 -export -name "$ALIAS" -inkey "$OUT/key.pem" -in "$OUT/cert.pem" \
    -passout "file:$OUT/password.txt" -out "$OUT/docmind-release.p12"
  rm -f "$OUT/key.pem"
fi

tr -d '\n' < "$OUT/password.txt" | gh secret set DOCMIND_KEYSTORE_PASSWORD -R "$REPO"
tr -d '\n' < "$OUT/password.txt" | gh secret set DOCMIND_KEY_PASSWORD -R "$REPO"
printf '%s' "$ALIAS" | gh secret set DOCMIND_KEY_ALIAS -R "$REPO"
base64 < "$OUT/docmind-release.p12" | tr -d '\n' | gh secret set DOCMIND_KEYSTORE_B64 -R "$REPO"

gh workflow run android.yml -R "$REPO"

echo
echo "Done. A new app, signed with your private key, is being built."
echo "Certificate SHA-256 (safe to publish):"
openssl x509 -in "$OUT/cert.pem" -noout -fingerprint -sha256
echo
echo "IMPORTANT: keep docmind-release.p12 and password.txt from $OUT somewhere private."
echo "Without them you can't publish updates to the app. A deleted Codespace deletes them too."
if [ "${CODESPACES:-}" = "true" ]; then
  echo "In this Codespace: run  code --add $OUT  then right-click each file and choose Download."
fi
