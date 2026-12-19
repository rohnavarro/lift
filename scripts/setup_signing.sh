#!/usr/bin/env bash
# Creates the distribution certificate on Linux (no Mac) and stores everything in GitHub Secrets.
#   scripts/setup_signing.sh csr                      -> creates the request to upload to Apple
#   scripts/setup_signing.sh secrets CERT.cer KEY.p8  -> sends the secrets to GitHub
set -euo pipefail
umask 077
dir="${LIFT_SIGNING_DIR:-$HOME/secrets/lift-signing}"
key="$dir/distribution.key"

case "${1:-}" in
csr)
  mkdir -p "$dir"
  [[ -e "$key" ]] || openssl genrsa -out "$key" 2048
  openssl req -new -key "$key" -subj "/CN=Lift Distribution" -out "$dir/distribution.csr"
  echo "1. Open https://developer.apple.com/account/resources/certificates/add"
  echo "2. Choose 'Apple Distribution' and upload $dir/distribution.csr"
  echo "3. Download the .cer file and run: $0 secrets CERT.cer AuthKey_XXXX.p8"
  ;;
secrets)
  cer="${2:?missing the .cer file}"
  p8="${3:?missing the .p8 file}"
  grep -q "BEGIN PRIVATE KEY" "$p8" || { echo "$p8 is not an API key" >&2; exit 1; }
  openssl x509 -inform DER -in "$cer" -out "$dir/distribution.pem"
  if [[ "$(openssl x509 -in "$dir/distribution.pem" -noout -pubkey)" != "$(openssl pkey -in "$key" -pubout)" ]]; then
    echo "This certificate was not created from $dir/distribution.csr" >&2
    exit 1
  fi
  read -rp "Key ID: " key_id
  read -rp "Issuer ID: " issuer_id
  read -rp "Team ID: " team_id
  password="$(openssl rand -hex 24)"
  # -legacy: macOS cannot import the default OpenSSL 3 format.
  P12_PASSWORD="$password" openssl pkcs12 -export -legacy -inkey "$key" -in "$dir/distribution.pem" \
    -passout env:P12_PASSWORD -out "$dir/distribution.p12"
  gh secret set ASC_KEY_ID <<<"$key_id"
  gh secret set ASC_ISSUER_ID <<<"$issuer_id"
  gh secret set APPLE_TEAM_ID <<<"$team_id"
  gh secret set ASC_KEY_P8 <"$p8"
  base64 -w0 "$dir/distribution.p12" | gh secret set DIST_P12_BASE64
  printf '%s' "$password" | gh secret set DIST_P12_PASSWORD
  echo "Done. Turn uploads on with: gh variable set TESTFLIGHT_ENABLED --body true"
  ;;
*)
  sed -n '2,4s/^# *//p' "$0"
  exit 1
  ;;
esac
