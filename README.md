<p align="center">
  <img src="docs/pantallas/inicio.png" width="640" alt="Pantalla de bienvenida de SD Manager">
</p>

# SD Manager

App de Mac para pasar las tarjetas de cámara a tus discos. Copia cada archivo a la carpeta
de su cliente y su jornada, lo vuelve a leer para comprobarlo y dice cuándo se puede formatear la
tarjeta.

## Instalar

Requiere macOS 14 o posterior, en Apple Silicon o Intel. Python y ExifTool vienen adentro.

1. Descargá el `.dmg` de la [última versión](https://github.com/jbevedpm/sd-manager/releases/latest),
   abrilo y arrastrá SD Manager a Aplicaciones.
2. Abrila desde Aplicaciones. Si macOS dice que no puede verificarla, seguí
   [estos pasos](docs/ENTREGA.md#instalar-en-otra-mac): se hace una vez por versión.
3. Permití el acceso a los discos extraíbles cuando macOS lo pregunte.

## Usarla

1. **Conectá el SSD e insertá la tarjeta.** La app la lee sola y todavía no copia nada.
2. **Elegí disco, cliente, jornada y fecha.** La app viene sin clientes: el primero se crea ahí
   mismo, con una sigla corta, para siempre o solo para ese trabajo. Si es otra tarjeta de la misma jornada, elegila arriba.
3. **Tocá "Copiar la tarjeta".** Se puede interrumpir: después sigue donde quedó.
4. **Mirá el color.** Si querés, copiá también a un HDD.

| | Qué significa | ¿Formatear? |
|---|---|---|
| 🔴 Rojo | Falta copiar o comprobar algún archivo. La app muestra cuáles. | No |
| 🟡 Amarillo | Está todo copiado y comprobado, pero en un solo disco. | Todavía no |
| 🟢 Verde | Está todo copiado y comprobado en el SSD y en el HDD. | Sí |

<p align="center">
  <img src="docs/pantallas/jornada.png" width="49%" alt="Elegir disco, cliente, jornada y fecha">
  <img src="docs/pantallas/verde.png" width="49%" alt="La tarjeta se puede formatear">
</p>

## Dónde queda cada archivo

```
Café Luna/2026/12_Diciembre/jornada fin de año/
├── LUN_2026-12-24_Fotos/
│   └── 20261224-IMG_0412.CR3
└── LUN_2026-12-24_Videos/
    ├── Canon EOS R6/
    └── DJI Air 3S/          el .SRT del drone va junto a su video
```

La fecha de las carpetas de fotos y videos es la de captura. Los clientes y sus siglas se editan en
Ajustes.

## Lo que nunca hace

- No escribe ni borra nada en la tarjeta. Formatearla queda en manos de la cámara.
- No borra archivos ni reemplaza uno que ya existe.
- No manda nada por internet ni se actualiza sola.

## Cámaras

Probada con archivos reales de Canon 5D Mark IV y R6, Fujifilm X100V, GoPro HERO13 Black, DJI Osmo
Pocket 3 y DJI Air 3S. Falta probar GoPro MAX, el RAW de la Fujifilm y un `.SRT` real.

- Los `.LRF`, `.LRV` y `.THM` son copias livianas y miniaturas: no se copian.
- Si una cámara tiene la fecha sin configurar, sus archivos van con la fecha de la jornada y la
  app avisa. Una fecha equivocada pero posible no se detecta: conviene revisar los relojes.

## A tener en cuenta

- Cada Mac tiene su propio historial. Otra Mac no sabe qué tarjetas copió esta.
- El historial y los ajustes están en `~/Imágenes/SD Manager`.

## Desarrollo

| Carpeta | Qué hay |
|---|---|
| `engine/` | El motor, en Python, y sus tests |
| `app/` | La ventana, en SwiftUI, y los scripts que arman la app |
| `profiles/sd-manager.json` | Las carpetas y las cámaras con las que viene la app |
| `docs/` | [Entrega y firma](docs/ENTREGA.md), [arquitectura](docs/ARCHITECTURE.md), [decisiones](docs/DECISIONS.md) (de la 60 en adelante, las de SD Manager) y [protocolo](docs/PROTOCOL.md) |

Compilar para esta Mac usa las herramientas de Apple (`xcode-select --install`) y Homebrew:

```bash
brew install python exiftool
app/build.sh
```

El instalador se arma con `app/package.sh`. Los tests del motor:

```bash
cd engine
python3 -m venv .venv && .venv/bin/pip install -e ".[dev]"
.venv/bin/python -m pytest
```

Antes de cambiar código, leé [CLAUDE.md](CLAUDE.md).

## Licencia y créditos

SD Manager es una versión modificada de [PTL Muninn](https://github.com/commandantp/PTL-Muninn), de
Pierre T. Lambert, y conserva su licencia, [GPL-3.0](LICENSE). El código fuente viaja dentro de la
app: ver [NOTICE.md](NOTICE.md). Las fechas se leen con [ExifTool](https://exiftool.org), de Phil
Harvey. La tipografía es [Inter](https://rsms.me/inter/).
