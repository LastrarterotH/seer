#!/bin/bash
# Crea el certificado de firma local "Grabadora Local" (una sola vez).
# Ya no hace falta: build.sh crea solo una firma propia, sin tocar el llavero de inicio de sesión (ver su comienzo).
# Se conserva para quien ya firmaba con este certificado.
# Con una firma estable, macOS recuerda los permisos de pantalla, cámara y micrófono entre versiones.
# Modifica el llavero de inicio de sesión y abre el cuadro de contraseña de macOS.
set -e

nombre="Grabadora Local"
llavero="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning | grep -q "\"$nombre\""; then
    echo "El certificado \"$nombre\" ya existe."
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT

cat > "$tmp/openssl.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $nombre
[ext]
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
basicConstraints = critical,CA:false
CNF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$tmp/clave.pem" -out "$tmp/cert.pem" -config "$tmp/openssl.cnf"

clave="grabadora-$$"
/usr/bin/openssl pkcs12 -export -inkey "$tmp/clave.pem" -in "$tmp/cert.pem" \
    -out "$tmp/cert.p12" -passout "pass:$clave"

security import "$tmp/cert.p12" -k "$llavero" -P "$clave" -T /usr/bin/codesign

# Abre el cuadro de contraseña de macOS para confiar en el certificado al firmar.
security add-trusted-cert -r trustRoot -p codeSign -k "$llavero" "$tmp/cert.pem"

echo "Listo. Identidades de firma disponibles:"
security find-identity -v -p codesigning
