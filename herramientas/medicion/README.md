# Herramientas de medición de la prueba en vivo

No son parte de la app. Sirven para volver a medir la sincronía y la alineación del cursor después de cambiar la captura o la exportación (ver la sección "Etapa 2" de `docs/resultados-prueba-velocidad.md`).

Compilar (mismo SDK que `build.sh`):

    swiftc -swift-version 5 -O -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macosx15.2 medir.swift -o medir
    swiftc -swift-version 5 -O -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macosx15.2 genvideo.swift -o genvideo

- `genvideo sincro.mp4`: video de 30 s, negro, con destello blanco y pitido de 1 kHz exactamente al comenzar cada segundo. `video.html` lo reproduce en bucle en Chrome (debe estar en la misma carpeta).
- `sincro.html`: destello y pitido cada segundo alineados con la salida de audio que estima Chrome (tiene unos 30 ms de retraso de dibujo propio) y un anillo rojo que sigue al mouse, para comparar con el cursor dibujado en la exportación.
- `medir destellos|tonos|golpes|nivel|cuadros|hoja …`: mide cuándo se ilumina una zona del video, cuándo empiezan los pitidos (filtro adaptado, resiste música de fondo), los golpes (aplausos) y el volumen, y saca cuadros o una hoja de cuadros con su tiempo. `LUMAS=1` imprime el brillo de cada cuadro; `PASO=s` espacia los cuadros de la hoja.
- `analizar.py <carpeta>`: resume una grabación (archivos, desfases contra la pantalla, destellos, sonidos, clics).
- `vigilar.sh <s> notificar|matar|matar-y-abrir`: espera la próxima grabación y, tras `s` segundos (la carpeta nace 3 s antes por la cuenta regresiva), manda una notificación o cierra la app a la fuerza.
- `latencia.swift`: latencia que informa macOS para la salida y la entrada de audio predeterminadas.

Para convertir los tiempos de un archivo crudo a la línea de tiempo de la grabación, súmale `(<pista>Inicio − pantallaInicio)` de `eventos.json`.
