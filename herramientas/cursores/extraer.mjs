// Copia el arte de los cursores de la maqueta a datos de la app.
//   node herramientas/cursores/extraer.mjs             escribe Fuentes/Nucleo/DatosCursores.swift
//   node herramientas/cursores/extraer.mjs --comprobar compara con el archivo, sin escribir (sale con 1 si difieren)
//   node herramientas/cursores/extraer.mjs --huella    escribe Pruebas/Datos/cursores-maqueta.json (usa Chrome sin interfaz)
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';

const raiz = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const maqueta = path.join(raiz, 'docs/estilos/maquetas/estilos.html');
const destinoSwift = path.join(raiz, 'Fuentes/Nucleo/DatosCursores.swift');
const destinoHuella = path.join(raiz, 'Pruebas/Datos/cursores-maqueta.json');
const paginaHuella = path.join(raiz, '.build/cursores-huella.html');
const CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

function bloque() {
  const html = fs.readFileSync(maqueta, 'utf8');
  const ini = html.indexOf('/* ---------- 15c.');
  const fin = html.indexOf('const svgCursor');
  if (ini < 0 || fin < ini) throw new Error('No encuentro el bloque 15c en la maqueta');
  return html.slice(ini, fin);
}

function datos(codigo) {
  const familias = vm.runInNewContext(codigo + '\n;FAMILIAS', { Math });
  const r4 = n => Math.round(n * 1e4) / 1e4;
  const dib = (id, d) => ({ id, nombre: d.n, punta: [r4(d.hx), r4(d.hy)], svg: d.inner });
  return {
    formato: 1,
    familias: familias.map(f => ({
      id: f.id, nombre: f.n, descripcion: f.desc, sistema: !!f.formas,
      dibujos: f.formas
        ? Object.entries(f.formas).map(([id, d]) => dib(id, d))
        : f.vars.map(([id, d]) => dib(id, d)),
    })),
  };
}

function archivoSwift(d) {
  const json = JSON.stringify(d, null, 1);
  if (json.includes('"""')) throw new Error('El JSON trae comillas triples');
  return `// Generado por herramientas/cursores/extraer.mjs desde la maqueta (docs/estilos/maquetas/estilos.html)
// el 2026-12-11. Desde esa copia este archivo es la fuente: para sumar una familia o un dibujo se editan
// los datos a mano, sin tocar código. La maqueta queda como referencia y no se mantiene.

enum DatosCursores {
    static let json: String = #"""
${json}
"""#
}
`;
}

// La sombra que dibuja Chrome aquí sale de `envolverSvg` de la maqueta (su feDropShadow, la referencia); en la app es
// `CatalogoCursores.sombra` (dy 1, sigma 0,85, opacidad 0,32). Si una cambia, la otra también.
function huella(codigo, d) {
  const dibujos = d.familias.flatMap(f => f.dibujos.map(x => ({ clave: `${f.id}/${x.id}`, inner: x.svg })));
  const pagina = `<!DOCTYPE html><meta charset="utf-8"><body><pre id="huella">pendiente</pre><script>
${codigo}
const DIBUJOS = ${JSON.stringify(dibujos)};
const L = 64, N = 8, P = L / N;
const salida = {};
function cargar(src) { return new Promise((ok, mal) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => mal(new Error('imagen')); i.src = src; }); }
(async () => {
  try {
    for (const d of DIBUJOS) {
      const img = await cargar('data:image/svg+xml;charset=utf-8,' + encodeURIComponent(envolverSvg(d.inner, L)));
      const c = document.createElement('canvas'); c.width = L; c.height = L;
      const x = c.getContext('2d'); x.drawImage(img, 0, 0, L, L);
      const px = x.getImageData(0, 0, L, L).data;
      const celdas = [];
      for (let cy = 0; cy < N; cy++) for (let cx = 0; cx < N; cx++) {
        let r = 0, g = 0, b = 0, a = 0;
        for (let j = 0; j < P; j++) for (let i = 0; i < P; i++) {
          const k = ((cy * P + j) * L + cx * P + i) * 4, al = px[k + 3] / 255;
          r += px[k] / 255 * al; g += px[k + 1] / 255 * al; b += px[k + 2] / 255 * al; a += al;
        }
        const n = P * P, q = v => Math.round(v / n * 1000) / 1000;
        celdas.push([q(r), q(g), q(b), q(a)]);
      }
      salida[d.clave] = celdas;
    }
    document.getElementById('huella').textContent = JSON.stringify(salida);
  } catch (e) { document.getElementById('huella').textContent = 'ERROR ' + e.message; }
})();
</script>`;
  fs.mkdirSync(path.dirname(paginaHuella), { recursive: true });
  fs.writeFileSync(paginaHuella, pagina);
  const perfil = fs.mkdtempSync(path.join(os.tmpdir(), 'seer-huella-'));
  let r;
  try {
    r = spawnSync(CHROME, ['--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
      '--disable-extensions', '--use-mock-keychain', '--password-store=basic', `--user-data-dir=${perfil}`,
      '--virtual-time-budget=10000', '--dump-dom', 'file://' + paginaHuella],
      { encoding: 'utf8', timeout: 60000, maxBuffer: 64 * 1024 * 1024, stdio: ['ignore', 'pipe', 'ignore'] });
  } finally {
    fs.rmSync(perfil, { recursive: true, force: true });
  }
  if (r.error) throw new Error('Chrome no corrió: ' + r.error.message);
  const m = /<pre id="huella">([\s\S]*?)<\/pre>/.exec(r.stdout || '');
  if (!m) throw new Error('La página no dejó la huella');
  const texto = m[1].replace(/&quot;/g, '"').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>');
  if (!texto.startsWith('{')) throw new Error('La página informó: ' + texto);
  return {
    formato: '8x8 celdas, medias RGBA premultiplicadas 0..1, caja de 32 dibujada a 64 px por Chrome',
    lado: 64, celdas: 8, dibujos: JSON.parse(texto),
  };
}

const modo = process.argv[2];
const codigo = bloque();
const d = datos(codigo);

if (modo === '--comprobar') {
  const actual = fs.existsSync(destinoSwift) ? fs.readFileSync(destinoSwift, 'utf8') : '';
  if (actual === archivoSwift(d)) { console.log('La copia coincide con la maqueta.'); }
  else { console.error('La copia difiere de la maqueta.'); process.exit(1); }
} else if (modo === '--huella') {
  const h = huella(codigo, d);
  const claves = Object.keys(h.dibujos);
  const celdas = new Set(claves.map(k => h.dibujos[k].length));
  fs.writeFileSync(destinoHuella, JSON.stringify(h) + '\n');
  console.log(`Huella escrita: ${claves.length} dibujos, celdas por dibujo: ${[...celdas].join(',')}`);
  const c = h.dibujos['clasico/flecha'][1 * 8 + 2];
  console.log(`clasico/flecha, celda fila 2 columna 2 (bajo la punta en 17,10 px): [${c.join(', ')}] alfa ${c[3] > 0.3 ? 'mayor' : 'NO mayor'} que 0,3`);
} else if (modo === undefined) {
  fs.writeFileSync(destinoSwift, archivoSwift(d));
  const n = d.familias.reduce((s, f) => s + f.dibujos.length, 0);
  console.log(`Escrito ${path.relative(raiz, destinoSwift)}: ${d.familias.length} familias, ${n} dibujos`);
} else {
  console.error('Modo desconocido: ' + modo); process.exit(2);
}
