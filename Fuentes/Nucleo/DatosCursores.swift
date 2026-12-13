// Generado por herramientas/cursores/extraer.mjs desde la maqueta (docs/estilos/maquetas/estilos.html)
// el 2026-12-11. Desde esa copia este archivo es la fuente: para sumar una familia o un dibujo se editan
// los datos a mano, sin tocar código. La maqueta queda como referencia y no se mantiene.

enum DatosCursores {
    static let json: String = #"""
{
 "formato": 1,
 "familias": [
  {
   "id": "clasico",
   "nombre": "Clásico",
   "descripcion": "Flecha negra con contorno blanco, como la del Mac. Cambia a mano y a texto según lo que señalas.",
   "sistema": true,
   "dibujos": [
    {
     "id": "flecha",
     "nombre": "Flecha",
     "punta": [
      8.5,
      5
     ],
     "svg": "<g transform=\"translate(8.5 5) scale(1.15)\"><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"#000\"/></g>"
    },
    {
     "id": "mano",
     "nombre": "Mano",
     "punta": [
      13.288,
      3.872
     ],
     "svg": "<g transform=\"translate(5 3.2) scale(1.12)\"><path d=\"M7.3999999999999995,0.6H7.3999999999999995A1.8,1.8 0 0 1 9.2,2.4V12.2A1.8,1.8 0 0 1 7.3999999999999995,14H7.3999999999999995A1.8,1.8 0 0 1 5.6,12.2V2.4A1.8,1.8 0 0 1 7.3999999999999995,0.6Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M10.75,7.6H10.75A1.75,1.75 0 0 1 12.5,9.35V13.25A1.75,1.75 0 0 1 10.75,15H10.75A1.75,1.75 0 0 1 9,13.25V9.35A1.75,1.75 0 0 1 10.75,7.6Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M13.950000000000001,8.8H13.950000000000001A1.65,1.65 0 0 1 15.600000000000001,10.450000000000001V13.950000000000001A1.65,1.65 0 0 1 13.950000000000001,15.600000000000001H13.950000000000001A1.65,1.65 0 0 1 12.3,13.950000000000001V10.450000000000001A1.65,1.65 0 0 1 13.950000000000001,8.8Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M16.9,10.2H16.9A1.5,1.5 0 0 1 18.4,11.7V14.7A1.5,1.5 0 0 1 16.9,16.2H16.9A1.5,1.5 0 0 1 15.4,14.7V11.7A1.5,1.5 0 0 1 16.9,10.2Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M9.2,11.4H14.799999999999999A3.6,3.6 0 0 1 18.4,15V17.2A3.6,3.6 0 0 1 14.799999999999999,20.8H9.2A3.6,3.6 0 0 1 5.6,17.2V15A3.6,3.6 0 0 1 9.2,11.4Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M0.9625494266085544,13.917663025608825L5.362549426608554,18.717663025608825A1.95,1.95 0 0 0 8.237450573391445,16.082336974391172L3.8374505733914455,11.282336974391175A1.95,1.95 0 0 0 0.9625494266085544,13.917663025608825Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M8.4,20H16A1,1 0 0 1 17,21V22A1,1 0 0 1 16,23H8.4A1,1 0 0 1 7.4,22V21A1,1 0 0 1 8.4,20Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M7.3999999999999995,0.6H7.3999999999999995A1.8,1.8 0 0 1 9.2,2.4V12.2A1.8,1.8 0 0 1 7.3999999999999995,14H7.3999999999999995A1.8,1.8 0 0 1 5.6,12.2V2.4A1.8,1.8 0 0 1 7.3999999999999995,0.6Z\" fill=\"#fff\"/><path d=\"M10.75,7.6H10.75A1.75,1.75 0 0 1 12.5,9.35V13.25A1.75,1.75 0 0 1 10.75,15H10.75A1.75,1.75 0 0 1 9,13.25V9.35A1.75,1.75 0 0 1 10.75,7.6Z\" fill=\"#fff\"/><path d=\"M13.950000000000001,8.8H13.950000000000001A1.65,1.65 0 0 1 15.600000000000001,10.450000000000001V13.950000000000001A1.65,1.65 0 0 1 13.950000000000001,15.600000000000001H13.950000000000001A1.65,1.65 0 0 1 12.3,13.950000000000001V10.450000000000001A1.65,1.65 0 0 1 13.950000000000001,8.8Z\" fill=\"#fff\"/><path d=\"M16.9,10.2H16.9A1.5,1.5 0 0 1 18.4,11.7V14.7A1.5,1.5 0 0 1 16.9,16.2H16.9A1.5,1.5 0 0 1 15.4,14.7V11.7A1.5,1.5 0 0 1 16.9,10.2Z\" fill=\"#fff\"/><path d=\"M9.2,11.4H14.799999999999999A3.6,3.6 0 0 1 18.4,15V17.2A3.6,3.6 0 0 1 14.799999999999999,20.8H9.2A3.6,3.6 0 0 1 5.6,17.2V15A3.6,3.6 0 0 1 9.2,11.4Z\" fill=\"#fff\"/><path d=\"M0.9625494266085544,13.917663025608825L5.362549426608554,18.717663025608825A1.95,1.95 0 0 0 8.237450573391445,16.082336974391172L3.8374505733914455,11.282336974391175A1.95,1.95 0 0 0 0.9625494266085544,13.917663025608825Z\" fill=\"#fff\"/><path d=\"M8.4,20H16A1,1 0 0 1 17,21V22A1,1 0 0 1 16,23H8.4A1,1 0 0 1 7.4,22V21A1,1 0 0 1 8.4,20Z\" fill=\"#fff\"/><path d=\"M9.1,9.6V13.6M12.3,10.8V14.4M15.4,12.2V15.2M8.4,20H15.8\" fill=\"none\" stroke=\"#000\" stroke-width=\"0.8\" stroke-linecap=\"round\"/></g>"
    },
    {
     "id": "texto",
     "nombre": "Texto",
     "punta": [
      16,
      16
     ],
     "svg": "<g transform=\"translate(11.5 4) scale(1.0)\"><path d=\"M3.6,1H5.4V23H3.6Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M.8,0H8.2V1.8H.8Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M.8,22.2H8.2V24H.8Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M3.6,1H5.4V23H3.6Z\" fill=\"#000\"/><path d=\"M.8,0H8.2V1.8H.8Z\" fill=\"#000\"/><path d=\"M.8,22.2H8.2V24H.8Z\" fill=\"#000\"/></g>"
    }
   ]
  },
  {
   "id": "blanco",
   "nombre": "Blanco",
   "descripcion": "Flecha blanca con contorno negro. Resalta sobre pantallas oscuras.",
   "sistema": true,
   "dibujos": [
    {
     "id": "flecha",
     "nombre": "Flecha",
     "punta": [
      8.5,
      5
     ],
     "svg": "<g transform=\"translate(8.5 5) scale(1.15)\"><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"#fff\"/></g>"
    },
    {
     "id": "mano",
     "nombre": "Mano",
     "punta": [
      13.288,
      3.872
     ],
     "svg": "<g transform=\"translate(5 3.2) scale(1.12)\"><path d=\"M7.3999999999999995,0.6H7.3999999999999995A1.8,1.8 0 0 1 9.2,2.4V12.2A1.8,1.8 0 0 1 7.3999999999999995,14H7.3999999999999995A1.8,1.8 0 0 1 5.6,12.2V2.4A1.8,1.8 0 0 1 7.3999999999999995,0.6Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M10.75,7.6H10.75A1.75,1.75 0 0 1 12.5,9.35V13.25A1.75,1.75 0 0 1 10.75,15H10.75A1.75,1.75 0 0 1 9,13.25V9.35A1.75,1.75 0 0 1 10.75,7.6Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M13.950000000000001,8.8H13.950000000000001A1.65,1.65 0 0 1 15.600000000000001,10.450000000000001V13.950000000000001A1.65,1.65 0 0 1 13.950000000000001,15.600000000000001H13.950000000000001A1.65,1.65 0 0 1 12.3,13.950000000000001V10.450000000000001A1.65,1.65 0 0 1 13.950000000000001,8.8Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M16.9,10.2H16.9A1.5,1.5 0 0 1 18.4,11.7V14.7A1.5,1.5 0 0 1 16.9,16.2H16.9A1.5,1.5 0 0 1 15.4,14.7V11.7A1.5,1.5 0 0 1 16.9,10.2Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M9.2,11.4H14.799999999999999A3.6,3.6 0 0 1 18.4,15V17.2A3.6,3.6 0 0 1 14.799999999999999,20.8H9.2A3.6,3.6 0 0 1 5.6,17.2V15A3.6,3.6 0 0 1 9.2,11.4Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M0.9625494266085544,13.917663025608825L5.362549426608554,18.717663025608825A1.95,1.95 0 0 0 8.237450573391445,16.082336974391172L3.8374505733914455,11.282336974391175A1.95,1.95 0 0 0 0.9625494266085544,13.917663025608825Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M8.4,20H16A1,1 0 0 1 17,21V22A1,1 0 0 1 16,23H8.4A1,1 0 0 1 7.4,22V21A1,1 0 0 1 8.4,20Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"2.3\" stroke-linejoin=\"round\"/><path d=\"M7.3999999999999995,0.6H7.3999999999999995A1.8,1.8 0 0 1 9.2,2.4V12.2A1.8,1.8 0 0 1 7.3999999999999995,14H7.3999999999999995A1.8,1.8 0 0 1 5.6,12.2V2.4A1.8,1.8 0 0 1 7.3999999999999995,0.6Z\" fill=\"#fff\"/><path d=\"M10.75,7.6H10.75A1.75,1.75 0 0 1 12.5,9.35V13.25A1.75,1.75 0 0 1 10.75,15H10.75A1.75,1.75 0 0 1 9,13.25V9.35A1.75,1.75 0 0 1 10.75,7.6Z\" fill=\"#fff\"/><path d=\"M13.950000000000001,8.8H13.950000000000001A1.65,1.65 0 0 1 15.600000000000001,10.450000000000001V13.950000000000001A1.65,1.65 0 0 1 13.950000000000001,15.600000000000001H13.950000000000001A1.65,1.65 0 0 1 12.3,13.950000000000001V10.450000000000001A1.65,1.65 0 0 1 13.950000000000001,8.8Z\" fill=\"#fff\"/><path d=\"M16.9,10.2H16.9A1.5,1.5 0 0 1 18.4,11.7V14.7A1.5,1.5 0 0 1 16.9,16.2H16.9A1.5,1.5 0 0 1 15.4,14.7V11.7A1.5,1.5 0 0 1 16.9,10.2Z\" fill=\"#fff\"/><path d=\"M9.2,11.4H14.799999999999999A3.6,3.6 0 0 1 18.4,15V17.2A3.6,3.6 0 0 1 14.799999999999999,20.8H9.2A3.6,3.6 0 0 1 5.6,17.2V15A3.6,3.6 0 0 1 9.2,11.4Z\" fill=\"#fff\"/><path d=\"M0.9625494266085544,13.917663025608825L5.362549426608554,18.717663025608825A1.95,1.95 0 0 0 8.237450573391445,16.082336974391172L3.8374505733914455,11.282336974391175A1.95,1.95 0 0 0 0.9625494266085544,13.917663025608825Z\" fill=\"#fff\"/><path d=\"M8.4,20H16A1,1 0 0 1 17,21V22A1,1 0 0 1 16,23H8.4A1,1 0 0 1 7.4,22V21A1,1 0 0 1 8.4,20Z\" fill=\"#fff\"/><path d=\"M9.1,9.6V13.6M12.3,10.8V14.4M15.4,12.2V15.2M8.4,20H15.8\" fill=\"none\" stroke=\"#000\" stroke-width=\"0.8\" stroke-linecap=\"round\"/></g>"
    },
    {
     "id": "texto",
     "nombre": "Texto",
     "punta": [
      16,
      16
     ],
     "svg": "<g transform=\"translate(11.5 4) scale(1.0)\"><path d=\"M3.6,1H5.4V23H3.6Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M.8,0H8.2V1.8H.8Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M.8,22.2H8.2V24H.8Z\" fill=\"none\" stroke=\"#000\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M3.6,1H5.4V23H3.6Z\" fill=\"#fff\"/><path d=\"M.8,0H8.2V1.8H.8Z\" fill=\"#fff\"/><path d=\"M.8,22.2H8.2V24H.8Z\" fill=\"#fff\"/></g>"
    }
   ]
  },
  {
   "id": "tactil",
   "nombre": "Táctil",
   "descripcion": "Un círculo semitransparente, como un dedo en la pantalla. Para demos de apps móviles.",
   "sistema": false,
   "dibujos": [
    {
     "id": "gris",
     "nombre": "Gris",
     "punta": [
      16,
      16
     ],
     "svg": "<path d=\"M6.1,16a9.9,9.9 0 1,0 19.8,0a9.9,9.9 0 1,0 -19.8,0Z\" fill=\"rgba(0,0,0,.16)\"/><path d=\"M7,16a9,9 0 1,0 18,0a9,9 0 1,0 -18,0Z\" fill=\"rgba(118,118,128,.55)\" stroke=\"rgba(255,255,255,.8)\" stroke-width=\"1.2\"/>"
    },
    {
     "id": "claro",
     "nombre": "Claro",
     "punta": [
      16,
      16
     ],
     "svg": "<path d=\"M6.1,16a9.9,9.9 0 1,0 19.8,0a9.9,9.9 0 1,0 -19.8,0Z\" fill=\"rgba(0,0,0,.16)\"/><path d=\"M7,16a9,9 0 1,0 18,0a9,9 0 1,0 -18,0Z\" fill=\"rgba(255,255,255,.62)\" stroke=\"rgba(0,0,0,.28)\" stroke-width=\"1.2\"/>"
    },
    {
     "id": "oscuro",
     "nombre": "Oscuro",
     "punta": [
      16,
      16
     ],
     "svg": "<path d=\"M6.1,16a9.9,9.9 0 1,0 19.8,0a9.9,9.9 0 1,0 -19.8,0Z\" fill=\"rgba(0,0,0,.16)\"/><path d=\"M7,16a9,9 0 1,0 18,0a9,9 0 1,0 -18,0Z\" fill=\"rgba(18,18,22,.5)\" stroke=\"rgba(255,255,255,.62)\" stroke-width=\"1.2\"/>"
    }
   ]
  },
  {
   "id": "tecnomante",
   "nombre": "Tecnomante",
   "descripcion": "Blanco, tinta negra y un detalle rojo: la misma familia del ojo de Seer.",
   "sistema": false,
   "dibujos": [
    {
     "id": "espada",
     "nombre": "Espada",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M0,0L3.5,5V18.4H-3.5V5Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.5000000000000002,21.6H1.5000000000000002A0.7,0.7 0 0 1 2.2,22.3V26.500000000000004A0.7,0.7 0 0 1 1.5000000000000002,27.200000000000003H-1.5000000000000002A0.7,0.7 0 0 1 -2.2,26.500000000000004V22.3A0.7,0.7 0 0 1 -1.5000000000000002,21.6Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-6.4,18.4H6.4A1.6,1.6 0 0 1 8,20V20.199999999999996A1.6,1.6 0 0 1 6.4,21.799999999999997H-6.4A1.6,1.6 0 0 1 -8,20.199999999999996V20A1.6,1.6 0 0 1 -6.4,18.4Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-2.9,28.9a2.9,2.9 0 1,0 5.8,0a2.9,2.9 0 1,0 -5.8,0Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0,0L3.5,5V18.4H-3.5V5Z\" fill=\"#F6F6F9\"/><path d=\"M0,1.6L2.5,5.3V18.4H0Z\" fill=\"#D8DBE2\"/><path d=\"M0,6.2V16.4\" fill=\"none\" stroke=\"#8F95A3\" stroke-width=\"0.8\" stroke-linecap=\"round\"/><path d=\"M0,0L3.5,5V18.4H-3.5V5Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.5000000000000002,21.6H1.5000000000000002A0.7,0.7 0 0 1 2.2,22.3V26.500000000000004A0.7,0.7 0 0 1 1.5000000000000002,27.200000000000003H-1.5000000000000002A0.7,0.7 0 0 1 -2.2,26.500000000000004V22.3A0.7,0.7 0 0 1 -1.5000000000000002,21.6Z\" fill=\"#F6F6F9\"/><path d=\"M-2.2,23.1L2.2,24.3\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.8\" stroke-linecap=\"round\"/><path d=\"M-2.2,25L2.2,26.2\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.8\" stroke-linecap=\"round\"/><path d=\"M-1.5000000000000002,21.6H1.5000000000000002A0.7,0.7 0 0 1 2.2,22.3V26.500000000000004A0.7,0.7 0 0 1 1.5000000000000002,27.200000000000003H-1.5000000000000002A0.7,0.7 0 0 1 -2.2,26.500000000000004V22.3A0.7,0.7 0 0 1 -1.5000000000000002,21.6Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-6.4,18.4H6.4A1.6,1.6 0 0 1 8,20V20.199999999999996A1.6,1.6 0 0 1 6.4,21.799999999999997H-6.4A1.6,1.6 0 0 1 -8,20.199999999999996V20A1.6,1.6 0 0 1 -6.4,18.4Z\" fill=\"#26262D\"/><path d=\"M-6.4,19.4H6.4\" fill=\"none\" stroke=\"#fff\" stroke-width=\"0.65\" stroke-linecap=\"round\" opacity=\"0.35\"/><path d=\"M-6.4,18.4H6.4A1.6,1.6 0 0 1 8,20V20.199999999999996A1.6,1.6 0 0 1 6.4,21.799999999999997H-6.4A1.6,1.6 0 0 1 -8,20.199999999999996V20A1.6,1.6 0 0 1 -6.4,18.4Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-2.9,28.9a2.9,2.9 0 1,0 5.8,0a2.9,2.9 0 1,0 -5.8,0Z\" fill=\"#E5281F\"/><path d=\"M-1.8,28a0.9,0.9 0 1,0 1.8,0a0.9,0.9 0 1,0 -1.8,0Z\" fill=\"#fff\" opacity=\"0.6\"/><path d=\"M-2.9,28.9a2.9,2.9 0 1,0 5.8,0a2.9,2.9 0 1,0 -5.8,0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "varita",
     "nombre": "Varita",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-1.85,4.6L1.85,4.6L2.25,26.6H-2.25Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.8,1.4Q0,-.8 1.8,1.4L1.85,4.8H-1.85Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.3,26.4H1.3A1.2,1.2 0 0 1 2.5,27.599999999999998V29.2A1.2,1.2 0 0 1 1.3,30.4H-1.3A1.2,1.2 0 0 1 -2.5,29.2V27.599999999999998A1.2,1.2 0 0 1 -1.3,26.4Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-6,3.5Q-5.34,6.14 -2.7,6.8Q-5.34,7.46 -6,10.1Q-6.66,7.46 -9.3,6.8Q-6.66,6.14 -6,3.5Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M5.2,8.9Q5.62,10.58 7.300000000000001,11Q5.62,11.42 5.2,13.1Q4.78,11.42 3.1,11Q4.78,10.58 5.2,8.9Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.85,4.6L1.85,4.6L2.25,26.6H-2.25Z\" fill=\"#24242B\"/><path d=\"M-.7,7L-.9,24.6\" fill=\"none\" stroke=\"#fff\" stroke-width=\"0.8\" stroke-linecap=\"round\" opacity=\"0.28\"/><path d=\"M-1.85,4.6L1.85,4.6L2.25,26.6H-2.25Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.8,1.4Q0,-.8 1.8,1.4L1.85,4.8H-1.85Z\" fill=\"#F6F6F9\"/><path d=\"M-1.8,1.4Q0,-.8 1.8,1.4L1.85,4.8H-1.85Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.3,26.4H1.3A1.2,1.2 0 0 1 2.5,27.599999999999998V29.2A1.2,1.2 0 0 1 1.3,30.4H-1.3A1.2,1.2 0 0 1 -2.5,29.2V27.599999999999998A1.2,1.2 0 0 1 -1.3,26.4Z\" fill=\"#F6F6F9\"/><path d=\"M-1.3,26.4H1.3A1.2,1.2 0 0 1 2.5,27.599999999999998V29.2A1.2,1.2 0 0 1 1.3,30.4H-1.3A1.2,1.2 0 0 1 -2.5,29.2V27.599999999999998A1.2,1.2 0 0 1 -1.3,26.4Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-6,3.5Q-5.34,6.14 -2.7,6.8Q-5.34,7.46 -6,10.1Q-6.66,7.46 -9.3,6.8Q-6.66,6.14 -6,3.5Z\" fill=\"#E5281F\"/><path d=\"M-6,3.5Q-5.34,6.14 -2.7,6.8Q-5.34,7.46 -6,10.1Q-6.66,7.46 -9.3,6.8Q-6.66,6.14 -6,3.5Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.15\" stroke-linejoin=\"round\"/><path d=\"M5.2,8.9Q5.62,10.58 7.300000000000001,11Q5.62,11.42 5.2,13.1Q4.78,11.42 3.1,11Q4.78,10.58 5.2,8.9Z\" fill=\"#F6F6F9\"/><path d=\"M5.2,8.9Q5.62,10.58 7.300000000000001,11Q5.62,11.42 5.2,13.1Q4.78,11.42 3.1,11Q4.78,10.58 5.2,8.9Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "baculo",
     "nombre": "Báculo",
     "punta": [
      5.1899,
      5.1899
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-0.8,11.6H0.8A1,1 0 0 1 1.8,12.6V30A1,1 0 0 1 0.8,31H-0.8A1,1 0 0 1 -1.8,30V12.6A1,1 0 0 1 -0.8,11.6Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.8,10.6C-6.8,9.6 -7.5,2.8 -3.6,.2L-2.7,2C-5,4.2 -4.8,8.2 -1.1,9.3Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M1.8,10.6C6.8,9.6 7.5,2.8 3.6,.2L2.7,2C5,4.2 4.8,8.2 1.1,9.3Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-2.2,9.6H2.2A1,1 0 0 1 3.2,10.6V11.2A1,1 0 0 1 2.2,12.2H-2.2A1,1 0 0 1 -3.2,11.2V10.6A1,1 0 0 1 -2.2,9.6Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-3.8,5.2a3.8,3.8 0 1,0 7.6,0a3.8,3.8 0 1,0 -7.6,0Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-0.8,11.6H0.8A1,1 0 0 1 1.8,12.6V30A1,1 0 0 1 0.8,31H-0.8A1,1 0 0 1 -1.8,30V12.6A1,1 0 0 1 -0.8,11.6Z\" fill=\"#24242B\"/><path d=\"M-1.8,16.4H1.8A0,0 0 0 1 1.8,16.4V18.2A0,0 0 0 1 1.8,18.2H-1.8A0,0 0 0 1 -1.8,18.2V16.4A0,0 0 0 1 -1.8,16.4Z\" fill=\"#F6F6F9\"/><path d=\"M-1.8,25H1.8A0,0 0 0 1 1.8,25V26.8A0,0 0 0 1 1.8,26.8H-1.8A0,0 0 0 1 -1.8,26.8V25A0,0 0 0 1 -1.8,25Z\" fill=\"#F6F6F9\"/><path d=\"M-0.8,11.6H0.8A1,1 0 0 1 1.8,12.6V30A1,1 0 0 1 0.8,31H-0.8A1,1 0 0 1 -1.8,30V12.6A1,1 0 0 1 -0.8,11.6Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.8,10.6C-6.8,9.6 -7.5,2.8 -3.6,.2L-2.7,2C-5,4.2 -4.8,8.2 -1.1,9.3Z\" fill=\"#F6F6F9\"/><path d=\"M-1.8,10.6C-6.8,9.6 -7.5,2.8 -3.6,.2L-2.7,2C-5,4.2 -4.8,8.2 -1.1,9.3Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M1.8,10.6C6.8,9.6 7.5,2.8 3.6,.2L2.7,2C5,4.2 4.8,8.2 1.1,9.3Z\" fill=\"#F6F6F9\"/><path d=\"M1.8,10.6C6.8,9.6 7.5,2.8 3.6,.2L2.7,2C5,4.2 4.8,8.2 1.1,9.3Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-2.2,9.6H2.2A1,1 0 0 1 3.2,10.6V11.2A1,1 0 0 1 2.2,12.2H-2.2A1,1 0 0 1 -3.2,11.2V10.6A1,1 0 0 1 -2.2,9.6Z\" fill=\"#F6F6F9\"/><path d=\"M-2.2,9.6H2.2A1,1 0 0 1 3.2,10.6V11.2A1,1 0 0 1 2.2,12.2H-2.2A1,1 0 0 1 -3.2,11.2V10.6A1,1 0 0 1 -2.2,9.6Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-3.8,5.2a3.8,3.8 0 1,0 7.6,0a3.8,3.8 0 1,0 -7.6,0Z\" fill=\"#E5281F\"/><path d=\"M-2.3,4a1.1,1.1 0 1,0 2.2,0a1.1,1.1 0 1,0 -2.2,0Z\" fill=\"#fff\" opacity=\"0.6\"/><path d=\"M-3.8,5.2a3.8,3.8 0 1,0 7.6,0a3.8,3.8 0 1,0 -7.6,0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "pluma",
     "nombre": "Pluma",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-1.8,7.4C-4.2,10.2 -5,13.4 -5.1,16.2L-3.2,17.2L-5.1,18.5C-5.1,20.9 -4.8,22.7 -4.4,24.5L-2.7,25.1L-4.2,26.3C-4,28.2 -3.8,29.9 -3.4,31.6C-1.6,27.7 .5,24.7 2.5,22.1L1.2,20.9L3.4,20.6C4.1,18 4.4,15.2 4.3,13C4.2,10.7 3.3,8.9 1.8,7.4Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-2.1,5.5H2.1A0.5,0.5 0 0 1 2.6,6V7.1A0.5,0.5 0 0 1 2.1,7.6H-2.1A0.5,0.5 0 0 1 -2.6,7.1V6A0.5,0.5 0 0 1 -2.1,5.5Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0,0L2.4,3.5V5.7H-2.4V3.5Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.8,7.4C-4.2,10.2 -5,13.4 -5.1,16.2L-3.2,17.2L-5.1,18.5C-5.1,20.9 -4.8,22.7 -4.4,24.5L-2.7,25.1L-4.2,26.3C-4,28.2 -3.8,29.9 -3.4,31.6C-1.6,27.7 .5,24.7 2.5,22.1L1.2,20.9L3.4,20.6C4.1,18 4.4,15.2 4.3,13C4.2,10.7 3.3,8.9 1.8,7.4Z\" fill=\"#F6F6F9\"/><path d=\"M.3,7.7C2.6,9.2 4.2,10.9 4.3,13C4.4,15.2 4.1,18 3.4,20.6L1.2,20.9L2.5,22.1C1,24 -.5,26.3 -2,28.8C-.9,23 0,15 .3,7.7Z\" fill=\"#DCDDE3\"/><path d=\"M-.5,12.4L-3.4,14.4\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\" opacity=\"0.55\"/><path d=\"M-1.2,20.8L-3.7,22.6\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\" opacity=\"0.55\"/><path d=\"M.3,15.6L2.6,17\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\" opacity=\"0.5\"/><path d=\"M0,7.5C-.1,15 -1,23.4 -3.4,31.6\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.95\" stroke-linecap=\"round\"/><path d=\"M-1.8,7.4C-4.2,10.2 -5,13.4 -5.1,16.2L-3.2,17.2L-5.1,18.5C-5.1,20.9 -4.8,22.7 -4.4,24.5L-2.7,25.1L-4.2,26.3C-4,28.2 -3.8,29.9 -3.4,31.6C-1.6,27.7 .5,24.7 2.5,22.1L1.2,20.9L3.4,20.6C4.1,18 4.4,15.2 4.3,13C4.2,10.7 3.3,8.9 1.8,7.4Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-2.1,5.5H2.1A0.5,0.5 0 0 1 2.6,6V7.1A0.5,0.5 0 0 1 2.1,7.6H-2.1A0.5,0.5 0 0 1 -2.6,7.1V6A0.5,0.5 0 0 1 -2.1,5.5Z\" fill=\"#E5281F\"/><path d=\"M-2.1,5.5H2.1A0.5,0.5 0 0 1 2.6,6V7.1A0.5,0.5 0 0 1 2.1,7.6H-2.1A0.5,0.5 0 0 1 -2.6,7.1V6A0.5,0.5 0 0 1 -2.1,5.5Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M0,0L2.4,3.5V5.7H-2.4V3.5Z\" fill=\"#24242B\"/><path d=\"M0,1.7V4\" fill=\"none\" stroke=\"#fff\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M-0.55,4.4a0.55,0.55 0 1,0 1.1,0a0.55,0.55 0 1,0 -1.1,0Z\" fill=\"#fff\"/><path d=\"M0,0L2.4,3.5V5.7H-2.4V3.5Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "ojo",
     "nombre": "Ojo de Seer",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M0,0Q16.5,15 0,30Q-16.5,15 0,0Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0,0Q16.5,15 0,30Q-16.5,15 0,0Z\" fill=\"#FFFFFF\"/><path d=\"M-4.8,15a4.8,4.8 0 1,0 9.6,0a4.8,4.8 0 1,0 -9.6,0Z\" fill=\"#E5281F\"/><path d=\"M-2.5999999999999996,13.5a1.2,1.2 0 1,0 2.4,0a1.2,1.2 0 1,0 -2.4,0Z\" fill=\"#fff\" opacity=\"0.55\"/><path d=\"M0,0Q16.5,15 0,30Q-16.5,15 0,0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"2.1\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "cristal",
     "nombre": "Cristal",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M0,0L4.6,6.4V21.6L0,28L-4.6,21.6V6.4Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0,0L4.6,6.4V21.6L0,28L-4.6,21.6V6.4Z\" fill=\"#F6F6F9\"/><path d=\"M0,0L4.6,6.4V21.6L0,28Z\" fill=\"#DADDE4\"/><path d=\"M0,9L2.2,14L0,19L-2.2,14Z\" fill=\"#E5281F\"/><path d=\"M-4.6,6.4L0,8.8L4.6,6.4\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.65\" stroke-linecap=\"round\" opacity=\"0.55\"/><path d=\"M-4.6,21.6L0,19.2L4.6,21.6\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.65\" stroke-linecap=\"round\" opacity=\"0.55\"/><path d=\"M0,0V8.8M0,19.2V28\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.65\" stroke-linecap=\"round\" opacity=\"0.5\"/><path d=\"M0,0L4.6,6.4V21.6L0,28L-4.6,21.6V6.4Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    }
   ]
  },
  {
   "id": "aula",
   "nombre": "Aula",
   "descripcion": "Útiles de la sala de clases, para tus videos con docentes.",
   "sistema": false,
   "dibujos": [
    {
     "id": "lapiz",
     "nombre": "Lápiz",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-4.1,8.6H4.1V24.4H-4.1Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.7,3.3L1.7,3.3L4.1,8.8Q2.75,7.9 1.35,8.8Q0,7.9 -1.35,8.8Q-2.75,7.9 -4.1,8.8Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0,0L1.7,3.3H-1.7Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-3.85,24.2H3.85A0.4,0.4 0 0 1 4.25,24.599999999999998V27A0.4,0.4 0 0 1 3.85,27.4H-3.85A0.4,0.4 0 0 1 -4.25,27V24.599999999999998A0.4,0.4 0 0 1 -3.85,24.2Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-4.1,27.4H4.1V29.4Q4.1,31.2 2.3,31.2H-2.3Q-4.1,31.2 -4.1,29.4Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-4.1,8.6H4.1V24.4H-4.1Z\" fill=\"#F7C548\"/><path d=\"M-1.35,8.6H1.35V24.4H-1.35Z\" fill=\"#FCD977\"/><path d=\"M2.3,8.6H4.1V24.4H2.3Z\" fill=\"#E0A82E\"/><path d=\"M-4.1,8.6H4.1V24.4H-4.1Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.7,3.3L1.7,3.3L4.1,8.8Q2.75,7.9 1.35,8.8Q0,7.9 -1.35,8.8Q-2.75,7.9 -4.1,8.8Z\" fill=\"#F3D7AA\"/><path d=\"M-1.7,3.3L1.7,3.3L4.1,8.8Q2.75,7.9 1.35,8.8Q0,7.9 -1.35,8.8Q-2.75,7.9 -4.1,8.8Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M0,0L1.7,3.3H-1.7Z\" fill=\"#2A2A31\"/><path d=\"M0,0L1.7,3.3H-1.7Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-3.85,24.2H3.85A0.4,0.4 0 0 1 4.25,24.599999999999998V27A0.4,0.4 0 0 1 3.85,27.4H-3.85A0.4,0.4 0 0 1 -4.25,27V24.599999999999998A0.4,0.4 0 0 1 -3.85,24.2Z\" fill=\"#C9CDD5\"/><path d=\"M-4.2,25.3H4.2\" fill=\"none\" stroke=\"#7F8590\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M-4.2,26.4H4.2\" fill=\"none\" stroke=\"#7F8590\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M-3.85,24.2H3.85A0.4,0.4 0 0 1 4.25,24.599999999999998V27A0.4,0.4 0 0 1 3.85,27.4H-3.85A0.4,0.4 0 0 1 -4.25,27V24.599999999999998A0.4,0.4 0 0 1 -3.85,24.2Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-4.1,27.4H4.1V29.4Q4.1,31.2 2.3,31.2H-2.3Q-4.1,31.2 -4.1,29.4Z\" fill=\"#F28DA0\"/><path d=\"M-4.1,27.4H4.1V29.4Q4.1,31.2 2.3,31.2H-2.3Q-4.1,31.2 -4.1,29.4Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "tiza",
     "nombre": "Tiza",
     "punta": [
      4.2707,
      4.2707
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-3.9,6.4L-1.2,.6Q0,-.1 1.2,.4L3.9,3.4V23.2Q3.9,25.2 2,25.2H-2Q-3.9,25.2 -3.9,23.2Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-3.9,6.4L-1.2,.6Q0,-.1 1.2,.4L3.9,3.4V23.2Q3.9,25.2 2,25.2H-2Q-3.9,25.2 -3.9,23.2Z\" fill=\"#F8F4E8\"/><path d=\"M-3.9,6.4L-1.2,.6Q0,-.1 1.2,.4L3.9,3.4V5.2Q0,4.6 -3.9,8.4Z\" fill=\"#E7E0CC\"/><path d=\"M2,5H3.9V23.2Q3.9,25.2 2,25.2Z\" fill=\"#E5DFCD\"/><path d=\"M-3.9,8.4Q0,4.6 3.9,5.2\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.5\" stroke-linecap=\"round\" opacity=\"0.45\"/><path d=\"M-3.9,6.4L-1.2,.6Q0,-.1 1.2,.4L3.9,3.4V23.2Q3.9,25.2 2,25.2H-2Q-3.9,25.2 -3.9,23.2Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-6.35,2.8a0.75,0.75 0 1,0 1.5,0a0.75,0.75 0 1,0 -1.5,0Z\" fill=\"#F8F4E8\"/><path d=\"M-6.35,2.8a0.75,0.75 0 1,0 1.5,0a0.75,0.75 0 1,0 -1.5,0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.6\" stroke-linejoin=\"round\"/><path d=\"M-6.95,6.4a0.55,0.55 0 1,0 1.1,0a0.55,0.55 0 1,0 -1.1,0Z\" fill=\"#F8F4E8\"/><path d=\"M-6.95,6.4a0.55,0.55 0 1,0 1.1,0a0.55,0.55 0 1,0 -1.1,0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linejoin=\"round\"/><path d=\"M-4.3,-1.2a0.5,0.5 0 1,0 1,0a0.5,0.5 0 1,0 -1,0Z\" fill=\"#F8F4E8\"/><path d=\"M-4.3,-1.2a0.5,0.5 0 1,0 1,0a0.5,0.5 0 1,0 -1,0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.5\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "regla",
     "nombre": "Regla",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M0,0L7,4.6V28.5H0Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0,0L7,4.6V28.5H0Z\" fill=\"#EECB7E\"/><path d=\"M5.3,3.5L7,4.6V28.5H5.3Z\" fill=\"#D6AA55\"/><path d=\"M0,6.5H3.2\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,8H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,9.5H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,11H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,12.5H3.2\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,14H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,15.5H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,17H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,18.5H3.2\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,20H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,21.5H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,23H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,24.5H3.2\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,26H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,27.5H1.8\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"0.55\" stroke-linecap=\"round\"/><path d=\"M0,0L7,4.6V28.5H0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "varilla",
     "nombre": "Varilla",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-1.35,2.8L1.35,2.8L2.6,23.8H-2.6Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.35,3Q-1.3,-.5 0,-.3Q1.3,-.5 1.35,3Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-2.45,23.6H2.45A0.3,0.3 0 0 1 2.75,23.900000000000002V24.7A0.3,0.3 0 0 1 2.45,25H-2.45A0.3,0.3 0 0 1 -2.75,24.7V23.900000000000002A0.3,0.3 0 0 1 -2.45,23.6Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.5,24.9H1.5A1.4,1.4 0 0 1 2.9,26.299999999999997V29.8A1.4,1.4 0 0 1 1.5,31.2H-1.5A1.4,1.4 0 0 1 -2.9,29.8V26.299999999999997A1.4,1.4 0 0 1 -1.5,24.9Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.35,2.8L1.35,2.8L2.6,23.8H-2.6Z\" fill=\"#C98F5A\"/><path d=\"M.4,2.8L1.35,2.8L2.6,23.8H1.1Z\" fill=\"#AC7241\"/><path d=\"M-1.35,2.8L1.35,2.8L2.6,23.8H-2.6Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.35,3Q-1.3,-.5 0,-.3Q1.3,-.5 1.35,3Z\" fill=\"#E5281F\"/><path d=\"M-1.35,3Q-1.3,-.5 0,-.3Q1.3,-.5 1.35,3Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-2.45,23.6H2.45A0.3,0.3 0 0 1 2.75,23.900000000000002V24.7A0.3,0.3 0 0 1 2.45,25H-2.45A0.3,0.3 0 0 1 -2.75,24.7V23.900000000000002A0.3,0.3 0 0 1 -2.45,23.6Z\" fill=\"#C9CDD5\"/><path d=\"M-2.45,23.6H2.45A0.3,0.3 0 0 1 2.75,23.900000000000002V24.7A0.3,0.3 0 0 1 2.45,25H-2.45A0.3,0.3 0 0 1 -2.75,24.7V23.900000000000002A0.3,0.3 0 0 1 -2.45,23.6Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.5,24.9H1.5A1.4,1.4 0 0 1 2.9,26.299999999999997V29.8A1.4,1.4 0 0 1 1.5,31.2H-1.5A1.4,1.4 0 0 1 -2.9,29.8V26.299999999999997A1.4,1.4 0 0 1 -1.5,24.9Z\" fill=\"#2A2A31\"/><path d=\"M-1.6,26.2V30\" fill=\"none\" stroke=\"#fff\" stroke-width=\"0.7\" stroke-linecap=\"round\" opacity=\"0.3\"/><path d=\"M-1.5,24.9H1.5A1.4,1.4 0 0 1 2.9,26.299999999999997V29.8A1.4,1.4 0 0 1 1.5,31.2H-1.5A1.4,1.4 0 0 1 -2.9,29.8V26.299999999999997A1.4,1.4 0 0 1 -1.5,24.9Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "marcador",
     "nombre": "Marcador",
     "punta": [
      4.9778,
      3.8465
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-3.0999999999999996,6.6H3.0999999999999996A1,1 0 0 1 4.1,7.6V25.799999999999997A1,1 0 0 1 3.0999999999999996,26.799999999999997H-3.0999999999999996A1,1 0 0 1 -4.1,25.799999999999997V7.6A1,1 0 0 1 -3.0999999999999996,6.6Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-2.5999999999999996,25.8H2.5999999999999996A1.5,1.5 0 0 1 4.1,27.3V29.700000000000003A1.5,1.5 0 0 1 2.5999999999999996,31.200000000000003H-2.5999999999999996A1.5,1.5 0 0 1 -4.1,29.700000000000003V27.3A1.5,1.5 0 0 1 -2.5999999999999996,25.8Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-2.5,3.9H2.5A0.4,0.4 0 0 1 2.9,4.3V6.3999999999999995A0.4,0.4 0 0 1 2.5,6.8H-2.5A0.4,0.4 0 0 1 -2.9,6.3999999999999995V4.3A0.4,0.4 0 0 1 -2.5,3.9Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-2,4.1L-2,1.5L1.7,0L2,4.1Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-3.0999999999999996,6.6H3.0999999999999996A1,1 0 0 1 4.1,7.6V25.799999999999997A1,1 0 0 1 3.0999999999999996,26.799999999999997H-3.0999999999999996A1,1 0 0 1 -4.1,25.799999999999997V7.6A1,1 0 0 1 -3.0999999999999996,6.6Z\" fill=\"#F7F7FA\"/><path d=\"M2.3,6.6H4.1V26.8H2.3Z\" fill=\"#E1E2E8\"/><path d=\"M-4.1,12H4.1V19.4H-4.1Z\" fill=\"#2F6BFF\"/><path d=\"M2.3,12H4.1V19.4H2.3Z\" fill=\"#1F55D9\"/><path d=\"M-3.0999999999999996,6.6H3.0999999999999996A1,1 0 0 1 4.1,7.6V25.799999999999997A1,1 0 0 1 3.0999999999999996,26.799999999999997H-3.0999999999999996A1,1 0 0 1 -4.1,25.799999999999997V7.6A1,1 0 0 1 -3.0999999999999996,6.6Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-2.5999999999999996,25.8H2.5999999999999996A1.5,1.5 0 0 1 4.1,27.3V29.700000000000003A1.5,1.5 0 0 1 2.5999999999999996,31.200000000000003H-2.5999999999999996A1.5,1.5 0 0 1 -4.1,29.700000000000003V27.3A1.5,1.5 0 0 1 -2.5999999999999996,25.8Z\" fill=\"#2F6BFF\"/><path d=\"M-2.5999999999999996,25.8H2.5999999999999996A1.5,1.5 0 0 1 4.1,27.3V29.700000000000003A1.5,1.5 0 0 1 2.5999999999999996,31.200000000000003H-2.5999999999999996A1.5,1.5 0 0 1 -4.1,29.700000000000003V27.3A1.5,1.5 0 0 1 -2.5999999999999996,25.8Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-2.5,3.9H2.5A0.4,0.4 0 0 1 2.9,4.3V6.3999999999999995A0.4,0.4 0 0 1 2.5,6.8H-2.5A0.4,0.4 0 0 1 -2.9,6.3999999999999995V4.3A0.4,0.4 0 0 1 -2.5,3.9Z\" fill=\"#2A2A31\"/><path d=\"M-2.5,3.9H2.5A0.4,0.4 0 0 1 2.9,4.3V6.3999999999999995A0.4,0.4 0 0 1 2.5,6.8H-2.5A0.4,0.4 0 0 1 -2.9,6.3999999999999995V4.3A0.4,0.4 0 0 1 -2.5,3.9Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-2,4.1L-2,1.5L1.7,0L2,4.1Z\" fill=\"#2F6BFF\"/><path d=\"M-2,4.1L-2,1.5L1.7,0L2,4.1Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    }
   ]
  },
  {
   "id": "senales",
   "nombre": "Señales",
   "descripcion": "Objetos que señalan y destacan, para guiar la mirada en un tutorial.",
   "sistema": false,
   "dibujos": [
    {
     "id": "lupa",
     "nombre": "Lupa",
     "punta": [
      8.8669,
      8.8669
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-0.2999999999999998,16.4H0.2999999999999998A2,2 0 0 1 2.3,18.4V28.799999999999997A2,2 0 0 1 0.2999999999999998,30.799999999999997H-0.2999999999999998A2,2 0 0 1 -2.3,28.799999999999997V18.4A2,2 0 0 1 -0.2999999999999998,16.4Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.2999999999999998,12.4H1.2999999999999998A0.6,0.6 0 0 1 1.9,13V16.2A0.6,0.6 0 0 1 1.2999999999999998,16.8H-1.2999999999999998A0.6,0.6 0 0 1 -1.9,16.2V13A0.6,0.6 0 0 1 -1.2999999999999998,12.4Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-6.6,6.6a6.6,6.6 0 1,0 13.2,0a6.6,6.6 0 1,0 -13.2,0ZM-4.7,6.6a4.7,4.7 0 1,0 9.4,0a4.7,4.7 0 1,0 -9.4,0Z\" fill-rule=\"evenodd\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-0.2999999999999998,16.4H0.2999999999999998A2,2 0 0 1 2.3,18.4V28.799999999999997A2,2 0 0 1 0.2999999999999998,30.799999999999997H-0.2999999999999998A2,2 0 0 1 -2.3,28.799999999999997V18.4A2,2 0 0 1 -0.2999999999999998,16.4Z\" fill=\"#24242B\"/><path d=\"M-.9,18.4V28.6\" fill=\"none\" stroke=\"#fff\" stroke-width=\"0.8\" stroke-linecap=\"round\" opacity=\"0.28\"/><path d=\"M-0.2999999999999998,16.4H0.2999999999999998A2,2 0 0 1 2.3,18.4V28.799999999999997A2,2 0 0 1 0.2999999999999998,30.799999999999997H-0.2999999999999998A2,2 0 0 1 -2.3,28.799999999999997V18.4A2,2 0 0 1 -0.2999999999999998,16.4Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.2999999999999998,12.4H1.2999999999999998A0.6,0.6 0 0 1 1.9,13V16.2A0.6,0.6 0 0 1 1.2999999999999998,16.8H-1.2999999999999998A0.6,0.6 0 0 1 -1.9,16.2V13A0.6,0.6 0 0 1 -1.2999999999999998,12.4Z\" fill=\"#C9CDD5\"/><path d=\"M-1.2999999999999998,12.4H1.2999999999999998A0.6,0.6 0 0 1 1.9,13V16.2A0.6,0.6 0 0 1 1.2999999999999998,16.8H-1.2999999999999998A0.6,0.6 0 0 1 -1.9,16.2V13A0.6,0.6 0 0 1 -1.2999999999999998,12.4Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-4.7,6.6a4.7,4.7 0 1,0 9.4,0a4.7,4.7 0 1,0 -9.4,0Z\" fill=\"rgba(190,222,255,.42)\"/><path d=\"M-2.8,4.6Q-1.8,2.6 .4,2.3\" fill=\"none\" stroke=\"#fff\" stroke-width=\"1\" stroke-linecap=\"round\" opacity=\"0.9\"/><path d=\"M-6.6,6.6a6.6,6.6 0 1,0 13.2,0a6.6,6.6 0 1,0 -13.2,0ZM-4.7,6.6a4.7,4.7 0 1,0 9.4,0a4.7,4.7 0 1,0 -9.4,0Z\" fill-rule=\"evenodd\" fill=\"#24242B\"/><path d=\"M-6.6,6.6a6.6,6.6 0 1,0 13.2,0a6.6,6.6 0 1,0 -13.2,0ZM-4.7,6.6a4.7,4.7 0 1,0 9.4,0a4.7,4.7 0 1,0 -9.4,0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "linterna",
     "nombre": "Linterna",
     "punta": [
      6.2,
      6.2
     ],
     "svg": "<g transform=\"translate(6.2 6.2) rotate(-45)\"><path d=\"M-1.4000000000000001,7H1.4000000000000001A1.2,1.2 0 0 1 2.6,8.2V23.400000000000002A1.2,1.2 0 0 1 1.4000000000000001,24.6H-1.4000000000000001A1.2,1.2 0 0 1 -2.6,23.400000000000002V8.2A1.2,1.2 0 0 1 -1.4000000000000001,7Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.9,24.2H1.9A1,1 0 0 1 2.9,25.2V26.2A1,1 0 0 1 1.9,27.2H-1.9A1,1 0 0 1 -2.9,26.2V25.2A1,1 0 0 1 -1.9,24.2Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-4,1.4H4L2.6,7.2H-2.6Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-3.1999999999999997,-0.2H3.1999999999999997A0.6,0.6 0 0 1 3.8,0.39999999999999997V1.1A0.6,0.6 0 0 1 3.1999999999999997,1.7H-3.1999999999999997A0.6,0.6 0 0 1 -3.8,1.1V0.39999999999999997A0.6,0.6 0 0 1 -3.1999999999999997,-0.2Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-3.6,0L-4.8,-3.4Q0,-6 4.8,-3.4L3.6,0Z\" fill=\"rgba(255,214,90,.6)\"/><path d=\"M-1.4000000000000001,7H1.4000000000000001A1.2,1.2 0 0 1 2.6,8.2V23.400000000000002A1.2,1.2 0 0 1 1.4000000000000001,24.6H-1.4000000000000001A1.2,1.2 0 0 1 -2.6,23.400000000000002V8.2A1.2,1.2 0 0 1 -1.4000000000000001,7Z\" fill=\"#3A3A44\"/><path d=\"M-0.09999999999999998,10.4H0.09999999999999998A0.9,0.9 0 0 1 1,11.3V12.700000000000001A0.9,0.9 0 0 1 0.09999999999999998,13.600000000000001H-0.09999999999999998A0.9,0.9 0 0 1 -1,12.700000000000001V11.3A0.9,0.9 0 0 1 -0.09999999999999998,10.4Z\" fill=\"#FFC93C\"/><path d=\"M-1.4,16V22.6\" fill=\"none\" stroke=\"#fff\" stroke-width=\"0.7\" stroke-linecap=\"round\" opacity=\"0.25\"/><path d=\"M-1.4000000000000001,7H1.4000000000000001A1.2,1.2 0 0 1 2.6,8.2V23.400000000000002A1.2,1.2 0 0 1 1.4000000000000001,24.6H-1.4000000000000001A1.2,1.2 0 0 1 -2.6,23.400000000000002V8.2A1.2,1.2 0 0 1 -1.4000000000000001,7Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.9,24.2H1.9A1,1 0 0 1 2.9,25.2V26.2A1,1 0 0 1 1.9,27.2H-1.9A1,1 0 0 1 -2.9,26.2V25.2A1,1 0 0 1 -1.9,24.2Z\" fill=\"#24242B\"/><path d=\"M-1.9,24.2H1.9A1,1 0 0 1 2.9,25.2V26.2A1,1 0 0 1 1.9,27.2H-1.9A1,1 0 0 1 -2.9,26.2V25.2A1,1 0 0 1 -1.9,24.2Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-4,1.4H4L2.6,7.2H-2.6Z\" fill=\"#2A2A31\"/><path d=\"M-2.6,3.2H2.6\" fill=\"none\" stroke=\"#fff\" stroke-width=\"0.6\" stroke-linecap=\"round\" opacity=\"0.3\"/><path d=\"M-4,1.4H4L2.6,7.2H-2.6Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-3.1999999999999997,-0.2H3.1999999999999997A0.6,0.6 0 0 1 3.8,0.39999999999999997V1.1A0.6,0.6 0 0 1 3.1999999999999997,1.7H-3.1999999999999997A0.6,0.6 0 0 1 -3.8,1.1V0.39999999999999997A0.6,0.6 0 0 1 -3.1999999999999997,-0.2Z\" fill=\"#FFE27A\"/><path d=\"M-3.1999999999999997,-0.2H3.1999999999999997A0.6,0.6 0 0 1 3.8,0.39999999999999997V1.1A0.6,0.6 0 0 1 3.1999999999999997,1.7H-3.1999999999999997A0.6,0.6 0 0 1 -3.8,1.1V0.39999999999999997A0.6,0.6 0 0 1 -3.1999999999999997,-0.2Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "estrella",
     "nombre": "Estrella",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M0,19.4H0A0.95,0.95 0 0 1 0.95,20.349999999999998V25.849999999999998A0.95,0.95 0 0 1 0,26.799999999999997H0A0.95,0.95 0 0 1 -0.95,25.849999999999998V20.349999999999998A0.95,0.95 0 0 1 0,19.4Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M3.95,17.8H3.9499999999999997A0.85,0.85 0 0 1 4.8,18.650000000000002V21.95A0.85,0.85 0 0 1 3.9499999999999997,22.8H3.95A0.85,0.85 0 0 1 3.1,21.95V18.650000000000002A0.85,0.85 0 0 1 3.95,17.8Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-3.9499999999999997,17.8H-3.9499999999999997A0.85,0.85 0 0 1 -3.0999999999999996,18.650000000000002V21.95A0.85,0.85 0 0 1 -3.9499999999999997,22.8H-3.9499999999999997A0.85,0.85 0 0 1 -4.8,21.95V18.650000000000002A0.85,0.85 0 0 1 -3.9499999999999997,17.8Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0.00,0.00L2.41,5.68L8.56,6.22L3.90,10.27L5.29,16.28L0.00,13.10L-5.29,16.28L-3.90,10.27L-8.56,6.22L-2.41,5.68Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0,19.4H0A0.95,0.95 0 0 1 0.95,20.349999999999998V25.849999999999998A0.95,0.95 0 0 1 0,26.799999999999997H0A0.95,0.95 0 0 1 -0.95,25.849999999999998V20.349999999999998A0.95,0.95 0 0 1 0,19.4Z\" fill=\"#FFC93C\"/><path d=\"M0,19.4H0A0.95,0.95 0 0 1 0.95,20.349999999999998V25.849999999999998A0.95,0.95 0 0 1 0,26.799999999999997H0A0.95,0.95 0 0 1 -0.95,25.849999999999998V20.349999999999998A0.95,0.95 0 0 1 0,19.4Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M3.95,17.8H3.9499999999999997A0.85,0.85 0 0 1 4.8,18.650000000000002V21.95A0.85,0.85 0 0 1 3.9499999999999997,22.8H3.95A0.85,0.85 0 0 1 3.1,21.95V18.650000000000002A0.85,0.85 0 0 1 3.95,17.8Z\" fill=\"#FFC93C\"/><path d=\"M3.95,17.8H3.9499999999999997A0.85,0.85 0 0 1 4.8,18.650000000000002V21.95A0.85,0.85 0 0 1 3.9499999999999997,22.8H3.95A0.85,0.85 0 0 1 3.1,21.95V18.650000000000002A0.85,0.85 0 0 1 3.95,17.8Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-3.9499999999999997,17.8H-3.9499999999999997A0.85,0.85 0 0 1 -3.0999999999999996,18.650000000000002V21.95A0.85,0.85 0 0 1 -3.9499999999999997,22.8H-3.9499999999999997A0.85,0.85 0 0 1 -4.8,21.95V18.650000000000002A0.85,0.85 0 0 1 -3.9499999999999997,17.8Z\" fill=\"#FFC93C\"/><path d=\"M-3.9499999999999997,17.8H-3.9499999999999997A0.85,0.85 0 0 1 -3.0999999999999996,18.650000000000002V21.95A0.85,0.85 0 0 1 -3.9499999999999997,22.8H-3.9499999999999997A0.85,0.85 0 0 1 -4.8,21.95V18.650000000000002A0.85,0.85 0 0 1 -3.9499999999999997,17.8Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M0.00,0.00L2.41,5.68L8.56,6.22L3.90,10.27L5.29,16.28L0.00,13.10L-5.29,16.28L-3.90,10.27L-8.56,6.22L-2.41,5.68Z\" fill=\"#FFD23F\"/><path d=\"M0,0L-2.4,5.7L-8.6,6.2L-3.9,10.3L-5.3,16.3L0,13.1Z\" fill=\"#FFE58A\"/><path d=\"M0.00,0.00L2.41,5.68L8.56,6.22L3.90,10.27L5.29,16.28L0.00,13.10L-5.29,16.28L-3.90,10.27L-8.56,6.22L-2.41,5.68Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "rayo",
     "nombre": "Rayo",
     "punta": [
      4.2,
      4.2
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M-1.62,27.29L-3.91,14.50L-0.41,14.86L0.00,0.00L5.32,17.66L1.52,17.23L1.62,26.57Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.62,27.29L-3.91,14.50L-0.41,14.86L0.00,0.00L5.32,17.66L1.52,17.23L1.62,26.57Z\" fill=\"#FFD23F\"/><path d=\"M-1.62,27.29L1.62,26.57L1.52,17.23L5.32,17.66L3.52,11.43L1.21,15.42L-0.41,14.86Z\" fill=\"#FFE58A\"/><path d=\"M-1.62,27.29L-3.91,14.50L-0.41,14.86L0.00,0.00L5.32,17.66L1.52,17.23L1.62,26.57Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    },
    {
     "id": "bandera",
     "nombre": "Bandera",
     "punta": [
      3.9172,
      3.9172
     ],
     "svg": "<g transform=\"translate(4.2 4.2) rotate(-45)\"><path d=\"M0,1.2H0A0.95,0.95 0 0 1 0.95,2.15V29.65A0.95,0.95 0 0 1 0,30.599999999999998H0A0.95,0.95 0 0 1 -0.95,29.65V2.15A0.95,0.95 0 0 1 0,1.2Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M.95,6.6C3.4,5.6 5.3,7.6 8,6.6V15C5.3,16 3.4,14 .95,15Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M-1.7,1.3a1.7,1.7 0 1,0 3.4,0a1.7,1.7 0 1,0 -3.4,0Z\" fill=\"#fff\" stroke=\"#fff\" stroke-width=\"4.6\" stroke-linejoin=\"round\"/><path d=\"M0,1.2H0A0.95,0.95 0 0 1 0.95,2.15V29.65A0.95,0.95 0 0 1 0,30.599999999999998H0A0.95,0.95 0 0 1 -0.95,29.65V2.15A0.95,0.95 0 0 1 0,1.2Z\" fill=\"#2A2A31\"/><path d=\"M0,1.2H0A0.95,0.95 0 0 1 0.95,2.15V29.65A0.95,0.95 0 0 1 0,30.599999999999998H0A0.95,0.95 0 0 1 -0.95,29.65V2.15A0.95,0.95 0 0 1 0,1.2Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M.95,6.6C3.4,5.6 5.3,7.6 8,6.6V15C5.3,16 3.4,14 .95,15Z\" fill=\"#E5281F\"/><path d=\"M.95,6.6C3.4,5.6 5.3,7.6 8,6.6V9.4C5.3,10.4 3.4,8.4 .95,9.4Z\" fill=\"#fff\" opacity=\"0.25\"/><path d=\"M.95,6.6C3.4,5.6 5.3,7.6 8,6.6V15C5.3,16 3.4,14 .95,15Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/><path d=\"M-1.7,1.3a1.7,1.7 0 1,0 3.4,0a1.7,1.7 0 1,0 -3.4,0Z\" fill=\"#FFC93C\"/><path d=\"M-1.7,1.3a1.7,1.7 0 1,0 3.4,0a1.7,1.7 0 1,0 -3.4,0Z\" fill=\"none\" stroke=\"#17171C\" stroke-width=\"1.35\" stroke-linejoin=\"round\"/></g>"
    }
   ]
  },
  {
   "id": "color",
   "nombre": "Color",
   "descripcion": "La flecha clásica en un color plano, para encontrar el cursor de un vistazo.",
   "sistema": false,
   "dibujos": [
    {
     "id": "azul",
     "nombre": "Azul",
     "punta": [
      8.5,
      5
     ],
     "svg": "<g transform=\"translate(8.5 5) scale(1.15)\"><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"#2F6BFF\"/></g>"
    },
    {
     "id": "rojo",
     "nombre": "Rojo",
     "punta": [
      8.5,
      5
     ],
     "svg": "<g transform=\"translate(8.5 5) scale(1.15)\"><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"#E5281F\"/></g>"
    },
    {
     "id": "verde",
     "nombre": "Verde",
     "punta": [
      8.5,
      5
     ],
     "svg": "<g transform=\"translate(8.5 5) scale(1.15)\"><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"#1F9D55\"/></g>"
    },
    {
     "id": "violeta",
     "nombre": "Violeta",
     "punta": [
      8.5,
      5
     ],
     "svg": "<g transform=\"translate(8.5 5) scale(1.15)\"><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"#7B5CFF\"/></g>"
    },
    {
     "id": "ambar",
     "nombre": "Ámbar",
     "punta": [
      8.5,
      5
     ],
     "svg": "<g transform=\"translate(8.5 5) scale(1.15)\"><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"#F2A516\"/></g>"
    },
    {
     "id": "rosa",
     "nombre": "Rosa",
     "punta": [
      8.5,
      5
     ],
     "svg": "<g transform=\"translate(8.5 5) scale(1.15)\"><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"none\" stroke=\"#fff\" stroke-width=\"3\" stroke-linejoin=\"round\"/><path d=\"M0,0L0,17L4,13.5L7,20L9.5,19L6.5,12.5L12,12.5Z\" fill=\"#F0468A\"/></g>"
    }
   ]
  }
 ]
}
"""#
}
