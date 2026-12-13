#!/bin/bash
# Espera a que empiece una grabación nueva (aparece una carpeta con .grabando) y, tras N segundos, hace una acción.
#   vigilar.sh <segundos> notificar|matar
# La carpeta nace al apretar Grabar, antes de la cuenta regresiva de 3 s: súmalos a los segundos.
raiz="$HOME/Movies/Seer"
antes=$(ls -1 "$raiz" 2>/dev/null | sort)
limite=$((SECONDS + 1800))
while [ $SECONDS -lt $limite ]; do
    for d in "$raiz"/*/; do
        n=$(basename "$d")
        if [ -e "$d.grabando" ] && ! grep -qxF "$n" <<< "$antes"; then
            echo "empezó: $n ($(date +%T))"
            sleep "$1"
            case "$2" in
                notificar) osascript -e 'display notification "Esta notificación no debe salir en el video" with title "Prueba de la grabadora"' ;;
                matar) pkill -9 -x Seer ;;
                matar-y-abrir) pkill -9 -x Seer; sleep 3; open -a /Applications/Seer.app ;;
            esac
            echo "hecho: $2 a los $1 s ($(date +%T))"
            exit 0
        fi
    done
    sleep 0.2
done
echo "nadie empezó a grabar en 30 minutos"
