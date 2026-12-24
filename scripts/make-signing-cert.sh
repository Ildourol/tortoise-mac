#!/bin/sh
# Creates "Tortoise Local Signing", a self-signed code-signing certificate in your login keychain
# so scripts/build-app.sh keeps macOS folder TCC permissions across local builds.
# To remove it later:
#   security delete-identity -c "Tortoise Local Signing"
set -eu

name="Tortoise Local Signing"
keychain="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning "$keychain" | grep -qF "\"$name\""; then
    echo "\"$name\" is already in your login keychain."
    exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT INT TERM
cat > "$work/cert.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

openssl=/usr/bin/openssl
"$openssl" req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/cert.cnf" \
    -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
password="$("$openssl" rand -hex 16)"
P12_PASSWORD="$password" "$openssl" pkcs12 -export -name "$name" \
    -inkey "$work/key.pem" -in "$work/cert.pem" -out "$work/identity.p12" -passout env:P12_PASSWORD

security import "$work/identity.p12" -k "$keychain" -f pkcs12 -P "$password" -T /usr/bin/codesign >/dev/null
echo "Added \"$name\" to your login keychain. scripts/build-app.sh will sign with it."
