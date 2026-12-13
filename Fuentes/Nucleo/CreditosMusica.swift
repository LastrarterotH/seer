import Foundation

/// Un banco de muestras de `Recursos/Musica` con su autoría y su licencia.
struct BancoMusica: Equatable {
    let carpeta: String
    let nombre: String
    let autor: String
    let licencia: String
    let enlace: String?
}

/// Los créditos de los instrumentos de la música de fondo (diseño 3.7).
enum CreditosMusica {
    /// Las licencias que Seer acepta para sus bancos.
    static let licenciasPermitidas = ["CC0", "CC BY 4.0"]

    /// Las seis carpetas de `Recursos/Musica`.
    static let bancos: [BancoMusica] = [
        BancoMusica(carpeta: "rhodes", nombre: "jRhodes3d", autor: "Jeff Learman", licencia: "CC BY 4.0",
                    enlace: "https://github.com/sfzinstruments/jlearman.jRhodes3d"),
        BancoMusica(carpeta: "piano", nombre: "Upright Piano KW", autor: "FreePats", licencia: "CC0", enlace: nil),
        BancoMusica(carpeta: "vibrafono", nombre: "VCSL", autor: "Versilian Studios", licencia: "CC0", enlace: nil),
        BancoMusica(carpeta: "cuerdas", nombre: "VSCO 2: Community Edition", autor: "Versilian Studios y Sam Gossner",
                    licencia: "CC0", enlace: "http://vis.versilstudios.net/vsco-community.html"),
        BancoMusica(carpeta: "bateria", nombre: "Big Rusty Drums", autor: "Karoryfer Samples", licencia: "CC0", enlace: nil),
        BancoMusica(carpeta: "bajo", nombre: "Swagbass", autor: "Karoryfer Samples", licencia: "CC0", enlace: nil),
    ]

    /// El texto de "Acerca de Seer". No promete nada sobre el uso de la música generada: es una decisión abierta (diseño 3.7).
    static let texto: String =
        "Música de fondo. Piano eléctrico: jRhodes3d, de Jeff Learman (https://github.com/sfzinstruments/jlearman.jRhodes3d), "
        + "con licencia CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). "
        + "En Seer, las muestras van recortadas, remuestreadas a 48 kHz y comprimidas, y esas muestras modificadas se ofrecen "
        + "también bajo CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/). "
        + "Piano vertical: Upright Piano KW (FreePats). "
        + "Vibráfono: VCSL, y cuerdas: VSCO 2: Community Edition, de Versilian Studios y Sam Gossner "
        + "(http://vis.versilstudios.net/vsco-community.html). "
        + "Batería: Big Rusty Drums, y bajo: Swagbass, de Karoryfer Samples. "
        + "Estos cinco bancos son de dominio público (CC0)."
}
