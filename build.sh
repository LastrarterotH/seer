#!/bin/bash
# Compila Seer, la firma y la instala en /Applications.
#   ./build.sh                  compila, firma e instala
#   ./build.sh --local          compila y firma, y deja la app en .build/ sin instalar
#   ./build.sh --firma-suelta   firma sin certificado (se puede combinar con --local)
#
# La firma: macOS guarda los permisos de pantalla, cámara y micrófono atados a quién firmó la app. Con la firma
# suelta ("ad hoc") cada compilación es otra app para macOS, y el permiso de pantalla queda encendido en Ajustes
# pero ya no vale. Por eso Seer se firma con un certificado propio, hecho aquí mismo la primera vez y guardado en
#   ~/Library/Application Support/Seer/firma/
# en un llavero aparte: no toca el llavero de inicio de sesión ni pide contraseña.
# Mientras esa carpeta exista, volver a compilar conserva los permisos. Si se borra, se hace una firma nueva
# y macOS los pide otra vez.
# Si no hay firma propia y en el llavero está el certificado "Grabadora Local" (el de herramientas/certificado.sh),
# se usa ese.
set -e
cd "$(dirname "$0")"

instalar=1
propia=1
for opcion in "$@"; do
    case "$opcion" in
        --local) instalar=0 ;;
        --firma-suelta) propia=0 ;;
        *) echo "No conozco la opción $opcion. Sirven --local y --firma-suelta."; exit 1 ;;
    esac
done

sdk=""
for candidato in MacOSX26.5.sdk MacOSX26.sdk MacOSX15.4.sdk MacOSX.sdk; do
    ruta="/Library/Developer/CommandLineTools/SDKs/$candidato"
    if [ -d "$ruta" ] && echo 'print(1)' | swiftc -sdk "$ruta" -typecheck - >/dev/null 2>&1; then
        sdk="$ruta"; break
    fi
done
[ -n "$sdk" ] || { echo "No encontré un SDK de macOS compatible con este compilador."; exit 1; }

herramientas/musica/compilar-motor.sh "$sdk"

app=".build/Seer.app"
rm -rf "${app:?}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

echo "Compilando con $(basename "$sdk")…"
swiftc -swift-version 5 -O -parse-as-library -sdk "$sdk" -target arm64-apple-macosx15.2 \
    -I .build/musica -L .build/musica -lMotorMusica \
    Fuentes/Nucleo/*.swift Fuentes/App/*.swift \
    -o "$app/Contents/MacOS/Seer"

echo "Dibujando el ícono…"
swiftc -swift-version 5 -sdk "$sdk" -target arm64-apple-macosx15.2 \
    Fuentes/Nucleo/DibujoMarca.swift herramientas/icono/main.swift -o .build/icono
rm -rf .build/Seer.iconset
./.build/icono .build/Seer.iconset
iconutil -c icns .build/Seer.iconset -o "$app/Contents/Resources/Seer.icns"
rm -rf .build/ProyectoSeer.iconset
./.build/icono .build/ProyectoSeer.iconset --documento
iconutil -c icns .build/ProyectoSeer.iconset -o "$app/Contents/Resources/ProyectoSeer.icns"

ditto Recursos/Musica "$app/Contents/Resources/Musica"

# Los idiomas (1.5): español, y en inglés para un Mac en otro idioma. Los textos de la app van en el código (`L(...)`); aquí
# solo los que muestra macOS: los permisos y el nombre del tipo de proyecto. Con las dos carpetas, los paneles del sistema
# (guardar, abrir) también salen en el idioma del Mac.
mkdir -p "$app/Contents/Resources/es.lproj" "$app/Contents/Resources/en.lproj"
cat > "$app/Contents/Resources/es.lproj/InfoPlist.strings" <<'ES'
"NSCameraUsageDescription" = "Seer usa la cámara para grabarte junto a la pantalla.";
"NSMicrophoneUsageDescription" = "Seer usa el micrófono para grabar tu voz.";
"Proyecto de Seer" = "Proyecto de Seer";
ES
cat > "$app/Contents/Resources/en.lproj/InfoPlist.strings" <<'EN'
"NSCameraUsageDescription" = "Seer uses the camera to record you alongside the screen.";
"NSMicrophoneUsageDescription" = "Seer uses the microphone to record your voice.";
"Proyecto de Seer" = "Seer Project";
EN

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Seer</string>
    <key>CFBundleDisplayName</key><string>Seer</string>
    <key>CFBundleExecutable</key><string>Seer</string>
    <key>CFBundleIconFile</key><string>Seer</string>
    <key>CFBundleIdentifier</key><string>local.grabadora-pantalla</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.5.2</string>
    <key>CFBundleVersion</key><string>16</string>
    <key>CFBundleDevelopmentRegion</key><string>es</string>
    <key>CFBundleLocalizations</key><array><string>es</string><string>en</string></array>
    <key>LSMinimumSystemVersion</key><string>15.2</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSCameraUsageDescription</key><string>Seer usa la cámara para grabarte junto a la pantalla.</string>
    <key>NSMicrophoneUsageDescription</key><string>Seer usa el micrófono para grabar tu voz.</string>
    <key>UTExportedTypeDeclarations</key>
    <array><dict>
        <key>UTTypeIdentifier</key><string>local.grabadora-pantalla.proyecto</string>
        <key>UTTypeDescription</key><string>Proyecto de Seer</string>
        <key>UTTypeConformsTo</key><array><string>com.apple.package</string><string>public.composite-content</string></array>
        <key>UTTypeIconFile</key><string>ProyectoSeer</string>
        <key>UTTypeTagSpecification</key><dict>
            <key>public.filename-extension</key><array><string>seer</string></array>
        </dict>
    </dict></array>
    <key>CFBundleDocumentTypes</key>
    <array><dict>
        <key>CFBundleTypeName</key><string>Proyecto de Seer</string>
        <key>CFBundleTypeRole</key><string>Editor</string>
        <key>LSHandlerRank</key><string>Owner</string>
        <key>LSItemContentTypes</key><array><string>local.grabadora-pantalla.proyecto</string></array>
        <key>LSTypeIsPackage</key><true/>
        <key>CFBundleTypeIconFile</key><string>ProyectoSeer</string>
    </dict></array>
</dict>
</plist>
PLIST

# ---------- La firma ----------
firma="$HOME/Library/Application Support/Seer/firma"
llavero="$firma/seer.keychain-db"
identidad="Seer (firma local)"
con=(--sign -)

# Hace el certificado y lo guarda en un llavero propio, sin bloqueo automático y que solo codesign puede usar.
crear_firma() {
    local clave temporal estado=0
    temporal="$(mktemp -d)" || return 1
    {
        mkdir -p "$firma" && chmod 700 "$firma" &&
        clave="$(/usr/bin/openssl rand -hex 24)" &&
        ( umask 077; printf '%s' "$clave" > "$firma/clave" ) &&
        printf '%s\n' '[req]' 'distinguished_name = dn' 'x509_extensions = ext' 'prompt = no' \
            '[dn]' "CN = $identidad" \
            '[ext]' 'basicConstraints = critical,CA:false' 'keyUsage = critical,digitalSignature' \
            'extendedKeyUsage = critical,codeSigning' > "$temporal/cert.cnf" &&
        /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$temporal/cert.cnf" \
            -keyout "$temporal/llave.pem" -out "$temporal/cert.pem" 2>/dev/null &&
        /usr/bin/openssl pkcs12 -export -inkey "$temporal/llave.pem" -in "$temporal/cert.pem" \
            -out "$temporal/id.p12" -passout "pass:$clave" -name "$identidad" &&
        rm -f "$llavero" &&
        security create-keychain -p "$clave" "$llavero" &&
        security set-keychain-settings "$llavero" &&
        security unlock-keychain -p "$clave" "$llavero" &&
        security import "$temporal/id.p12" -k "$llavero" -P "$clave" -T /usr/bin/codesign >/dev/null &&
        security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$clave" "$llavero" >/dev/null
    } || estado=1
    rm -rf "$temporal"
    [ "$estado" = 0 ] || rm -f "$llavero" "$firma/clave"
    return "$estado"
}

# La firma propia que ya existe manda siempre: así una misma máquina firma igual todas las versiones.
if [ "$propia" = 1 ]; then
    if [ ! -f "$llavero" ] || [ ! -f "$firma/clave" ]; then
        if security find-identity -v -p codesigning | grep -q '"Grabadora Local"'; then
            con=(--sign "Grabadora Local")
        else
            echo "Haciendo la firma propia de Seer (solo esta vez)…"
            crear_firma || propia=0
        fi
    fi
    if [ "$propia" = 1 ] && [ "${con[1]}" = "-" ]; then
        if security unlock-keychain -p "$(cat "$firma/clave")" "$llavero" 2>/dev/null; then
            con=(--keychain "$llavero" --sign "$identidad")
        else
            propia=0
        fi
    fi
    [ "$propia" = 1 ] || echo "No se pudo usar la firma propia ($firma)."
fi
[ "$propia" = 1 ] || echo "Firma suelta: macOS pedirá los permisos de nuevo en cada compilación."

# Los atributos extendidos invalidan la firma: se limpian antes. Si firmar o verificar falla, el script se detiene y lo dice.
firmar() {
    local salida
    xattr -cr "$1"
    salida="$(codesign --force --options runtime --entitlements Grabadora.entitlements "${con[@]}" "$1" 2>&1)" \
        || { echo "$salida"; echo "No se pudo firmar $1."; exit 1; }
    codesign --verify --strict --deep "$1" || { echo "La firma de $1 no pasó la verificación."; exit 1; }
}

# Por esto reconoce macOS a la app cuando guarda un permiso.
requisito() { codesign -d -r- "$1" 2>&1 | sed -n 's/^#* *designated => //p'; }

firmar "$app"
echo "Lista: $app"
echo "Firmada como: $(requisito "$app")"

if [ "$instalar" = 0 ]; then exit 0; fi

destino="/Applications"
[ -w "$destino" ] || destino="$HOME/Applications"
mkdir -p "$destino"
antes=""
[ -d "$destino/Seer.app" ] && antes="$(requisito "$destino/Seer.app")"
pkill -x "Seer" 2>/dev/null || true
pkill -x "Grabadora" 2>/dev/null || true
rm -rf "${destino:?}/Seer.app" "${destino:?}/Grabadora.app"
cp -R "$app" "$destino/"
# Copiar puede traer atributos de vuelta: si la firma ya no verifica en su lugar, se firma de nuevo ahí.
codesign --verify --strict --deep "$destino/Seer.app" 2>/dev/null || firmar "$destino/Seer.app"
echo "Instalada en $destino/Seer.app"

# Si la firma no es la de la app que había, para macOS esta es otra app: los permisos anteriores ya no valen,
# y el de pantalla sigue encendido en Ajustes aunque no sirva. Se borran esas anotaciones (solo las de Seer)
# para que macOS los pida como la primera vez.
if [ "$antes" != "$(requisito "$destino/Seer.app")" ]; then
    for permiso in ScreenCapture Camera Microphone; do
        tccutil reset "$permiso" local.grabadora-pantalla >/dev/null 2>&1 || true
    done
    if [ -n "$antes" ]; then
        echo
        echo "Para macOS esta Seer es una app nueva: al usarla te pedirá otra vez los permisos de pantalla, cámara y micrófono."
        if [ "$propia" = 1 ]; then
            echo "Con la firma propia, las próximas compilaciones los conservan."
        else
            echo "Con la firma suelta hay que repetirlo en cada compilación."
        fi
    fi
fi
