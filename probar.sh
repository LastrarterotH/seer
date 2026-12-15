#!/bin/bash
# Compila el núcleo junto con las pruebas y las corre. Sale con 0 solo si todo pasa.
set -e
cd "$(dirname "$0")"

# Los plists de pruebas que ya había en Preferencias: la guarda del final solo mira los que aparezcan de más.
previos="$(mktemp)"
trap 'rm -f "$previos"' EXIT
ls ~/Library/Preferences 2>/dev/null | grep '^grabadora-prueba-.*\.plist$' | sort > "$previos" || true

sdk=""
for candidato in MacOSX26.5.sdk MacOSX26.sdk MacOSX15.4.sdk MacOSX.sdk; do
    ruta="/Library/Developer/CommandLineTools/SDKs/$candidato"
    if [ -d "$ruta" ] && echo 'print(1)' | swiftc -sdk "$ruta" -typecheck - >/dev/null 2>&1; then
        sdk="$ruta"; break
    fi
done
[ -n "$sdk" ] || { echo "No encontré un SDK de macOS compatible con este compilador."; exit 1; }

# El motor de música solo se recompila si falta la biblioteca o si algo cambió en él.
if [ ! -f .build/musica/libMotorMusica.a ] || [ -n "$(find Fuentes/MotorMusica herramientas/musica/compilar-motor.sh -newer .build/musica/libMotorMusica.a -print -quit)" ]; then
    herramientas/musica/compilar-motor.sh "$sdk"
fi

mkdir -p .build
swiftc -swift-version 5 -sdk "$sdk" -target arm64-apple-macosx15.2 \
    -I .build/musica -L .build/musica -lMotorMusica \
    Fuentes/Nucleo/*.swift Pruebas/*.swift -o .build/pruebas
# Lo que `cfprefsd` escriba tarde de corridas anteriores queda en .build: se vacía esa carpeta y solo esa.
rm -rf .build/preferencias-de-prueba
estado=0
./.build/pruebas || estado=$?

# cfprefsd escribe tarde: espera un poco y avisa si las pruebas dejaron archivos nuevos. Nunca borra nada.
sleep 1
nuevos="$(ls ~/Library/Preferences 2>/dev/null | grep '^grabadora-prueba-.*\.plist$' | sort | comm -13 "$previos" - || true)"
if [ -n "$nuevos" ]; then
    echo "Quedaron $(echo "$nuevos" | wc -l | tr -d ' ') grabadora-prueba-*.plist nuevos en ~/Library/Preferences: las pruebas tienen que borrar sus dominios."
    echo "$nuevos" | head -5
    exit 1
fi
exit "$estado"
