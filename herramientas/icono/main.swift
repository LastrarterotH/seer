// Escribe el iconset de la app, o del documento .seer con --documento (PNG) en la carpeta que se le pasa. build.sh lo convierte con iconutil.
// Se compila junto con Fuentes/Nucleo/DibujoMarca.swift y sin -parse-as-library.
import Foundation
import ImageIO
import UniformTypeIdentifiers

let argumentos = Array(CommandLine.arguments.dropFirst())
let documento = argumentos.contains("--documento")
let rutas = argumentos.filter { $0 != "--documento" }
guard rutas.count == 1 else {
    FileHandle.standardError.write(Data("uso: icono <carpeta .iconset> [--documento]\n".utf8))
    exit(2)
}
let carpeta = URL(fileURLWithPath: rutas[0], isDirectory: true)
try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)

let tamanos: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (nombre, lado) in tamanos {
    guard let imagen = documento ? DibujoMarca.iconoDocumento(lado: lado) : DibujoMarca.iconoApp(lado: lado),
          let destino = CGImageDestinationCreateWithURL(carpeta.appendingPathComponent("\(nombre).png") as CFURL,
                                                        UTType.png.identifier as CFString, 1, nil)
    else { FileHandle.standardError.write(Data("no pude dibujar \(nombre)\n".utf8)); exit(1) }
    CGImageDestinationAddImage(destino, imagen, nil)
    guard CGImageDestinationFinalize(destino) else {
        FileHandle.standardError.write(Data("no pude escribir \(nombre)\n".utf8)); exit(1)
    }
}
