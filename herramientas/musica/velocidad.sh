#!/bin/bash
# Velocidad del render de un estilo, aparte del barrido (diseño 3.8). La carga de la máquina solo suma tiempo,
# así que el veredicto sale de esta pasada y no de la velocidad que anota revisar.sh: se corre
# `musica-cli <estilo> <semilla> <segundos> - --nada` y, si un render baja de 30x, se repite hasta 3 veces,
# anotando la carga de 1 minuto antes y después de cada intento. Verde si todos llegan a 30x en algún intento.
#   herramientas/musica/velocidad.sh --estilo <id> [--completo] [--salida <archivo.jsonl>]
#   --completo  los 95 renders del barrido completo (semillas 1 a 5 con 10, 12, 15, 20, 45, 120, 600, 3600 y
#               7200 s, y las semillas 6 a 55 a 45 s); sin él, semillas 1 a 3 con 10, 45 y 120 s
#   Una línea JSON por intento: semilla, segundos, intento, renderS, velocidad, cargaAntes, cargaDespues.
set -u
cd "$(dirname "$0")/../.."

estilo=""
completo=0
salida=""
while [ $# -gt 0 ]; do
    case "$1" in
        --estilo) [ -n "${2:-}" ] || { echo "falta el estilo después de --estilo"; exit 2; }; estilo="$2"; shift 2 ;;
        --completo) completo=1; shift ;;
        --salida) [ -n "${2:-}" ] || { echo "falta el archivo después de --salida"; exit 2; }; salida="$2"; shift 2 ;;
        *) echo "uso: herramientas/musica/velocidad.sh --estilo <id> [--completo] [--salida <archivo.jsonl>]"; exit 2 ;;
    esac
done
[ -n "$estilo" ] || { echo "falta --estilo <id>"; exit 2; }
cli=.build/musica/musica-cli
[ -x "$cli" ] || herramientas/musica/compilar-motor.sh --herramientas
[ -n "$salida" ] || salida="${TMPDIR:-/tmp}/seer-musica-calidad/velocidad-$estilo-$(date +%Y%m%d-%H%M%S).jsonl"
mkdir -p "$(dirname "$salida")"
: > "$salida"

lista=()
if [ "$completo" = 1 ]; then
    for s in 1 2 3 4 5; do for t in 10 12 15 20 45 120 600 3600 7200; do lista+=("$s:$t"); done; done
    for s in $(seq 6 55); do lista+=("$s:45"); done
else
    for s in 1 2 3; do for t in 10 45 120; do lista+=("$s:$t"); done; done
fi

# Veredicto: de cada render cuenta su mejor intento; una velocidad null (musica-cli no la entregó) falla.
veredicto() {
    awk -v total="$2" '
        { k = $0; sub(/.*"semilla":/, "", k); sub(/,.*/, "", k)
          t = $0; sub(/.*"segundos":/, "", t); sub(/,.*/, "", t); k = k ":" t
          v = $0; sub(/.*"velocidad":/, "", v); sub(/,.*/, "", v)
          if (v == "null") { if (!(k in mejor)) mejor[k] = -1; next }
          if (!(k in mejor) || v + 0 > mejor[k]) mejor[k] = v + 0 }
        END { n = 0; ok = 0; nulos = 0; mn = 1e9; mx = 0
              for (k in mejor) { n++; if (mejor[k] < 0) { nulos++; continue }
                  if (mejor[k] >= 30) ok++; if (mejor[k] < mn) mn = mejor[k]; if (mejor[k] > mx) mx = mejor[k] }
              mnt = sprintf("%.1f", (mn == 1e9 ? 0 : mn)); mxt = sprintf("%.1f", mx); gsub(/\./, ",", mnt); gsub(/\./, ",", mxt)
              if (nulos > 0) alcance = " (solo de los renders con velocidad)"; else alcance = ""
              printf "%d de %d renders llegaron a 30x o más; mínima %sx, máxima %sx%s", ok, total, mnt, mxt, alcance
              if (nulos > 0) printf "; %d sin velocidad (musica-cli no la entregó), cuentan como falla", nulos
              if (ok == total + 0) print ". Veredicto: verde."; else print ". Veredicto: rojo." }' "$1" >&2
}

total=${#lista[@]}
n=0
for par in "${lista[@]}"; do
    s=${par%%:*}; t=${par##*:}; n=$((n + 1))
    for intento in 1 2 3; do
        antes=$(sysctl -n vm.loadavg | awk '{print $2}')
        linea=$("$cli" "$estilo" "$s" "$t" - --nada 2>&1 | grep -m1 '^render')
        despues=$(sysctl -n vm.loadavg | awk '{print $2}')
        rs=$(echo "$linea" | sed -n 's/^render \([0-9.]*\) s para \([0-9.]*\) s.*/\1/p')
        as=$(echo "$linea" | sed -n 's/^render \([0-9.]*\) s para \([0-9.]*\) s.*/\2/p')
        v=$(awk -v r="$rs" -v a="$as" 'BEGIN{ if (r>0) printf "%.1f", a/r; else print "null" }')
        printf '{"semilla":%s,"segundos":%s,"intento":%s,"renderS":%s,"velocidad":%s,"cargaAntes":%s,"cargaDespues":%s}\n' \
            "$s" "$t" "$intento" "${rs:-null}" "$v" "$antes" "$despues" >> "$salida"
        echo "[$estilo $n/$total] semilla $s, $t s, intento $intento: ${v}x (carga $antes a $despues)" >&2
        [ "$(awk -v v="$v" 'BEGIN{ print (v+0 >= 30) ? 1 : 0 }')" = 1 ] && break
    done
done
echo "$salida"
veredicto "$salida" "$total"
