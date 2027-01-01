#!/bin/sh
# One-time set-up of a stable code-signing identity for local builds (`make signing`).
#
# macOS ties permissions to the app's signature. With a stable identity, a rebuilt PulseNotch is
# still "the same app", so Accessibility, Bluetooth, Calendars… are granted once and kept.
#
# 1. Uses an Apple Development or Developer ID certificate if you already have one.
# 2. Otherwise creates a self-signed "PulseNotch Local Signing" certificate (10 years) in your
#    login keychain. It can only sign code on this Mac; it isn't trusted by anyone else and
#    isn't needed by anyone else.
# 3. Writes the choice to Config/Signing.local.xcconfig (ignored by git).
set -eu
cd "$(dirname "$0")/.."
LOCAL=Config/Signing.local.xcconfig
NAME="PulseNotch Local Signing"
# PN_KEYCHAIN: use another keychain (for testing this script); default is the login keychain.
KEYCHAIN="${PN_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

sha_for() { security find-identity -p codesigning "$@" ${PN_KEYCHAIN:+"$PN_KEYCHAIN"} 2>/dev/null; }

pick() {
  # A real Apple certificate wins.
  ID=$(sha_for -v | awk '/"(Apple Development|Developer ID Application): /{print $2; exit}')
  if [ -n "$ID" ]; then echo "$ID"; return; fi
  # Then a local one made earlier.
  sha_for | awk -v n="\"$NAME\"" 'index($0, n) {print $2; exit}'
}

ID=$(pick)
if [ -z "$ID" ]; then
  echo "Creating \"$NAME\" in your login keychain…"
  TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
  cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
  # /usr/bin/openssl (LibreSSL) writes a PKCS#12 file the macOS keychain can read.
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
  PASS=$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 24)
  /usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/id.p12" -passout "pass:$PASS"
  # -T: codesign may use the key without asking each time.
  security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
  ID=$(pick)
fi
[ -n "$ID" ] || { echo "Couldn't find or create a signing identity." >&2; exit 1; }

LABEL=$(sha_for | awk -v id="$ID" '$2==id {sub(/^[^"]*"/, ""); sub(/".*$/, ""); print; exit}')
printf '%s\n' "// Written by \`make signing\`: $LABEL. Not committed." "PN_SIGN_IDENTITY = $ID" > "$LOCAL"
echo "Builds will be signed with \"$LABEL\" ($ID)."
echo "Rebuild once (make run) and grant permissions one last time: macOS keeps them from then on."
