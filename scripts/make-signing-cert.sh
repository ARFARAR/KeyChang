#!/bin/bash
# Creates the self-signed code-signing identity KeyChang is signed with (architecture D8) in the
# login keychain. TCC binds permissions to the designated requirement "identifier + certificate
# leaf hash", so one stable identity keeps permissions across rebuilds (pitfalls K3).
# Rollback: security delete-identity -c "<name>" -t
set -euo pipefail

name="${1:?usage: make-signing-cert.sh <certificate common name>}"
# Ten years: a local-only identity; renewing it changes the leaf hash and resets every TCC grant.
validity_days=3650
keychain="$HOME/Library/Keychains/login.keychain-db"
# The system LibreSSL writes PKCS#12 that `security import` reads; Homebrew OpenSSL 3 does not
# by default, and it comes first in PATH on this machine (pitfalls K6).
openssl=/usr/bin/openssl

if security find-identity -p codesigning "$keychain" | grep -qF "\"$name\""; then
    echo "identity \"$name\" already exists in $keychain; nothing to do" >&2
    exit 1
fi

umask 077
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cat > "$work/ext.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

"$openssl" req -x509 -newkey rsa:2048 -nodes -days "$validity_days" -config "$work/ext.cnf" \
    -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
transfer_password="$("$openssl" rand -hex 16)"
"$openssl" pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -name "$name" \
    -out "$work/identity.p12" -passout "pass:$transfer_password"
security import "$work/identity.p12" -k "$keychain" -P "$transfer_password" -T /usr/bin/codesign

security find-identity -p codesigning "$keychain" | grep -F "\"$name\""
