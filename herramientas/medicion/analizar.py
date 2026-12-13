#!/usr/bin/env python3
"""Resume una grabación de la prueba en vivo: archivos, desfases y sincronía (destellos contra pitidos).
uso: analizar.py <carpeta> [umbral_audio]"""
import json, os, re, subprocess, sys, glob

AQUI = os.path.dirname(os.path.abspath(__file__))
MEDIR = os.path.join(AQUI, 'medir')
carpeta = sys.argv[1]
umbral = sys.argv[2] if len(sys.argv) > 2 else '0.3'

def medir(*args):
    r = subprocess.run([MEDIR, *args], capture_output=True, text=True)
    return r.stdout + r.stderr

def tiempos(salida, palabra):
    return [float(m.group(1)) for m in re.finditer(palabra + r'\s+t=([\d.]+)', salida)]

print('== Archivos')
for f in sorted(os.listdir(carpeta)):
    p = os.path.join(carpeta, f)
    print(f'  {f:40s} {os.path.getsize(p):>12,d} B' if os.path.isfile(p) else f'  {f}/')

ruta_ev = os.path.join(carpeta, 'eventos.json')
if not os.path.exists(ruta_ev):
    print('Sin eventos.json'); sys.exit(0)
e = json.load(open(ruta_ev))
p0 = e['pantallaInicio']
print('\n== Eventos')
print(f"  versión {e.get('version')}, fuente {e.get('fuente')}, {e['anchoPixeles']}x{e['altoPixeles']} @{e['escala']}x, duración {e['duracion']:.3f} s")
print(f"  muestras de mouse {len(e['muestras'])}, clics {len(e['clics'])}, desplazamientos {len(e.get('desplazamientos') or [])}")
desf = {}
for clave, archivo in (('camaraInicio', 'camara.mov'), ('appsInicio', 'audio-apps.mov'), ('microfonoInicio', 'microfono.mov')):
    v = e.get(clave)
    if v is not None:
        desf[archivo] = v - p0
        print(f'  {clave:16s} {1000 * (v - p0):+9.1f} ms respecto de la pantalla')
clics = [c['t'] for c in e['clics'] if c.get('baja')]
print('  clics (baja):', ', '.join(f'{t:.3f}' for t in clics) or 'ninguno')

def linea(nombre, ts):
    print(f'  {nombre:24s}', ', '.join(f'{t:.3f}' for t in ts) or 'ninguno')

print('\n== Línea de tiempo de la grabación (segundos desde el primer cuadro de pantalla)')
sal = medir('destellos', os.path.join(carpeta, 'pantalla.mov'))
dest_pant = tiempos(sal, 'destello')
linea('destellos pantalla.mov', dest_pant)
sonidos = {}
for archivo in ('audio-apps.mov', 'microfono.mov'):
    ruta = os.path.join(carpeta, archivo)
    if os.path.exists(ruta) and archivo in desf:
        ts = [t + desf[archivo] for t in tiempos(medir('picos', ruta, umbral), 'sonido')]
        sonidos[archivo] = ts
        linea(f'sonidos {archivo}', ts)

def pares(a, b, nombre_a, nombre_b, tope=0.25):
    difs = []
    for t in a:
        cerca = min(b, key=lambda u: abs(u - t), default=None)
        if cerca is not None and abs(cerca - t) <= tope:
            difs.append(1000 * (cerca - t))
    if difs:
        difs.sort()
        med = difs[len(difs) // 2]
        print(f'  {nombre_b} - {nombre_a}: mediana {med:+.1f} ms, rango {difs[0]:+.1f} a {difs[-1]:+.1f} ms ({len(difs)} pares)')
    else:
        print(f'  {nombre_b} - {nombre_a}: sin pares')

print('\n== Sincronía en los archivos crudos')
if 'audio-apps.mov' in sonidos:
    pares(dest_pant, sonidos['audio-apps.mov'], 'destello', 'pitido apps')
if 'microfono.mov' in sonidos:
    pares(dest_pant, sonidos['microfono.mov'], 'destello', 'sonido micrófono')
    if 'audio-apps.mov' in sonidos:
        otros = [t for t in sonidos['microfono.mov'] if all(abs(t - u) > 0.08 for u in sonidos['audio-apps.mov'])]
        linea('micrófono fuera de pitidos', otros)
pares(clics, dest_pant, 'clic', 'destello pantalla', tope=0.3)

exportados = sorted(glob.glob(os.path.join(carpeta, '*.mp4')), key=os.path.getmtime)
if exportados:
    mp4 = exportados[-1]
    print(f'\n== Exportado: {os.path.basename(mp4)}')
    dest = tiempos(medir('destellos', mp4), 'destello')
    son = tiempos(medir('picos', mp4, umbral), 'sonido')
    linea('destellos', dest)
    linea('sonidos', son)
    pares(dest, son, 'destello', 'sonido')
    pares(dest_pant, dest, 'destello crudo', 'destello exportado')
