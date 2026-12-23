# Seer

Grabadora y editor de pantalla nativa para Mac, escrita en Swift.
Graba la pantalla, el mouse, la voz y la cámara por separado, y después te deja editar el resultado y exportarlo a video.
Vive en la barra de menús. Su frase: "Ve lo que haces. Muestra lo que sabes."

**Página del proyecto:** https://lastrarteroth.github.io/seer/

[![Tráiler de Seer: 50 segundos, con música. Haz clic para verlo en la página del proyecto.](docs/img/trailer.jpg)](https://lastrarteroth.github.io/seer/#trailer)

**Hecho con Claude.** El diseño, el código y las pruebas los hizo Claude (Anthropic) en Claude Code, a partir de pedidos en lenguaje corriente. No es un producto de Anthropic ni cuenta con su respaldo.

**Autoría.** Seer se escribió desde cero, sin ingeniería inversa de ningún otro programa.
Dirección del software: Luis Lastra. Desarrollo: Claude (Anthropic).

**Gratis y abierta.** Seer es gratis y su código está a la vista: cualquiera puede ver cómo funciona por dentro.

## Instalar

### Descargarla (lo más simple)

Necesitas un Mac con chip de Apple (M1 o posterior) y macOS 15.2 o posterior. Para revisarlo: menú Apple > Acerca de esta Mac.

1. Descarga **[Seer.zip](https://github.com/LastrarterotH/seer/releases/latest/download/Seer.zip)**, la última versión (unos 13 MB).
2. Abre el archivo descargado: se descomprime solo y aparece **Seer**.
3. Arrastra **Seer** a la carpeta **Aplicaciones**.
4. Ábrela con doble clic. La primera vez, macOS la bloquea con un aviso que dice que Apple no pudo verificarla. Aprieta **"Listo"** (no la envíes a la Papelera).
5. Abre **Ajustes del Sistema > Privacidad y seguridad** y baja hasta la sección **Seguridad**. Ahí aparece un aviso sobre Seer: aprieta **"Abrir igualmente"** y confirma con tu contraseña o Touch ID.
6. Si vuelve a aparecer el aviso, aprieta **"Abrir igualmente"** otra vez. Seer queda en la barra de menús, arriba a la derecha, con su ícono de ojo, y la primera vez muestra una bienvenida.
7. Abre el panel desde el ícono. Para grabar, macOS te pide el permiso de **Grabación de pantalla**: actívalo y deja que Seer se reabra (el panel te ofrece hacerlo). El micrófono y la cámara los pide solo cuando los uses.

Los pasos 4 a 6 se hacen una sola vez: después se abre con doble clic. macOS los pide porque Seer no está notarizada por Apple, algo que requiere una cuenta pagada de desarrollador.

**Para actualizar:** cierra Seer (ícono del ojo > Salir), descarga el Seer.zip nuevo y reemplaza la app en Aplicaciones. Tus grabaciones y tus estilos se conservan. macOS puede volver a pedir "Abrir igualmente" (pasos 4 a 6).

**Si vienes de la 1.2 o de una anterior:** desde la 1.3 Seer lleva otra firma, y macOS deja de reconocer el permiso de pantalla que le habías dado, aunque lo siga mostrando encendido. Se arregla una sola vez: en **Ajustes del Sistema > Privacidad y seguridad > Grabación de pantalla y audio del sistema**, elige Seer en la lista, quítala con el botón **"−"** y agrégala de nuevo con **"+"**. Las versiones siguientes ya no lo piden.

**Para enterarte de versiones nuevas:** en GitHub, aprieta "Watch", elige "Custom" y marca "Releases". Te llega un correo con cada versión publicada y lo que cambió.

### Compilarla tú

```
git clone https://github.com/LastrarterotH/seer.git
cd seer
./build.sh                    # compila, firma e instala en /Applications
```

Necesita lo mismo de arriba más las herramientas de línea de comandos de Apple (`xcode-select --install`). No necesita Xcode.

**Sobre la firma.** macOS recuerda los permisos de pantalla, cámara y micrófono según quién firmó la app.
La primera vez, `build.sh` crea un certificado de firma propio de tu Mac y lo guarda en `~/Library/Application Support/Seer/firma/`, en un llavero aparte: no toca tu llavero de inicio de sesión ni pide contraseña.
Con él, volver a compilar conserva los permisos. Si borras esa carpeta, se crea otra firma y macOS los pide de nuevo.
Con `./build.sh --firma-suelta` la app queda con firma ad hoc, y los permisos se piden en cada compilación.
Si no hay firma propia y ya tenías el certificado "Grabadora Local" de `herramientas/certificado.sh`, `build.sh` sigue usando ese.

**Para actualizar:** en la carpeta donde clonaste el código, corre `git pull` y `./build.sh`. Tus grabaciones y tus estilos se conservan.

## Usarla

1. Abre **Seer** (queda en `/Applications`). No tiene ventana principal: aparece su ícono en la barra de menús, y la primera vez, una bienvenida.
2. Abre el panel desde el ícono y elige qué grabar: la pantalla, una ventana o una zona.
3. Decide si grabas la voz (micrófono), el audio de la computadora o de ciertas apps, y la cámara.
4. Empieza con el botón del panel o con el atajo global (`⌘⇧2` por defecto; en Ajustes puedes elegir `⌥⌘R` o `⌃⌘R`). Hay una cuenta regresiva.
5. Para detener, usa el mismo atajo o el panel. Para pausar y reanudar mientras grabas, usa `⌥⌘P` (se puede cambiar en Ajustes) o el botón Pausar del panel: lo que pasa en la pausa no queda en el video. Si no te gustó cómo salió, "Descartar grabación" la envía a la Papelera sin guardarla. Para dejar un marcador en un momento importante, usa `⌥⌘M` (también se cambia en Ajustes); en pausa no hace nada.
   Al grabar la pantalla o una zona, los íconos del escritorio no salen en el video, pero en tu pantalla siguen ahí. Puedes cambiarlo en Ajustes con "Ocultar los íconos del escritorio" (en el modo ventana no aplica).
6. Al detener, Seer te pide el nombre y la carpeta del proyecto (si cancelas, te pregunta si la descartas o la conservas) y la grabación se abre en el editor. Las anteriores están en la ventana Grabaciones, también las que guardaste en otras carpetas.
7. Elige un estilo, ajusta lo que quieras y usa "Exportar".

## Permisos

Seer pide solo lo que usa:

- **Grabación de pantalla:** obligatorio. Después de darlo, macOS exige reabrir la app (el panel te ofrece hacerlo).
- **Micrófono:** solo si grabas tu voz.
- **Cámara:** solo si grabas tu cámara.

**Nunca pide** Accesibilidad ni Monitoreo de entrada. El atajo global y el registro del mouse funcionan sin ellos.
**Internet:** una vez al día Seer le pregunta a GitHub cuál es su última versión, para avisarte si hay una nueva. No envía ningún dato tuyo ni descarga nada por su cuenta. Se apaga en Ajustes > General > "Buscar versiones nuevas". Todo lo demás, subtítulos incluidos, funciona sin internet.
Los permisos están en Ajustes del Sistema > Privacidad y seguridad, y el panel de Seer tiene atajos para llegar ahí.

## Dónde quedan las grabaciones

Al terminar de grabar, Seer te pregunta el nombre y la carpeta del proyecto. Si cancelas, queda en `~/Movies/Seer` (Películas/Seer) con el nombre de la fecha, y esa es también la carpeta que puedes cambiar en Ajustes. Si prefieres que no pregunte, apaga "Preguntar nombre y carpeta al terminar de grabar" en Ajustes. Hay un proyecto `.seer` por grabación.
Haz doble clic en un `.seer` para abrirlo en el editor. Cada proyecto guarda `pantalla.mov`, `camara.mov` (si grabaste cámara), `eventos.json` (mouse y clics) y `proyecto.json` (tu edición).
Como la pantalla, el cursor y la cámara se guardan por separado, puedes cambiar el estilo después sin volver a grabar.

Tus estilos guardados y las imágenes propias que uses de fondo viven en `~/Library/Application Support/Seer`.

Si la app se cierra a mitad de una grabación, al abrirse recupera lo que alcanzó a guardarse.

## El editor

- **Contenido:** cortar, dividir, quitar tramos y cambiar la velocidad, de ×0,5 a ×16, para un pedazo o para un rango marcado. La línea de tiempo muestra el video final: lo cortado desaparece y deja una marca; con un clic la seleccionas y con el clic derecho eliges "Recuperar corte". Las teclas de la fila de abajo también se pueden tocar.
- **Acortar silencios:** acelera ×4 o corta de una vez las pausas de tu voz de más de 1, 1,5 o 3 segundos. Cada pausa queda como un pedazo que puedes recuperar.
- **Fondo y proporción:** colores, degradados, una biblioteca de fondos o una imagen tuya. El video sale en 16:9, en 9:16 o 4:5 para redes, o con la forma de tu pantalla. En 16:9 la grabación ocupa del 50 al 100 % del cuadro; en 9:16 y 4:5 llena el cuadro y el recorte sigue al mouse, y en 9:16 con cámara puedes dejar la pantalla arriba y la cámara abajo.
- **Cursor:** tamaño, forma, efecto de clic, suavizado, ocultarlo o volverlo al punto de partida al final.
- **Cámara:** su lugar y su forma sobre la pantalla.
- **Zoom:** bloques de zoom que siguen al mouse, con zooms automáticos alrededor de los clics. Con el clic derecho en la fila de zoom, "Agregar zoom aquí". Arrastra un recuadro en la barra o usa ⇧ + clic para elegir varios y quitarlos o desactivarlos juntos.
- **Tapar:** oculta lo que no debe verse (un correo, una contraseña) con desenfoque, pixelado o color liso. Arrastra de lado en la barra Tapar o presiona `T`, y pon el recuadro encima.
- **Subtítulos:** "Generar subtítulos" transcribe tu voz en el Mac, sin internet (necesita macOS 26). Los corriges, eliges su estilo y al exportar decides si van en el video, en un archivo .srt o en los dos.
- **Audio y música:** limpiar la voz, emparejar el volumen, silenciar tramos y música de fondo opcional, con seis estilos. La música tiene su propia pista: tira de su línea para subirle o bajarle el volumen, divídela con `C` para cambiar solo una parte y decide cuánto tarda en entrar y en salir.
- **Estilos:** guarda una combinación y úsala en la próxima grabación.
- **Marcadores:** los momentos que marcaste con `⌥⌘M` aparecen como banderitas en la regla de la línea de tiempo: un clic te lleva ahí y puedes borrarlos. La hoja de Exportar copia con ellos la lista de capítulos para la descripción de YouTube, con los tiempos del video final (YouTube pide al menos tres, de 10 segundos o más).
- **Exportar:** video MP4 en H.264 o HEVC, en 1080p, 1440p u Original (el tamaño de la grabación, hasta 4K), a 30 o 60 cuadros por segundo; en 9:16, 1080 × 1920 o 1440 × 2560. También desde el menú Archivo (⌘E), que trae además Mostrar en el Finder y Enviar a la Papelera. Si grabaste en una pantalla sin Retina, Original exporta al doble: el texto se ve nítido aunque el reproductor agrande el video, a cambio de un archivo más pesado. El deslizador de Tamaño (pestaña Fondo) tiene una marca de tamaño real: con el Tamaño ahí, la hoja de Exportar abre en 1080p (o en 1440p si la grabación no cabe) y la grabación sale sin agrandarse ni achicarse, que es como mejor se lee el texto a pantalla completa. La hoja dice cuánto puede pesar el video como mucho ("hasta"): una pantalla con texto quieto suele pesar bastante menos. Al exportar, Seer te pregunta el nombre y la carpeta cada vez. macOS pregunta antes de reemplazar un archivo que ya existe, y Seer nunca lo hace por su cuenta. El video no queda dentro del proyecto, y el Finder se abre con él seleccionado.

## Desde la terminal

Sin opciones, Seer abre la barra de menús. Con opciones, trabaja sin interfaz:

```
Seer --grabar <proyecto.seer> [--segundos N | --hasta-parar] [--sin-camara]
     [--audio ninguno|sistema|<bundle,bundle>] [--microfono ninguno|predeterminado|<id>]
     [--zona x,y,ancho,alto] [--fps 30|60]
Seer --parar                  # detiene la grabación en curso
Seer --exportar <proyecto.seer> [--salida <mp4>] [--hevc] [--fps 30|60] [--4k | --original]
Seer --cuadro <carpeta> <segundo> <png>   # guarda un cuadro compuesto
Seer --dispositivos           # cámaras, micrófonos y apps abiertas con su id
Seer --preparar <carpeta>     # escribe un proyecto.json inicial
Seer --recuperar <carpeta>    # reconstruye eventos y proyecto de una grabación cortada
```

Sin `--salida`, `--exportar` sigue la misma regla que la app (carpeta "Videos exportados", nombre del proyecto), pero toma el primer nombre libre y nunca reemplaza un video anterior; no abre el Finder e imprime la ruta del video.

El ejecutable está en `/Applications/Seer.app/Contents/MacOS/Seer`.
`--grabar` agrega la extensión `.seer` si falta. Para `--grabar`, lánzalo con `open -n -W -a /Applications/Seer.app --args --grabar …`, así macOS le da el permiso de pantalla a la app.

## Desarrollo

```
./probar.sh        # 1178 pruebas del núcleo
./build.sh         # compila, firma e instala en /Applications
./build.sh --local # compila en .build/ sin instalar
```

- `Fuentes/Nucleo`: lógica sin interfaz (captura, modelos, edición, zoom, exportador, estilos).
- `Fuentes/App`: la barra de menús, el panel y el editor, en SwiftUI y AppKit.
- `Fuentes/MotorMusica`: el motor de la música de fondo.
- `Pruebas`: las pruebas del núcleo. `herramientas`: ícono, cursores y utilidades de build.
- Swift con las Command Line Tools, sin Xcode. `build.sh` elige un SDK compatible con el compilador.

## Licencia

El código usa la licencia [0BSD](LICENSE) (Zero-Clause BSD): haz con él lo que quieras, sin pedir permiso ni nombrar a nadie.

**La excepción es la música.** Las muestras de instrumentos de `Recursos/Musica` no son de este proyecto: son de terceros y conservan su licencia.
El piano eléctrico (jRhodes3d, de Jeff Learman) es CC BY 4.0, y sus muestras modificadas también se ofrecen bajo CC BY-SA 4.0.
Los demás instrumentos son CC0 según su archivo de créditos.
El detalle de autoría, licencias y modificaciones está en [Recursos/Musica/CREDITOS.md](Recursos/Musica/CREDITOS.md).

## Lo que no hace (todavía)

- Funcionar en Macs con Intel ni en macOS anteriores a 15.2.
- Exportar a otro formato que no sea MP4 (H.264 o HEVC).
- Abrirse sin el paso de "Abrir igualmente" la primera vez: no está notarizada por Apple.
