#!/bin/bash
# Compila Seer, la firma y la instala en /Applications.
#   ./build.sh            compila e instala
#   ./build.sh --local    compila y deja la app en .build/ sin instalar
set -e
cd "$(dirname "$0")"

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
    <key>CFBundleShortVersionString</key><string>1.1</string>
    <key>CFBundleVersion</key><string>3</string>
    <key>CFBundleDevelopmentRegion</key><string>es</string>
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

if security find-identity -v -p codesigning | grep -q '"Grabadora Local"'; then
    codesign --force --options runtime --entitlements Grabadora.entitlements --sign "Grabadora Local" "$app"
else
    echo "Sin certificado: macOS pedirá los permisos de nuevo en cada versión."
    codesign --force --options runtime --entitlements Grabadora.entitlements --sign - "$app"
fi
echo "Lista: $app"

if [ "$1" = "--local" ]; then exit 0; fi

destino="/Applications"
[ -w "$destino" ] || destino="$HOME/Applications"
mkdir -p "$destino"
pkill -x "Seer" 2>/dev/null || true
pkill -x "Grabadora" 2>/dev/null || true
rm -rf "${destino:?}/Seer.app" "${destino:?}/Grabadora.app"
cp -R "$app" "$destino/"
echo "Instalada en $destino/Seer.app"
