#!/usr/bin/env bash
# A stable, local code-signing identity for Crawler.app.
#
# macOS ties the Screen Recording permission to the app's signature. Ad-hoc signatures change on
# every build, so the permission would be lost on each reinstall. This creates a self-signed
# certificate once, in its own keychain (nothing is added to your login keychain), and prints
# the identity name for codesign.
set -euo pipefail

NAME="Crawler Local Signing"
KC="$HOME/Library/Keychains/crawler-signing.keychain-db"
PASS="crawler-local"

if [ ! -f "$KC" ]; then
  security create-keychain -p "$PASS" "$KC"
  security set-keychain-settings "$KC"   # never auto-lock
fi
security unlock-keychain -p "$PASS" "$KC"

if ! security find-certificate -c "$NAME" "$KC" >/dev/null 2>&1; then
  TMP="$(mktemp -d)"
  cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
CNF
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" >/dev/null 2>&1
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -out "$TMP/id.p12" -passout pass:"$PASS" >/dev/null 2>&1
  security import "$TMP/id.p12" -k "$KC" -P "$PASS" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KC" >/dev/null 2>&1
  rm -rf "$TMP"
fi

# codesign finds identities through the user keychain search list.
if ! security list-keychains -d user | grep -q "crawler-signing"; then
  # shellcheck disable=SC2046
  security list-keychains -d user -s $(security list-keychains -d user | tr -d '"') "$KC"
fi

echo "$NAME"
