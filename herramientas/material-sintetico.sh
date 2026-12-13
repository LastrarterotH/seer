#!/bin/bash
# Genera una carpeta de grabación sintética (pantalla, cámara, micrófono y eventos) para la prueba de velocidad.
# Uso: material-sintetico.sh <carpeta> [segundos=300]
#   SEER=<binario>  el Seer que escribe proyecto.json (por defecto el de /Applications)
#   ESPACIADO=1     la pantalla deja un cuadro de cada 120 con sus tiempos: uno cada 2 s, como una pantalla quieta
#   VOZ=1           en vez del micrófono de 440 Hz, una voz de `say` con ruido de fondo en la primera mitad (microfono.mov) y la
#                   misma voz 20 dB más baja en la segunda (microfono-2.mov, en microfonoSegmentos), más audio-apps.mov (ruido
#                   rosa a -30 dBFS con appsInicio). Para probar Emparejar volumen. `say` escribe a archivo: no suena nada.
set -euo pipefail
carpeta="${1:?uso: material-sintetico.sh <carpeta> [segundos=300]}"
seg="${2:-300}"
seer="${SEER:-/Applications/Seer.app/Contents/MacOS/Seer}"
mkdir -p "$carpeta"

espaciado=()
if [ "${ESPACIADO:-0}" = "1" ]; then
    espaciado=(-vf "select='not(mod(n\,120))'" -fps_mode passthrough)
fi
# ${arr[@]+…}: con set -u, el bash 3.2 de macOS no acepta expandir un arreglo vacío.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "testsrc2=size=3420x2224:rate=60:duration=$seg" \
  ${espaciado[@]+"${espaciado[@]}"} \
  -c:v hevc_videotoolbox -b:v 30M -tag:v hvc1 -pix_fmt yuv420p "$carpeta/pantalla.mov"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "testsrc=size=1280x720:rate=30:duration=$seg" \
  -c:v h264_videotoolbox -b:v 6M -pix_fmt yuv420p "$carpeta/camara.mov"
voz=0
if [ "${VOZ:-0}" = "1" ]; then
    voz=1
    mitad=$(python3 -c "print($seg / 2)")
    frase="Esta es una prueba del volumen de la voz. Habla siempre igual de fuerte, pero el micrófono la graba más bajo en la segunda parte."
    # La voz en un archivo (nunca por los parlantes), repetida hasta cubrir cada mitad, con ruido de fondo bajo en la primera.
    /usr/bin/say -v Mónica -o "$carpeta/voz.aiff" "$frase" 2>/dev/null || /usr/bin/say -o "$carpeta/voz.aiff" "$frase"
    ffmpeg -hide_banner -loglevel error -y -stream_loop -1 -i "$carpeta/voz.aiff" -t "$mitad" -ac 1 -ar 48000 -af "volume=0.9" \
      "$carpeta/voz-a.wav"
    ffmpeg -hide_banner -loglevel error -y -i "$carpeta/voz-a.wav" -f lavfi -i "anoisesrc=color=pink:amplitude=0.004:sample_rate=48000:duration=$mitad" \
      -filter_complex "[0:a][1:a]amix=inputs=2:duration=first:normalize=0[a]" -map "[a]" -c:a aac -b:a 192k "$carpeta/microfono.mov"
    ffmpeg -hide_banner -loglevel error -y -i "$carpeta/voz-a.wav" -af "volume=-20dB" -c:a aac -b:a 192k "$carpeta/microfono-2.mov"
    ffmpeg -hide_banner -loglevel error -y -f lavfi -i "anoisesrc=color=pink:amplitude=0.0316:sample_rate=48000:duration=$seg" \
      -c:a aac -b:a 192k "$carpeta/audio-apps.mov"
    rm -f "$carpeta/voz.aiff" "$carpeta/voz-a.wav"
else
    ffmpeg -hide_banner -loglevel error -y -f lavfi -i "sine=frequency=440:sample_rate=48000:duration=$seg" \
      -c:a aac -b:a 192k "$carpeta/microfono.mov"
fi

python3 - "$carpeta/eventos.json" "$seg" "$voz" <<'PY'
import json, math, sys
ruta, seg, voz = sys.argv[1], float(sys.argv[2]), sys.argv[3] == "1"
muestras, clics = [], []
n = int(seg * 120)
for i in range(n):
    t = i / 120
    forma = "mano" if int(t // 10) % 2 == 1 else "flecha"
    muestras.append({"t": round(t, 4), "x": round(855 + 700 * math.sin(0.7 * t), 2),
                     "y": round(556 + 450 * math.sin(1.1 * t), 2), "forma": forma})
t = 7.0
while t < seg - 0.2:
    for dt, baja in ((0, True), (0.1, False)):
        tt = t + dt
        clics.append({"t": round(tt, 4), "x": round(855 + 700 * math.sin(0.7 * t), 2),
                      "y": round(556 + 450 * math.sin(1.1 * t), 2), "boton": "izquierdo", "baja": baja})
    t += 7
ev = {"version": 1, "anchoPixeles": 3420, "altoPixeles": 2224, "escala": 2, "duracion": seg,
      "pantallaInicio": 1000.0, "camaraInicio": 1000.0, "microfonoInicio": 1000.0,
      "muestras": muestras, "clics": clics}
if voz:
    ev["microfonoSegmentos"] = [{"archivo": "microfono-2.mov", "inicio": 1000.0 + seg / 2}]
    ev["appsInicio"] = 1000.0
json.dump(ev, open(ruta, "w"))
PY

"$seer" --preparar "$carpeta"
