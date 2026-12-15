#!/bin/bash
# Control de calidad de la música (diseño 3.8): renderiza cada estilo con varias semillas y largos, mide
# con musica-medir (ffmpeg ebur128 más los controles en Swift) y escribe un resumen por estilo.
#   herramientas/musica/revisar.sh [--rapido|--intermedio|--completo] [--estilo <id>] [--salida <carpeta>] [--listar]
#   --rapido      semillas 1 a 3, con 10, 45 y 120 s (por defecto)
#   --intermedio  la pasada intermedia (decisión 10.2): semillas 1 a 5 con 45, 120 y 600 s, y las semillas 6 a 23
#               más 2654435761 y 4294967295 a 45 s (20 semillas más); las dos grandes porque "Otra versión" da
#               semillas UInt32 cualesquiera. Son 35 renders por estilo, con la memoria a 10 s y a 1 h como en los otros modos
#   --completo  semillas 1 a 5, con 10, 12, 15, 20, 45, 120, 600, 3600 y 7200 s, y las semillas 6 a 55
#               a 45 s (50 semillas más), y la memoria también a 2 h; cerca de 2 h por estilo, con el Mac sin otra carga
#   El comienzo (contra T + 1, T + 10 y T + 60 s) y el determinismo se comprueban solo con las semillas 1 a 5
#   y T de 600 s o menos (decisión 27). La memoria se mide aparte, con /usr/bin/time -l sobre
#   musica-cli … --nada, a 10 s y a 1 h (semilla 1); en --completo también a 2 h, que solo se compara con el
#   techo absoluto de 180 MB (el crecimiento de 10 MB sigue siendo de 10 s a 1 h).
#   --listar    solo muestra los renders y las mediciones que haría, sin hacerlos
#   Cada render lo mide `musica-medir <estilo> <semilla> <segundos>`; con T de 600 s o menos se le suman
#   `--comparar-con T+1 T+10 T+60` (el comienzo) y `--repetir` (otro render entero: el determinismo).
#   Las ventanas de agudos no hacen fallar: el resumen las lista en "Para revisar".
#   La velocidad que anota el barrido es un dato: la carga de la máquina solo suma tiempo, y el veredicto sale de
#   una pasada aparte, herramientas/musica/velocidad.sh --estilo <id> [--completo] [--salida <archivo.jsonl>], que
#   repite hasta 3 veces cada render que baja de 30x y anota la carga. En el resumen, un render bajo 30x con la
#   carga de 1 minuto sobre 2 (o sin carga anotada) queda "sin medir": no falla ni aprueba.
#   Ningún render se guarda en disco: en la carpeta de salida quedan solo las líneas JSON y los resúmenes.
set -e -o pipefail
cd "$(dirname "$0")/../.."

modo=rapido
estilos=()
salida=""
listar=0
while [ $# -gt 0 ]; do
    case "$1" in
        --rapido) modo=rapido; shift ;;
        --intermedio) modo=intermedio; shift ;;
        --completo) modo=completo; shift ;;
        --estilo) [ -n "${2:-}" ] || { echo "falta el estilo después de --estilo"; exit 2; }; estilos+=("$2"); shift 2 ;;
        --salida) [ -n "${2:-}" ] || { echo "falta la carpeta después de --salida"; exit 2; }; salida="$2"; shift 2 ;;
        --listar) listar=1; shift ;;
        *) echo "uso: herramientas/musica/revisar.sh [--rapido|--intermedio|--completo] [--estilo <id>] [--salida <carpeta>] [--listar]"; exit 2 ;;
    esac
done

[ -x /opt/homebrew/bin/ffmpeg ] || { echo "falta ffmpeg en /opt/homebrew/bin/ffmpeg"; exit 1; }

# las herramientas se recompilan si faltan o si cambió algo de lo que las arma
if [ ! -x .build/musica/musica-medir ] || [ ! -x .build/musica/musica-cli ] || \
   [ -n "$(find Fuentes/MotorMusica herramientas/musica Fuentes/Nucleo/Sonoridad.swift -newer .build/musica/musica-medir -print -quit)" ]; then
    herramientas/musica/compilar-motor.sh --herramientas
fi
medir=.build/musica/musica-medir
cli=.build/musica/musica-cli

if [ ${#estilos[@]} -eq 0 ]; then
    while read -r id _; do estilos+=("$id"); done < <("$medir" --catalogo)
fi
[ -n "$salida" ] || salida="${TMPDIR:-/tmp}/seer-musica-calidad/$(date +%Y%m%d-%H%M%S)-$modo"
mkdir -p "$salida"
commit=$(git rev-parse --short HEAD)
[ -z "$(git status --porcelain -- Fuentes/MotorMusica Recursos/Musica herramientas/musica Fuentes/Nucleo/Sonoridad.swift)" ] || commit="$commit con cambios sin commit"

if [ "$modo" = completo ]; then
    semillas=(1 2 3 4 5); largos=(10 12 15 20 45 120 600 3600 7200); extra=$(seq 6 55)
elif [ "$modo" = intermedio ]; then
    semillas=(1 2 3 4 5); largos=(45 120 600); extra="$(seq 6 23) 2654435761 4294967295"
else
    semillas=(1 2 3); largos=(10 45 120); extra=""
fi

# corre una medición o, con --listar, solo la muestra
correr() {
    if [ "$listar" = 1 ]; then echo "$*"; else "$@"; fi
}

for estilo in "${estilos[@]}"; do
    version=$("$medir" --catalogo | awk -v e="$estilo" '$1 == e { print $2 }')
    [ -n "$version" ] || { echo "estilo desconocido: $estilo"; exit 2; }
    lineas="$salida/$estilo-v$version-$modo.jsonl"
    : > "$lineas"
    total=$(( ${#semillas[@]} * ${#largos[@]} + $(echo $extra | wc -w) ))
    n=0
    for s in "${semillas[@]}"; do
        for t in "${largos[@]}"; do
            n=$((n + 1))
            echo "[$estilo $n/$total] semilla $s, $t s" >&2
            if [ "$t" -le 600 ]; then
                correr "$medir" "$estilo" "$s" "$t" --comparar-con $((t + 1)) $((t + 10)) $((t + 60)) --repetir >> "$lineas"
            else
                correr "$medir" "$estilo" "$s" "$t" >> "$lineas"
            fi
        done
    done
    for s in $extra; do
        n=$((n + 1))
        echo "[$estilo $n/$total] semilla $s, 45 s" >&2
        correr "$medir" "$estilo" "$s" 45 >> "$lineas"
    done
    if [ "$listar" = 1 ]; then
        cat "$lineas"; rm -f "${lineas:?}"
        echo "/usr/bin/time -l $cli $estilo 1 10 - --nada"
        echo "/usr/bin/time -l $cli $estilo 1 3600 - --nada"
        [ "$modo" != completo ] || echo "/usr/bin/time -l $cli $estilo 1 7200 - --nada"
        continue
    fi
    puntos_memoria=(10 3600)
    [ "$modo" != completo ] || puntos_memoria+=(7200)
    for t in "${puntos_memoria[@]}"; do
        echo "[$estilo] memoria a $t s" >&2
        tmp="$salida/.memoria-$estilo-$t.txt"
        /usr/bin/time -l "$cli" "$estilo" 1 "$t" - --nada > "$tmp" 2>&1
        rss=$(awk '/maximum resident set size/ { printf "%.1f", $1 / 1e6 }' "$tmp")
        huella=$(awk '/peak memory footprint/ { printf "%.1f", $1 / 1e6 }' "$tmp")
        velocidad=$(sed -n 's/.*(\([0-9]*\)x tiempo real).*/\1/p' "$tmp")
        # Una lectura fallida no pasa por 0 MB: va null y el control de memoria del resumen falla con "no se pudo leer".
        if [ -z "$rss" ]; then
            echo "[$estilo] no se pudo leer la memoria a $t s: el control de memoria falla (salida de time en $tmp)" >&2
            rss=null
        fi
        printf '{"tipo":"memoria","estilo":"%s","version":%s,"semilla":1,"segundos":%s,"rssMB":%s,"huellaMB":%s,"velocidad":%s}\n' \
            "$estilo" "$version" "$t" "$rss" "${huella:-0}" "${velocidad:-0}" >> "$lineas"
        [ "$rss" = null ] || rm -f "${tmp:?}"
    done
    "$medir" --resumen "$lineas" --modo "$modo" --commit "$commit" > "$salida/$estilo-v$version-$modo.md"
    echo "$salida/$estilo-v$version-$modo.md"
done
