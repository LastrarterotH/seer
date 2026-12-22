import Foundation
import CoreGraphics

private func clic(_ t: Double) -> Clic { Clic(t: t, x: 800, y: 500, boton: .izquierdo, baja: true) }
private func clicEn(_ t: Double, _ x: Double, _ y: Double) -> Clic { Clic(t: t, x: x, y: y, boton: .izquierdo, baja: true) }
private func b(_ i: Double, _ f: Double) -> BloqueZoom { BloqueZoom(inicio: i, fin: f, nivel: 2, modo: .sigueMouse) }
private func bloques(_ ts: [Double]) -> [BloqueZoom] { zoomsAutomaticos(clics: ts.map(clic), duracion: 60) }

private let areaZoom = CGSize(width: 1600, height: 1000)
private func quieta(_ x: Double, _ y: Double) -> PistaMouse {
    PistaMouse(muestras: [MuestraMouse(t: 0, x: x, y: y, forma: .flecha)])
}
private func enc(_ z: [BloqueZoom], pista: PistaMouse? = nil) -> Encuadre {
    Encuadre(zooms: z, pistaCamara: pista ?? quieta(800, 500), tamanoPuntos: areaZoom)
}
private func fijo(_ i: Double, _ f: Double, _ x: Double, _ y: Double) -> BloqueZoom {
    BloqueZoom(inicio: i, fin: f, nivel: 2, modo: .fijo(centro: CGPoint(x: x, y: y)))
}

func pruebasZoom() {
    prueba("pistaDeZoom usa los empalmes de los eventos") {
        var ev = Eventos(anchoPixeles: 1600, altoPixeles: 1000, escala: 1, duracion: 4, pantallaInicio: 0,
                         muestras: muestrasConEmpalme(), clics: [])
        try esperar(pistaDeZoom(ev).posicion(en: 2.05).x < 900)      // sin empalmes, el zoom viaja
        ev.empalmes = [2]
        let p = pistaDeZoom(ev)
        try cerca(p.posicion(en: 2.0).x, 1000, 0.5); try cerca(p.posicion(en: 2.05).x, 1000, 0.5)
        try cerca(p.posicion(en: 2.05).y, 600, 0.5)
        try cerca(p.posicion(en: 2.01).x, 1000, 1e-9); try cerca(p.posicion(en: 2.2).x, 1000, 1e-9)
    }
    prueba("zoom automático: sin clics no hay zoom") { try igual(zoomsAutomaticos(clics: [], duracion: 60), []) }
    prueba("zoom automático: un clic") { try igual(bloques([10]), [b(9.4, 12.0)]) }
    prueba("zoom automático: clics seguidos se agrupan") { try igual(bloques([10, 12, 14.5]), [b(9.4, 16.5)]) }
    prueba("zoom automático: clics separados") {
        try igual(bloques([10, 20]), [b(9.4, 12.0), b(19.4, 22.0)])
        try igual(bloques([10, 14]), [b(9.4, 12.0), b(13.4, 16.0)])
    }
    prueba("zoom automático: bloques casi pegados se unen") { try igual(bloques([10, 13.5]), [b(9.4, 15.5)]) }
    prueba("zoom automático: bordes del video") {
        try igual(bloques([0.2]), [b(0, 2.2)])
        try igual(bloques([59.5]), [b(58.5, 60)])
    }
    prueba("zoom automático ignora clic derecho y soltar") {
        let cs = [Clic(t: 10, x: 0, y: 0, boton: .derecho, baja: true),
                  Clic(t: 20, x: 0, y: 0, boton: .izquierdo, baja: false)]
        try igual(zoomsAutomaticos(clics: cs, duracion: 60), [])
    }

    prueba("zoom automático: un clic fuera de lo grabado no crea zoom") {
        // Ventana de 656 × 422 pt: el clic de "Parar" cae en la barra de menús, 375 pt más arriba.
        var ev = Eventos(anchoPixeles: 1312, altoPixeles: 844, escala: 2, duracion: 21.3, pantallaInicio: 0, fuente: "ventana: Texto - x",
                         muestras: [], clics: [clicEn(3, 149, 90), clicEn(8, 228, 116), clicEn(17.1, 564, -375)])
        try igual(Proyecto.inicial(eventos: ev).zooms.map(\.inicio), [2.4, 7.4])
        // Al otro lado, a la derecha y abajo (otro monitor u otra ventana), igual; justo en el borde, cuenta.
        ev.clics = [clicEn(2, -1, 90), clicEn(7, 657, 90), clicEn(12, 100, 423), clicEn(18, 656, 422)]
        try igual(Proyecto.inicial(eventos: ev).zooms.map(\.inicio), [17.4])
        // Fuera y dentro seguidos: el de fuera no alarga el zoom del de dentro.
        ev.clics = [clicEn(5, 100, 100), clicEn(7, 100, -20)]
        try igual(Proyecto.inicial(eventos: ev).zooms.map(\.fin), [7])
    }
    prueba("zoom automático: parar desde la barra de menús no crea zoom en pantalla completa") {
        var ev = Eventos(anchoPixeles: 1920, altoPixeles: 1080, escala: 1, duracion: 60, pantallaInicio: 0, fuente: "pantalla",
                         muestras: [], clics: [clicEn(10, 800, 500), clicEn(58.4, 1270, 14)])
        try igual(Proyecto.inicial(eventos: ev).zooms.map(\.inicio), [9.4])
        // El mismo lugar antes del final es un menú que se está mostrando: sí crea zoom.
        ev.clics = [clicEn(30, 60, 14)]
        try igual(Proyecto.inicial(eventos: ev).zooms.map(\.inicio), [29.4])
        // Al final, pero en el contenido: también.
        ev.clics = [clicEn(58.4, 800, 500)]
        try igual(Proyecto.inicial(eventos: ev).zooms.count, 1)
        // En una zona, la parte de arriba es contenido.
        ev.fuente = "zona"; ev.clics = [clicEn(58.4, 800, 14)]
        try igual(Proyecto.inicial(eventos: ev).zooms.count, 1)
    }

    prueba("sin zoom se ve todo") { try igual(enc([]).rect(en: 5), CGRect(x: 0, y: 0, width: 1, height: 1)) }
    prueba("zoom fijo al centro del bloque") {
        try cercaRect(enc([fijo(10, 20, 0.25, 0.5)]).rect(en: 15), CGRect(x: 0, y: 0.25, width: 0.5, height: 0.5))
    }
    prueba("zoom a mitad de la entrada") {
        let e = enc([fijo(10, 20, 0.25, 0.5)])
        try cercaRect(e.rect(en: 10.4), CGRect(x: 0.041667, y: 0.166667, width: 0.666667, height: 0.666667))
        try cercaRect(e.rect(en: 19.6), CGRect(x: 0.041667, y: 0.166667, width: 0.666667, height: 0.666667))
    }
    prueba("el encuadre no se sale de la imagen") {
        try cercaRect(enc([fijo(10, 20, 0.95, 0.05)]).rect(en: 15), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
    }
    prueba("zoom que sigue al mouse") {
        try cercaRect(enc([b(10, 20)], pista: quieta(1200, 250)).rect(en: 15), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
    }
    prueba("mouse fuera del área: el encuadre sigue dentro") {
        let r = enc([b(10, 20)], pista: quieta(-100, 2000)).rect(en: 15)
        try esperar(r.minX >= 0 && r.minY >= 0 && r.maxX <= 1 + 1e-9 && r.maxY <= 1 + 1e-9, "\(r)")
    }
    prueba("bloque corto reparte la transición") {
        try cerca(enc([b(10, 11)]).rect(en: 10.5).width, 0.5, 1e-9)
    }
    prueba("bloques superpuestos: manda el que empieza más tarde") {
        let e = enc([fijo(0, 100, 0.5, 0.5), fijo(10, 20, 0.25, 0.5)])
        try cercaRect(e.rect(en: 15), CGRect(x: 0, y: 0.25, width: 0.5, height: 0.5))
        try cercaRect(e.rect(en: 50), CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
    }

    let ec = Estilo.porDefecto.camara
    let l = CGSize(width: 1920, height: 1080)
    func bc(_ i: Double, _ f: Double, _ p: PosicionCamara) -> BloqueCamara { BloqueCamara(inicio: i, fin: f, posicion: p) }
    prueba("cámara por defecto abajo a la derecha") {
        let d = disposicionCamara(en: 5, bloques: [], estilo: ec, lienzo: l)
        try cercaRect(d.rect, CGRect(x: 1650.4, y: 810.4, width: 237.6, height: 237.6), 1e-9)
        try igual(d.opacidad, 1)
    }
    prueba("cámara en otra esquina, grande y oculta") {
        let si = disposicionCamara(en: 5, bloques: [bc(0, 10, .esquina(.superiorIzquierda))], estilo: ec, lienzo: l)
        try cercaRect(si.rect, CGRect(x: 32, y: 32, width: 237.6, height: 237.6), 1e-9)
        let g = disposicionCamara(en: 5, bloques: [bc(0, 10, .grande)], estilo: ec, lienzo: l)
        try cercaRect(g.rect, CGRect(x: 528, y: 108, width: 864, height: 864), 1e-9)
        var er = ec; er.forma = .redondeado
        let gr = disposicionCamara(en: 5, bloques: [bc(0, 10, .grande)], estilo: er, lienzo: l)
        try cercaRect(gr.rect, CGRect(x: 192, y: 108, width: 1536, height: 864), 1e-9)
        let o = disposicionCamara(en: 5, bloques: [bc(0, 10, .oculta)], estilo: ec, lienzo: l)
        try igual(o.opacidad, 0)
    }
    prueba("transición de cámara de 0,5 s") {
        let a = disposicionCamara(en: 10.25, bloques: [bc(0, 10, .esquina(.inferiorDerecha)), bc(10, 20, .grande)], estilo: ec, lienzo: l)
        let ini = CGRect(x: 1650.4, y: 810.4, width: 237.6, height: 237.6)
        let fin = CGRect(x: 528, y: 108, width: 864, height: 864)
        let medio = CGRect(x: (ini.minX + fin.minX) / 2, y: (ini.minY + fin.minY) / 2,
                           width: (ini.width + fin.width) / 2, height: (ini.height + fin.height) / 2)
        try cercaRect(a.rect, medio, 1e-6)
        try igual(a.opacidad, 1)
        let o = disposicionCamara(en: 10.25, bloques: [bc(0, 10, .oculta), bc(10, 20, .esquina(.inferiorDerecha))], estilo: ec, lienzo: l)
        try cerca(o.opacidad, 0.5, 1e-9)
        try cercaRect(o.rect, ini, 1e-9)
        let z = disposicionCamara(en: 99, bloques: [bc(0, 10, .esquina(.inferiorDerecha)), bc(10, 20, .grande)], estilo: ec, lienzo: l)
        try cercaRect(z.rect, fin, 1e-9)
    }
    prueba("cámara: hueco entre bloques y antes del primero") {
        let bs = [bc(10, 20, .grande), bc(30, 40, .esquina(.superiorIzquierda))]
        let grande = CGRect(x: 528, y: 108, width: 864, height: 864)
        try cercaRect(disposicionCamara(en: 25, bloques: bs, estilo: ec, lienzo: l).rect, grande, 1e-9)
        try cercaRect(disposicionCamara(en: 2, bloques: bs, estilo: ec, lienzo: l).rect, grande, 1e-9)
    }

    prueba("proyecto inicial") {
        var ev = Eventos(anchoPixeles: 3200, altoPixeles: 2000, escala: 2, duracion: 60,
                         pantallaInicio: 0, camaraInicio: nil, muestras: [], clics: [clic(10)])
        let p = Proyecto.inicial(eventos: ev)
        var z = b(9.4, 12.0); z.origen = .automatico
        try igual(p.zooms, [z])
        try igual(p.camara, [])
        ev.camaraInicio = 0
        try igual(Proyecto.inicial(eventos: ev).camara, [bc(0, 0.5, .oculta), bc(0.5, 60, .esquina(.inferiorDerecha))])
        var est = Estilo.porDefecto; est.zoomAutomatico = false
        try igual(Proyecto.inicial(eventos: ev, estilo: est).zooms, [])
    }

    prueba("proyecto inicial: la cámara aparece después de empezar") {
        var ev = Eventos(anchoPixeles: 3200, altoPixeles: 2000, escala: 2, duracion: 10,
                         pantallaInicio: 2, camaraInicio: 3, muestras: [], clics: [])
        try igual(Proyecto.inicial(eventos: ev).camara, [bc(0, 1.5, .oculta), bc(1.5, 10, .esquina(.inferiorDerecha))])
        ev.camaraInicio = 11.5   // desfase 9.5 + 0.5 >= duración
        try igual(Proyecto.inicial(eventos: ev).camara, [bc(0, 10, .oculta)])
        ev.camaraInicio = nil
        try igual(Proyecto.inicial(eventos: ev).camara, [])
        // la transición oculta -> esquina hace aparecer la cámara con fundido
        let bs = Proyecto.inicial(eventos: Eventos(anchoPixeles: 3200, altoPixeles: 2000, escala: 2, duracion: 10,
                                                   pantallaInicio: 0, camaraInicio: 1, muestras: [], clics: [])).camara
        let ec = Estilo.porDefecto.camara, l = CGSize(width: 1920, height: 1080)
        try igual(disposicionCamara(en: 1.0, bloques: bs, estilo: ec, lienzo: l).opacidad, 0)
        let m = disposicionCamara(en: 1.75, bloques: bs, estilo: ec, lienzo: l).opacidad
        try esperar(m > 0 && m < 1, "opacidad intermedia en el fundido")
        try igual(disposicionCamara(en: 3, bloques: bs, estilo: ec, lienzo: l).opacidad, 1)
    }

    prueba("centro al fijar") {
        let ev = Eventos(anchoPixeles: 800, altoPixeles: 800, escala: 2, duracion: 4, pantallaInicio: 0,
                         muestras: [MuestraMouse(t: 0, x: 100, y: 100, forma: .flecha), MuestraMouse(t: 4, x: 300, y: 300, forma: .flecha)],
                         clics: [])
        let area = CGSize(width: 400, height: 400), pista = pistaDeZoom(ev)
        let z = BloqueZoom(inicio: 0, fin: 4, nivel: 2, modo: .sigueMouse)
        let esperado = pista.posicion(en: 2)
        let c = centroAlFijar(z, pista: pista, area: area)
        try cerca(Double(c.x), Double(esperado.x) / 400, 1e-9)
        try cerca(Double(c.y), Double(esperado.y) / 400, 1e-9)
        try esperar(esperado.x > 100 && esperado.x < 300, "la pista se mueve entre las dos muestras")
        // Un mouse fuera del área (otra pantalla) queda dentro de 0…1.
        let fuera = PistaMouse(muestras: [MuestraMouse(t: 0, x: 900, y: -50, forma: .flecha)])
        let f = centroAlFijar(z, pista: fuera, area: area)
        try cerca(Double(f.x), 1, 1e-12)
        try cerca(Double(f.y), 0, 1e-12)
        // Sin muestras, el centro del área en lugar de la esquina.
        let vacio = centroAlFijar(z, pista: PistaMouse(muestras: []), area: area)
        try cerca(Double(vacio.x), 0.5, 1e-12)
        try cerca(Double(vacio.y), 0.5, 1e-12)
        // El mismo zoom, ya fijo en ese centro, da el mismo encuadre que el Motor calcularía sin seguir al mouse.
        var fijo = z
        fijo.modo = .fijo(centro: c)
        let r = Encuadre(zooms: [fijo], pistaCamara: pista, tamanoPuntos: area).rect(en: 2)
        let s = Encuadre(zooms: [z], pistaCamara: pista, tamanoPuntos: area).rect(en: 2)
        try cercaRect(r, s, 1e-9)
    }
}
