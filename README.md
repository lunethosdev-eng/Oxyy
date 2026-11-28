# Oxyy — Motor de streaming: extracción, descarga y reproductor

Oxyy es una app Flutter (Cupertino) de catálogo y reproducción de anime. La capa
visual y las físicas *Liquid Class* (`LiquidButton`, `ElasticPress`,
`_LiquidPainter`) ya existían; este documento describe la **arquitectura técnica**
añadida: el **motor de extracción multi-proveedor**, el **sistema de descargas**
y el **reproductor Xuper**.

```
lib/
├── main.dart                  # Shell de la app + wiring (tabs, tarjetas, estado)
├── engine/
│   ├── models.dart            # Variantes, idiomas de audio, subtítulos, protocolos
│   ├── js_unpacker.dart       # Dean Edwards unpacker + evaluador de expresiones JS
│   ├── hls.dart               # Parser M3U8 (master/media, KEY, MAP, BYTERANGE)
│   ├── aes.dart               # AES-128-CBC para segmentos HLS
│   ├── providers.dart         # Registro de proveedores + resolvers + extracción paralela
│   ├── subtitles.dart         # Parser VTT/SRT + loader con caché
│   ├── muxer.dart             # Emulación FFmpeg: demux/remux MPEG-TS, ISO-BMFF
│   └── downloader.dart        # Gestor de descargas: cola, velocidad, reanudación
└── ui/
    ├── source_picker.dart     # Selector de fuentes/variantes
    ├── player_screen.dart     # Reproductor Xuper (landscape, gestos, panel glass)
    └── downloads_screen.dart  # Lista de descargas con progreso
```

---

## 1. Motor de extracción multi-proveedor

### 1.1 Abstracción de proveedores

`StreamProvider` (en `engine/providers.dart`) define el contrato:

```dart
abstract class StreamProvider {
  String get id;
  String get name;
  bool get isConfigured => true;
  Future<List<ResolvedStream>> extract(ResolveContext ctx);
}
```

`ProviderRegistry.instance` mantiene la lista de proveedores activos y ofrece:

| Método | Descripción |
| --- | --- |
| `extractAll(query)` | Lanza **todos** los proveedores en paralelo con `Future.wait` |
| `extractForTitle(title, {pageUrl, timeout, onEvent, onlyProviderIds})` | Extracción dirigida a un título, con *timeout* por proveedor y emisión de eventos en vivo |
| `resolveUrl(url)` | Resuelve una URL suelta (pegada por el usuario) a variantes reproducibles |

Cada proveedor se ejecuta aislado: un fallo o *timeout* produce un
`ProviderError` y **no** cancela el resto del lote. El resultado agregado es un
`ProviderBatch { results, errors, elapsed }`.

### 1.2 Resolvers de host

Los proveedores delegan el trabajo "sucio" de cada host en un `HostResolver`:

- **`DirectMediaResolver`** — `.mp4`/`.webm` directos.
- **`HlsResolver`** — descarga el `.m3u8`, distingue *master* de *media*, y emite
  una `StreamVariant` por cada `#EXT-X-STREAM-INF`, además de una variante por
  cada `#EXT-X-MEDIA` de audio y un `SubtitleTrack` por cada pista de subtítulos.
- **`DashResolver`** — lee el MPD y extrae las `Representation` con `BaseURL`.
- **`Html5Resolver`** — extrae `<source>`/`<video src>` y `data-*` de un HTML.

### 1.3 Desempaquetado y evaluación de JavaScript

`engine/js_unpacker.dart` implementa tres capas:

1. **`JsPacker`** — desempaquetador del *p.a.c.k.e.r.* de Dean Edwards. Detecta
   el patrón `eval(function(p,a,c,k,e,d){…})`, decodifica los tokens en base-N
   (`encodeToken`) y reconstruye el script.
2. **`_Lexer` + `JsExpression`** — parser de descenso recursivo con *precedencia
   por escalada* (10 niveles). Soporta literales, concatenación, métodos de
   `String` (`replace`, `split`, `substring`, `charCodeAt`, `slice`…),
   `String.fromCharCode`, `atob`, ternarios y llamadas anidadas. Es un
   **evaluador de expresiones**, no un intérprete de JS completo: suficiente para
   resolver tokens dinámicos del tipo `atob('…')` o `'a'+'b'+x`.
3. **`JsObfuscation`** — orquesta: `processHtml` (desempaqueta todos los scripts
   inline), `evaluateAssignments` (resuelve `var x = <expr>`),
   `assembleConcatenated` (une cadenas troceadas) y `extractAllMediaUrls`.

Con esto se obtienen URLs de servidores que ofuscan el enlace en el HTML
(Streamtape, Filemoon y players basados en `iframe`) **sin** ejecutar código
arbitrario: sólo se evalúan expresiones puras.

### 1.4 Idiomas de audio y subtítulos

`AudioLanguage` normaliza las etiquetas de cada plataforma:

| Enum | Etiquetas reconocidas |
| --- | --- |
| `latino` | "latino", "lat", "es-419", "es-la" |
| `castellano` | "castellano", "cast", "es-es", "spa" |
| `japones` | "japonés", "jap", "ja", "jpn" |
| `original` | "original", "raw" |

`EpisodeStreams.allSubtitles` deduplica por URL; `availableAudio` devuelve los
idiomas presentes; `bestFor(audio, height)` elige la mejor variante.

---

## 2. Sistema de descargas

### 2.1 Gestor de tareas

`DownloadManager` (singleton `ChangeNotifier`) mantiene una cola con
`maxConcurrent = 2` y `hlsWorkers = 4`:

```
queued → preparing → downloading → muxing → completed
                  ↘ paused / failed / canceled
```

- **Reanudación HTTP**: descarga directa con `Range: bytes=N-` sobre `video.part`.
- **HLS multi-hilo**: resuelve master→media, descarga el `#EXT-X-MAP` inicial,
  reparte los segmentos entre 4 workers, cachea claves `#EXT-X-KEY` y descifra
  AES-128-CBC (`AesCbc.decrypt`, IV derivado del número de secuencia).
- **Velocidad real**: `SpeedMeter` con ventana deslizante de 3 s → `MB/s`, ETA y
  tamaño formateados.
- **Persistencia**: `tasks.json` con escritura atómica (tmp + rename) y *debounce*
  de 600 ms. Las tareas en estado transitorio se reencolan al arrancar.

### 2.2 Emulación FFmpeg en Dart (`engine/muxer.dart`)

Sin dependencias nativas se implementa un muxer real de MPEG-TS:

- **`TsDemuxer`** — paquetes de 188 bytes, byte de sincronía `0x47`, resync,
  parseo de PAT/PMT (secciones PSI con **CRC-32/MPEG-2**, polinomio `0x04C11DB7`)
  y de cabeceras PES con **PTS/DTS de 33 bits**.
- **`TsMuxer`** — reconstruye PAT/PMT, empaqueta secciones PSI, genera cabeceras
  PES y packetiza con PCR en el primer paquete de vídeo.
- **`StreamMuxer.muxTs(videoPath, audioPath, output)`** — remux TS→TS con
  alineación de PTS, para unir una pista de vídeo y una rendition de audio HLS
  separada en un único `.ts`.
- **`IsoBmffInspector`** — inspección de cajas `ftyp/moov/moof/mdat/styp` para
  fMP4.
- **`NativeFfmpeg`** — si existe un binario `ffmpeg` (env `FFMPEG_PATH` o PATH),
  se usa como acelerador (`-c copy -movflags +faststart`); si no, se usa el muxer
  Dart. **Nunca es un requisito.**

`StreamMuxer.finalize` decide: concatenación directa para fMP4/MP4, `muxTs` para
TS con audio separado, y `remuxNative` cuando está disponible.

---

## 3. Reproductor Xuper

`XuperPlayerScreen` (`ui/player_screen.dart`):

- **Landscape forzado** (`SystemChrome.setPreferredOrientations`), modo
  `immersiveSticky` y `WakelockPlus.enable()` durante la reproducción; todo se
  restaura en `dispose`.
- **Gestos**:
  - Mitad izquierda, swipe vertical → **brillo** (`screen_brightness`).
  - Mitad derecha, swipe vertical → **volumen** (`volume_controller`).
  - Arrastre horizontal → **seek** con indicador flotante de tiempo.
  - Doble toque: izquierda/derecha ±10 s, centro play/pause.
- **Panel lateral translúcido**: `AnimatedPositioned` + `ClipRect` +
  `BackdropFilter(blur 26)` con degradado blanco 10 % → negro 55 %. Secciones
  Calidad, Audio, Subtítulos y Acciones (descargar, siguiente episodio).
- **Botón flotante "Bloquear"**: oculta controles y bloquea gestos; `PopScope`
  impide salir mientras está bloqueado.
- **Subtítulos**: overlay con `SubtitleDocument.cueAt` (búsqueda binaria) y
  carga diferida vía `SubtitleLoader`.
- **Fuentes locales**: si la variante apunta a `file://` o una ruta absoluta, se
  usa `VideoPlayerController.file`, de modo que las descargas se reproducen sin
  red.

`showSourcePicker` (`ui/source_picker.dart`) abre un *bottom sheet* que ejecuta
la extracción, muestra el flujo de eventos por proveedor, agrupa las variantes
con *chips* de audio/protocolo/subtítulos/`LIVE`, y permite **reproducir** o
**descargar** cada una.

---

## 4. Configuración

### 4.1 `--dart-define`

| Define | Uso |
| --- | --- |
| `CATALOG_BASE` | URL base del catálogo (búsqueda y detalle) |
| `CATALOG_SEARCH` | Plantilla de búsqueda, p. ej. `{base}/buscar?q={query}` |
| `CATALOG_RESULT_SELECTOR` | Selector CSS de las tarjetas de resultado |

Sin `CATALOG_BASE` la app funciona en **modo demo** con streams públicos
(Apple BipBop, Mux, Sintel, Big Buck Bunny) e Internet Archive.

### 4.2 Build

```bash
flutter pub get
flutter analyze                       # 0 issues
flutter build apk --release \
  --dart-define=CATALOG_BASE=https://ejemplo.tld
```

El workflow `.github/workflows/build-apk.yml` compila en CI (Flutter 3.24.5,
Java 17), ejecuta `flutter analyze` como *gate* y publica el artefacto
`oxyy-apk`.

---

## 5. Nota legal y de alcance

- El motor **no** implementa ningún bypass de DRM ni de protecciones de acceso.
  El descifrado **AES-128-CBC** incluido es el transporte estándar de HLS
  (RFC 8216, `#EXT-X-KEY`), no un sistema DRM (Widevine/PlayReady/FairPlay).
- Los proveedores específicos de sitios **no** están codificados en duro: se
  configuran vía `--dart-define` (`ConfigurableHtmlProvider`) o se resuelven con
  la URL que aporte el usuario (`DirectLinkProvider`). La responsabilidad del uso
  recae en quien despliega la app.
- `PublicShowcaseProvider` e `InternetArchiveProvider` usan exclusivamente
  contenido público y APIs abiertas.
