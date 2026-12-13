// Niveles y timbre del lo-fi mixto (calibración de mezcla; la composición no depende de nada de esto).
// Constantes: son los valores con que se calibró la prueba de concepto (y sus huellas).

import Foundation

// Rhodes
let VOL_RHODES: Double = -9.0
let GANANCIA_RHODES: Double = -6
let RANGO_RHODES: Double = 12
let LIBERACION_RHODES: Double = 0.6
let ESCALA_VEL_RHODES: Double = 1.3
let SAT_RHODES: Double = 2.0
let BARRO_RHODES: Double = -7
let FREC_BARRO_RHODES: Double = 300
let PRESENCIA_RHODES: Double = 5
let FREC_PRESENCIA_RHODES: Double = 850
// brillo de la púa (las muestras grabadas suenan más oscuras que el piano FM)
let BRILLO_RHODES: Double = 4
let FREC_BRILLO_RHODES: Double = 2500
let CORTE_RHODES: Double = 7000
let CORTE_INICIAL_RHODES: Double = 280
let CAIDA_RHODES: Double = 7
let AUTOPAN_RHODES: Double = 0.16

// Bajo
let VOL_BAJO: Double = 6.6
let GRAVE_BAJO: Double = 12
let FREC_GRAVE_BAJO: Double = 160
let BARRO_BAJO: Double = -12
let FREC_BARRO_BAJO: Double = 260
let SAT_BAJO: Double = 4
let SAT_GRAVES: Double = 3
// Cola del bajo (Cola.swift): nivel de su pista y cuándo entra (s desde el inicio de la nota)
let VOL_COLA: Double = 0
let ENTRADA_COLA: Double = 1.45
let PLENA_COLA: Double = 1.75
let CAIDA_COLA: Double = 3
// La muestra del bajo se suelta a los CORTE_BAJO s con esta liberación (T60) mientras entra la cola
let CORTE_BAJO: Double = 1.62
let LIBERACION_BAJO: Double = 0.3

// Batería
let SAT_BATERIA: Double = 3
let LP_BATERIA: Double = 8500
let VOL_BOMBO: Double = 8.1
// paso alto del bombo (tres etapas de 12 dB/oct): el retumbe de 30 a 40 Hz
let HP_BOMBO: Double = 56
let ETAPAS_HP_BOMBO: Double = 3
let VOL_CAJA: Double = 9.3
let HP_CAJA: Double = 130
let RANGO_CAJA: Double = 16
let VOL_BARRIDO: Double = 1.8
let DIP_BARRIDO: Double = -8
let VOL_CHARLES: Double = 11.3
let RANGO_CHARLES: Double = 22
let DIP_CHARLES: Double = -4

// Vibráfono
let VOL_VIB: Double = 8.4

// Máster
let GANANCIA_MASTER: Double = 14.2
let BARRO_MASTER: Double = 0
