#!/bin/bash
# Creates a self-signed code-signing identity, "Task Switcher Local Signing", in your login keychain.
#
# macOS remembers the Accessibility and Screen Recording permissions by the app's code signature.
# An ad-hoc signature changes with every build, so the permissions are lost on each rebuild; a
# signature from this identity stays the same, so you allow them once. The identity is only used to
# sign this app on this Mac; it is not trusted for anything else.
#
# scripts/build-app.sh uses it automatically once it exists. To remove it later:
#   security delete-identity -c "Task Switcher Local Signing" ~/Library/Keychains/login.keychain-db
set -euo pipefail

NAME="Task Switcher Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "\"$NAME\" already exists."
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT  # the private key never stays on disk outside the keychain
cd "$WORK"

cat > cert.conf <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
    -config cert.conf -keyout key.pem -out cert.pem 2>/dev/null
PASS="$(openssl rand -hex 16)"  # only protects the temporary .p12 during the import
openssl pkcs12 -export -inkey key.pem -in cert.pem -name "$NAME" -out identity.p12 -passout "pass:$PASS"

# -T lets codesign use the key without asking each time.
security import identity.p12 -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "Created \"$NAME\" in your login keychain."
