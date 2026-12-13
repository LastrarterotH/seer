# Créditos: piano

- **Banco:** Upright Piano KW, versión 2022-02-21, un piano vertical Kawai grabado con una Zoom H1 por Gonzalo y Roberto (proyecto FreePats).
- **Fuente:** https://freepats.zenvoid.org/Piano/acoustic-grand-piano.html#UprightKW
- **Licencia:** CC0 (dominio público). No exige crédito; se menciona por cortesía.

## Qué se modificó

- Se usaron las dos capas (vL y vH) y las raíces C3 a C7 (en la capa vH se omiten B4, B5 y B6, que están a un semitono de otra raíz).
- Remuestreo de 44,1 a 48 kHz.
- Recorte del silencio inicial (quedan 2 ms antes del ataque), corte de la cola a 6 s como máximo con fundido final de 60 ms, y resta de la componente continua. No se aplicó reducción de ruido.
- Los bucles del SFZ no se usan: cada muestra suena una vez, tal como fue recortada por los autores.
- Una sola ganancia para todo el instrumento (-3,01 dB). Ojo: las muestras de origen ya vienen normalizadas una por una por los autores, así que las dos capas quedan con el mismo pico.
- Compresión a AAC estéreo de 160 kbps (.m4a).
