#!/bin/sh
# Once per Mac (install.sh runs it for you when it can ask): creates a self-signed "Claude Boss Dev"
# code-signing certificate in your login keychain. bundle.sh then signs with it, so every rebuild
# keeps the same code identity and macOS keeps your Screen Recording and microphone grants.
# Without it bundle.sh signs ad-hoc. Safe to re-run: a valid identity is left alone, an untrusted
# one is re-trusted. BOSS_KEYCHAIN overrides the keychain (tests).
set -eu
NAME="Claude Boss Dev"
KEYCHAIN=${BOSS_KEYCHAIN:-"$HOME/Library/Keychains/login.keychain-db"}
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
# Trust for code signing only, in your user trust settings (macOS may ask for your password).
trust() { security add-trusted-cert -p codeSign -k "$KEYCHAIN" "$1"; }
if security find-identity -v -p codesigning "$KEYCHAIN" | grep -q "\"$NAME\""; then
  echo "\"$NAME\" already exists in your keychain; nothing to do."
  exit 0
fi
if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  # Without -v find-identity also lists untrusted identities: cert plus private key, so re-trust it.
  if security find-identity -p codesigning "$KEYCHAIN" | grep -q "\"$NAME\""; then
    echo "\"$NAME\" exists but is not trusted for code signing; trusting it."
    security find-certificate -c "$NAME" -p "$KEYCHAIN" > "$TMP/cert.pem"
    trust "$TMP/cert.pem"
    security find-identity -v -p codesigning "$KEYCHAIN" | grep "$NAME"
    exit 0
  fi
  echo "\"$NAME\" exists without its private key, so it can't sign (bundle.sh signs ad-hoc meanwhile)." >&2
  echo "Delete it in Keychain Access (login > Certificates), then run this script again." >&2
  exit 1
fi
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
# /usr/bin/openssl (LibreSSL) writes a PKCS#12 that `security import` accepts; OpenSSL 3 needs -legacy.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem"
PASS=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -passout "pass:$PASS" -out "$TMP/cert.p12"
security import "$TMP/cert.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign
trust "$TMP/cert.pem"
security find-identity -v -p codesigning "$KEYCHAIN" | grep "$NAME"
