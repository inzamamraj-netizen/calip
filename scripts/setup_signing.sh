#!/usr/bin/env bash
#
# One-time setup: create a STABLE self-signed code-signing identity so Calip
# keeps the same signature across rebuilds. macOS privacy permissions (TCC)
# key on the code signature, so a stable identity means you grant
# Accessibility / Screen Recording ONCE — instead of re-granting on every
# clean build and accumulating duplicate "Calip" entries.
#
# Run this once:   scripts/setup_signing.sh
# A macOS dialog will ask for your login password to trust the new certificate
# for code signing — that's expected, and it only happens this one time.
#
# After it succeeds:
#   1) Clear the old duplicate grants:   tccutil reset Accessibility com.calip.app
#                                         tccutil reset ScreenCapture  com.calip.app
#   2) Rebuild:                          scripts/build_and_run.sh
#   3) Grant the permissions once. Future rebuilds won't re-prompt.

set -euo pipefail

CERT_NAME="${1:-Calip Self-Signed}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning 2>/dev/null | grep -qF "$CERT_NAME"; then
  echo "✓ Code-signing identity '$CERT_NAME' already exists. Nothing to do."
  exit 0
fi

echo "==> Creating self-signed code-signing certificate: $CERT_NAME"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cs.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $CERT_NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

# Self-signed cert + key with the Code Signing extended key usage.
openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cs.cnf" >/dev/null 2>&1

# Import the private key and the certificate SEPARATELY into the login
# keychain. (A PKCS#12 bundle exported by LibreSSL — macOS's bundled openssl —
# trips "MAC verification failed" in Security.framework's importer, so we skip
# the .p12 entirely. The keychain pairs the key + cert into a usable identity
# by matching public keys.) `-T /usr/bin/codesign` pre-authorizes codesign to
# use the private key so builds don't pop a "wants to sign" dialog each time.
security import "$TMP/key.pem"  -k "$KEYCHAIN" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
security import "$TMP/cert.pem" -k "$KEYCHAIN" -T /usr/bin/codesign -T /usr/bin/security >/dev/null

# Trust the certificate for code signing. This is the step that prompts for
# your login password (user trust domain — no admin/sudo needed).
echo "==> A dialog will ask for your login password to trust the certificate…"
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem"

# Best-effort: widen the key's partition list so codesign never re-prompts.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "" "$KEYCHAIN" >/dev/null 2>&1 || true

echo
if security find-identity -v -p codesigning | grep -qF "$CERT_NAME"; then
  echo "✓ Done. Identity is ready:"
  security find-identity -v -p codesigning | grep -F "$CERT_NAME"
  echo
  echo "Next:"
  echo "  tccutil reset Accessibility com.calip.app   # clear old duplicate entries"
  echo "  tccutil reset ScreenCapture  com.calip.app"
  echo "  scripts/build_and_run.sh                     # rebuild signed with the stable identity"
else
  echo "⚠️  Identity not visible to codesign yet. Open Keychain Access → find" >&2
  echo "    '$CERT_NAME' → Get Info → Trust → Code Signing: Always Trust." >&2
  exit 1
fi
