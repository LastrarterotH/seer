#!/bin/bash
# Compila el módulo MotorMusica como biblioteca estática (con -O -wmo) y, si se pide, sus herramientas.
#   herramientas/musica/compilar-motor.sh [sdk] [--herramientas]
# Deja .build/musica/libMotorMusica.a y .build/musica/MotorMusica.swiftmodule; con --herramientas,
# también .build/musica/musica-cli y .build/musica/musica-medir (este con Fuentes/Nucleo/Sonoridad.swift,
# el mismo medidor que usa Seer). Sin SDK, lo busca con el mismo bucle que build.sh.
set -e
cd "$(dirname "$0")/../.."

sdk=""
herramientas=0
for arg in "$@"; do
    case "$arg" in
        --herramientas) herramientas=1 ;;
        *) sdk="$arg" ;;
    esac
done

if [ -z "$sdk" ]; then
    for candidato in MacOSX26.5.sdk MacOSX26.sdk MacOSX15.4.sdk MacOSX.sdk; do
        ruta="/Library/Developer/CommandLineTools/SDKs/$candidato"
        if [ -d "$ruta" ] && echo 'print(1)' | swiftc -sdk "$ruta" -typecheck - >/dev/null 2>&1; then
            sdk="$ruta"; break
        fi
    done
    [ -n "$sdk" ] || { echo "No encontré un SDK de macOS compatible con este compilador."; exit 1; }
fi

mkdir -p .build/musica
echo "Compilando el motor de música con $(basename "$sdk")…"
# shellcheck disable=SC2046
swiftc -swift-version 5 -O -wmo -parse-as-library -module-name MotorMusica \
    -emit-module -emit-module-path .build/musica/MotorMusica.swiftmodule \
    -emit-library -static -o .build/musica/libMotorMusica.a \
    -sdk "$sdk" -target arm64-apple-macosx15.2 \
    $(find Fuentes/MotorMusica -name '*.swift' | sort)

if [ "$herramientas" = 1 ]; then
    echo "Compilando musica-cli…"
    swiftc -swift-version 5 -O -module-name MusicaCLI -sdk "$sdk" -target arm64-apple-macosx15.2 \
        -I .build/musica -L .build/musica -lMotorMusica \
        herramientas/musica/cli/*.swift -o .build/musica/musica-cli
    echo "Compilando musica-medir…"
    swiftc -swift-version 5 -O -module-name MusicaMedir -sdk "$sdk" -target arm64-apple-macosx15.2 \
        -I .build/musica -L .build/musica -lMotorMusica \
        herramientas/musica/medir/*.swift Fuentes/Nucleo/Sonoridad.swift -o .build/musica/musica-medir
fi
