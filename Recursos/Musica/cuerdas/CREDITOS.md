# Créditos: cuerdas

- **Banco:** VSCO 2: Community Edition, secciones "susVib" (sostenidas con vibrato) de violín, viola y cello.
- **Autor:** Versilian Studios LLC. / Sam Gossner.
- **Enlace:** https://github.com/sgossner/VSCO-2-CE
- **Licencia:** CC0 1.0 Universal. El Readme pide dar crédito a Versilian Studios / Sam Gossner "where applicable", enlazar la página de VSCO: CE y no vender las muestras sueltas.
- **Qué se modificó:**
  - solo se usó la capa suave (v1) de cada sección;
  - cambio de tono de hasta +-3 semitonos (ffmpeg, asetrate) y remuestreo de 44,1 a 48 kHz con el resampler por defecto de ffmpeg (esta compilación no trae soxr);
  - alineación de ataques entre secciones y mezcla ponderada por registro (cello abajo, viola al medio, violín arriba), una nota cada 3 semitonos de C3 a C6;
  - nivelación suave del vaivén lento de la mezcla (ventana de 0,5 s, corrección máxima +-6 dB, sin tocar el ataque);
  - bucle de unos 4 s con fundido cruzado de 0,6 s dentro de la muestra;
  - recorte desde 2 ms antes del ataque, fundido final de 50 ms, igualación de nivel entre notas y una ganancia única de +18,26 dB;
  - compresión AAC a 160 kbps en .m4a (afconvert).
- **Nota de etiquetas:** los nombres de archivo de VSCO están una octava bajo el tono real (medido por autocorrelación); aquí las notas son MIDI reales.
