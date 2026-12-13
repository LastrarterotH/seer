# Créditos: vibráfono

- **Banco:** VCSL Vibraphone, Soft Mallets (Versilian Community Sample Library), de Versilian Studios.
- **Fuente:** https://github.com/sgossner/VCSL, carpeta "Idiophones/Struck Idiophones/Vibraphone/Soft Mallets" (commit c1ea7bc).
- **Licencia:** CC0 (dominio público). No exige crédito; se menciona por cortesía.

## Qué se modificó

- Se usaron las capas v1 y v2 de las 11 notas (F3 a E6 reales; los nombres de archivo de VCSL las rotulan F2 a E5, una octava abajo de lo que suenan, y se corrigió en instrumento.json), con la repetición que trae cada una (rr1, y rr2 en C3-v1 y E3-v1, que no tienen rr1).
- Remuestreo de 44,1 a 48 kHz.
- Recorte del silencio inicial (quedan 2 ms antes del ataque), corte de la cola a 6 s como máximo con fundido final de 60 ms, y resta de la componente continua.
- Una sola ganancia para todo el instrumento (+5,62 dB): se conserva la diferencia real entre las dos capas.
- Compresión a AAC estéreo de 144 kbps (.m4a).
