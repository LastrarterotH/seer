#!/bin/bash
# Compila el núcleo junto con las pruebas y las corre. Sale con 0 solo si todo pasa.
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

# El motor de música solo se recompila si falta la biblioteca o si algo cambió en él.
if [ ! -f .build/musica/libMotorMusica.a ] || [ -n "$(find Fuentes/MotorMusica herramientas/musica/compilar-motor.sh -newer .build/musica/libMotorMusica.a -print -quit)" ]; then
    herramientas/musica/compilar-motor.sh "$sdk"
fi

mkdir -p .build
swiftc -swift-version 5 -sdk "$sdk" -target arm64-apple-macosx15.2 \
    -I .build/musica -L .build/musica -lMotorMusica \
    Fuentes/Nucleo/*.swift Pruebas/*.swift -o .build/pruebas
./.build/pruebas
