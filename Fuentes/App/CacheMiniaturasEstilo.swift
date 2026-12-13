import Foundation
import CoreGraphics

/// Las miniaturas de los estilos guardados (92 × 58 pt a 2x): las dibuja `MiniaturaEstilo` (el propio Motor) fuera del hilo
/// principal y quedan en memoria en un diccionario con tope de 256 (sale la más antigua; una miniatura mide 184 × 116 px,
/// unos 85 KB, así que 256 son unos 22 MB). El tope tiene que quedar muy por encima de los estilos que se ven a la vez: la
/// lista no es perezosa y cada trabajo terminado repinta todas las tarjetas, así que si el tope fuera menor, guardar una
/// expulsaría a otra, esa la volvería a pedir y el ciclo no terminaría. No es un `NSCache` porque este se vacía solo cuando
/// el sistema anda corto de memoria y eso relanzaría los trabajos de la misma forma. La clave es el aspecto del estilo y la
/// carpeta, así que una miniatura no se rehace aunque cambie el nombre ni el orden de la lista. Pedidos y avisos van en el
/// hilo principal. `hechas` sube cada vez que termina un trabajo: `imagen` la lee, así que la vista que pide una miniatura
/// se repinta sola al terminar.
@MainActor @Observable
final class MiniaturasEstilos {
    static let compartidas = MiniaturasEstilos()

    /// Cuántos trabajos han terminado (bien o mal). Lo único observado: lo demás se toca durante el `body`.
    private(set) var hechas = 0

    private static let tope = 256
    @ObservationIgnored private var cache: [String: CGImage] = [:]
    /// Las claves de `cache` por orden de llegada: la primera es la más antigua.
    @ObservationIgnored private var orden: [String] = []
    /// Las que se están haciendo: una miniatura nunca se pide dos veces a la vez.
    @ObservationIgnored private var enCurso: Set<String> = []
    /// Las que no se pudieron hacer: un repintado no relanza el trabajo; solo `reintentarFallidas` las olvida.
    @ObservationIgnored private var fallidas: Set<String> = []

    /// La miniatura de `e`; nil mientras se hace (al terminar sube `hechas` y la vista se repinta) o si ya falló una vez.
    func imagen(_ e: Estilo, carpeta: URL) -> CGImage? {
        _ = hechas
        let clave = Self.clave(e, carpeta)
        guard !fallidas.contains(clave) else { return nil }
        if let lista = cache[clave] { return lista }
        guard enCurso.insert(clave).inserted else { return nil }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let hecha = MiniaturaEstilo.imagen(e, carpeta: carpeta)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let hecha { self.guardar(hecha, clave) } else { self.fallidas.insert(clave) }
                    self.enCurso.remove(clave)
                    self.hechas += 1
                }
            }
        }
        return nil
    }

    /// Olvida las que fallaron, para que se intenten de nuevo. Solo lo llama la pestaña Estilos al aparecer: no en cada
    /// repintado ni al terminar un trabajo, que relanzaría los que fallan sin parar. Si había alguna, sube `hechas` para
    /// que las tarjetas se repinten y vuelvan a pedir su miniatura (el primer `body` ya corrió y las vio como fallidas);
    /// una que vuelve a fallar queda otra vez en `fallidas` y no se pide de nuevo hasta la próxima entrada.
    func reintentarFallidas() {
        guard !fallidas.isEmpty else { return }
        fallidas.removeAll()
        hechas += 1
    }

    /// La misma miniatura, hecha en el momento (para `--dibujar`, que no espera avisos).
    func imagenAhora(_ e: Estilo, carpeta: URL) -> CGImage? {
        let clave = Self.clave(e, carpeta)
        guard !fallidas.contains(clave) else { return nil }
        if let lista = cache[clave] { return lista }
        let hecha = MiniaturaEstilo.imagen(e, carpeta: carpeta)
        if let hecha { guardar(hecha, clave) } else { fallidas.insert(clave) }
        return hecha
    }

    /// Guarda la miniatura; al pasar el tope sale la más antigua.
    private func guardar(_ imagen: CGImage, _ clave: String) {
        if cache.updateValue(imagen, forKey: clave) == nil { orden.append(clave) }
        while orden.count > Self.tope { cache.removeValue(forKey: orden.removeFirst()) }
    }

    /// El aspecto (sin el zoom automático ni el espejo, que la miniatura no usa) y la carpeta.
    private static func clave(_ e: Estilo, _ carpeta: URL) -> String {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.sortedKeys]
        let datos = (try? codificador.encode(Estilo.porDefecto.conAspecto(de: e))) ?? Data()
        return carpeta.path + "|" + String(decoding: datos, as: UTF8.self)
    }
}
