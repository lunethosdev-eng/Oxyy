# Oxyy — Motor de streaming + interfaz Liquid Glass

Oxyy es una app Flutter (Cupertino) de catálogo y reproducción de anime. Sobre la
capa de datos (motor de extracción, descargas y reproductor Xuper) se ha
reconstruido **toda la interfaz**: `main.dart` pasó de 1.846 líneas a un punto de
entrada de ~120, cada pantalla vive en su propio archivo, la navegación es una
**píldora flotante de Liquid Glass** que se compacta al hacer scroll y se añaden
tres funciones de producto (Match de catálogo, Estadísticas y Watch Party).

```
lib/
├── main.dart                  # Arranque: estado global + onboarding/shell
├── theme/
│   ├── oxyy_colors.dart       # Paleta única + helper oxText()
│   └── motion.dart            # Springs, curvas y rubber-banding
├── data/
│   ├── models.dart            # Anime, WatchEntry, FriendProfile, WatchStats…
│   └── catalog.dart           # Catálogo semilla, avatares, badges, match, stats
├── state/
│   ├── app_state.dart         # AppState (ChangeNotifier) + AppScope
│   └── shell_state.dart       # Pestaña activa + colapso de la nav
├── widgets/
│   ├── liquid_glass.dart      # BackdropFilter + borde especular + aberración
│   ├── liquid_button.dart     # Botón con spring, tilt 3D y drag-off
│   ├── glass_nav_bar.dart     # Píldora flotante que se compacta
│   ├── glass_sheet.dart       # Bottom sheet con blur y arrastre
│   ├── glass_toggle.dart      # Switch con pulgar elástico
│   ├── glass_slider.dart      # Slider estilo Centro de Control
│   ├── anime_card.dart        # Tarjeta de portada con progreso
│   └── oxyy_bits.dart         # SectionHeader, StatRing, MiniBarChart, chips
├── screens/
│   ├── onboarding_screen.dart # 2 páginas + registro local
│   ├── main_shell.dart        # Stack de secciones + nav flotante
│   ├── home_screen.dart       # Hero, fila Match, stats, tendencias
│   ├── search_screen.dart     # Búsqueda con debounce + grid
│   ├── party_screen.dart      # Watch Party (lobby + sala sincronizada)
│   ├── profile_screen.dart    # Banner, avatar, insignias, ajustes
│   ├── stats_screen.dart      # Resumen tipo Wrapped
│   └── match_screen.dart      # Código propio + vinculación + match
├── engine/                    # (sin cambios) extracción, HLS, muxer, descargas
│   ├── models.dart · js_unpacker.dart · hls.dart · aes.dart
│   ├── providers.dart · subtitles.dart · muxer.dart · downloader.dart
└── ui/
    ├── scraper_flow.dart      # Motor de scraping + hojas de servidores
    ├── source_picker.dart     # Selector de fuentes (glass sheet)
    ├── player_screen.dart     # Reproductor Xuper
    └── downloads_screen.dart  # Descargas con progreso y MB/s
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

## 4. Arquitectura de interfaz

### 4.1 Separación en archivos

`main.dart` sólo hace tres cosas: inicializa `WidgetsFlutterBinding`, carga
`AppState` desde `shared_preferences` y monta `OxyyApp` → `_Root`, que hace un
cross-fade de 450 ms entre `OnboardingScreen` y `MainShell`. Ninguna pantalla
importa otra pantalla salvo para navegar; el estado compartido viaja por dos
`InheritedNotifier`: `AppScope` (datos de usuario, historial, amigos, ajustes) y
`ShellScope` (pestaña activa + colapso de la nav).

`MainShell` usa un `IndexedStack`, así que cada sección conserva su scroll y sus
controladores al cambiar de pestaña, y aplica un `FadeTransition` +
`SlideTransition` de 12 px al entrar.

### 4.2 Nav flotante que se compacta

`GlassNavBar` es una única píldora `LiquidGlass` (`borderRadius: 999`,
`blur: 28`, `elevation: 18`) a 18 px sobre el *safe area*. En lugar de
intercambiar widgets, **interpola anchos** con un `AnimationController.unbounded`
gobernado por `SpringSimulation(OxyySpring.nav)` (stiffness 340, damping 26):

| Elemento | Expandida | Compacta |
| --- | --- | --- |
| Ítems inactivos | `itemW` | 0 (recortados con `ClipRect` + `OverflowBox`) |
| Ítem activo | `itemW` | 58 px (sólo icono) |
| Avatar | 0 | 44 px |

`ShellState.onScrollDelta()` acumula el delta con histéresis: colapsa tras 40 px
hacia abajo y se expande en cuanto el usuario sube 24 px. Como el avatar del
header del Home se desvanece (`AnimatedOpacity`) justo cuando el del nav aparece,
la foto **parece viajar** del header a la nav sin necesidad de `Hero`.

### 4.3 Físicas y animaciones

`theme/motion.dart` centraliza los parámetros del *skill* de Liquid Glass:

- `interactive` — `mass 1.0, stiffness 380, damping 28` (~280 ms, sin rebote).
- `bouncy` — `mass 1.0, stiffness 320, damping 22` (~4 % de sobrepaso, 380 ms).
- `spatial` — `mass 1.2, stiffness 260, damping 30` (~450 ms).
- `nav` — `mass 1.0, stiffness 340, damping 26` para la cápsula deslizante.
- `rubberBand(x, d)` = `(0.55·x·d)/(d + 0.55·x)`, tope `0.55·d`.
- `stretchPulled` / `stretchPerpendicular` para el estiramiento anisotrópico.

`LiquidButton` normaliza el punto de contacto (`-1…1`), aplica `scale 0.94` si el
toque cae en la zona central (`|nx| < 0.2 && |ny| < 0.2`) o un tilt
`rotateX = -ny·4°`, `rotateY = nx·4°` con traslación de 2 px si cae en el borde,
y libera con `SpringSimulation(OxyySpring.bouncy)`. Un arrastre de más de 24 px
fuera del botón cancela la pulsación (histéresis), y un toque rápido completa al
menos el 85 % de la escala de entrada antes de disparar `onPressed`.

`GlassToggle` ensancha el pulgar de 27 a 34 px en 110 ms al tocarlo, permite
arrastrarlo con rubber-band de 3 px y decide por proporción > 0.5. `GlassSlider`
se estira a `scaleX 1.03 / scaleY 1.06` en 140 ms (1.07/0.95 al sobrepasar el
límite) y mueve el valor por **delta relativo**, no por salto absoluto.

`showGlassSheet` monta un `BackdropFilter(blur 30)` con radio superior de 38 px,
arrastre con rubber-band y descarte a `dy > 35 %` de la altura o
`vy > 800 px/s`.

### 4.4 Liquid Glass real

`widgets/liquid_glass.dart` combina `ClipRRect` + `BackdropFilter` +
`ImageFilter.blur`, un tinte translúcido y un `CustomPainter`
(`_InnerChromaticRimPainter`) que dibuja la **aberración cromática sólo en el
perímetro interior**: tres trazos (cian, magenta, amarillo) con
`BlendMode.plus` y `MaskFilter.blur`, cuyo ángulo depende de un `phase` de 8 s y
de la posición del puntero (`Listener`). Encima, un `SweepGradient` de brillo
especular y un borde de 1 px blanco al 14 %. Si el usuario desactiva el efecto
(`glassEnabled`) o reduce el movimiento (`reduceMotion`), el widget degrada a un
tinte plano sin blur ni animación.

---

## 5. Funciones nuevas

### 5.1 Perfil compartido / Match de catálogo

Cada usuario tiene un **código de 6 caracteres** (`AppState.myCode`) derivado de
su nombre. Al vincular el código de otra persona, `friendFromCode()` genera de
forma **determinista** (hash del código → nombre, avatar y listas) un
`FriendProfile` con sus pendientes y vistos, sin backend ni red. `computeMatch()`
calcula la intersección con la lista propia mediante índice de Jaccard
(`|A∩B| / |A∪B|`) y devuelve `shared`, `onlyMine`, `onlyTheirs` y `percent`.

- `MatchScreen`: muestra el código propio (copiable), el campo de vinculación con
  validación (longitud mínima, no vincularse a sí mismo), una tarjeta por amigo
  con `StatRing` de porcentaje, chips de títulos en común y botón de desvincular.
- `HomeScreen`: si existe un mejor match, inserta automáticamente la fila
  **"Match con {nombre}"** con las series/películas que ambos tienen pendientes.

### 5.2 Estadísticas de visualización

`WatchEntry` (título, género, estudio, minutos, episodio, fecha) se persiste en
`shared_preferences`; en el primer arranque se siembra un historial realista de
~58 entradas en 40 días (`seedHistory()`). `computeStats()` deriva:

- minutos y horas totales, episodios y títulos únicos;
- `byGenre` / `byStudio` ordenados por minutos;
- `byDay` (últimos 7 días) para el `MiniBarChart`;
- racha actual y racha más larga, día más activo, título y género favoritos.

`StatsScreen` lo presenta como un *Wrapped* disponible todo el año: tarjeta
degradada "TU AÑO EN OXYY", cuatro métricas en cristal, gráfico semanal,
rankings de géneros y estudios, y botón para copiar el resumen al portapapeles.

### 5.3 Watch Party nativo y multiplataforma

`PartyScreen` implementa el ciclo completo sin depender de extensiones de
navegador:

- **Lobby**: crear sala (código de 6 caracteres), unirse con código, lista de
  amigos y tarjeta de compatibilidad (Móvil / TV / Consola).
- **Sala**: badge "EN VIVO" pulsante, código copiable, reproductor 16:9 con
  play/pause, barra de progreso y tiempo; fila de participantes con anillo de
  voz cuando el micrófono está activo; controles de sincronización
  ("Pausar para todos" / "Reproducir", episodio anterior/siguiente) e indicador
  de anfitrión; cinco reacciones rápidas que flotan sobre el reproductor.
- El estado de reproducción (`_playing`, `_position`, `_episode`) es la única
  fuente de verdad de la sala, de modo que cualquier cliente que reciba ese
  estado queda sincronizado; el transporte real (WebSocket/WebRTC) se conecta en
  los métodos `_createRoom` / `_joinRoom` sin cambiar la UI.

### 5.4 Packs de assets: avatares y banners por anime

Las 7 fotos de perfil y los 9 banners incluidos son el set de
**Mairimashita! Iruma-kun**, y están pensados como el primer *pack*. El registro
vive en `lib/data/asset_packs.dart`:

```dart
AssetPack(id: 'iruma', anime: 'Mairimashita! Iruma-kun',
    avatars: ['assets/avatars/avatar1.jpg', ...],
    banners: ['assets/banners/banner1.jpg', ...]);
```

`kAvatars` y `kBanners` se **aplanan** a partir de `kAssetPacks`, así que todas
las pantallas (onboarding, perfil, hero de Home, avatar del nav, Match y Watch
Party) siguen leyendo las mismas listas. Para agregar otro anime más adelante
solo hay que copiar las imágenes y añadir un `AssetPack` al final de la lista;
el selector de perfil agrupa los avatares por anime de forma automática y el
crédito del pack se obtiene con `assetPackOf()` / `avatarPackLabel()`.

Reglas de compatibilidad: los índices elegidos se guardan en
`shared_preferences`, por lo que **los packs nuevos van al final** y nunca se
borran rutas ya registradas. Los detalles y el formato recomendado de las
imágenes están en `assets/README.md`.

---

## 6. Configuración

### 6.1 `--dart-define`

| Define | Uso |
| --- | --- |
| `CATALOG_BASE` | URL base del catálogo (búsqueda y detalle) |
| `CATALOG_SEARCH` | Plantilla de búsqueda, p. ej. `{base}/buscar?q={query}` |
| `CATALOG_RESULT_SELECTOR` | Selector CSS de las tarjetas de resultado |

Sin `CATALOG_BASE` la app funciona en **modo demo** con streams públicos
(Apple BipBop, Mux, Sintel, Big Buck Bunny) e Internet Archive.

### 6.2 Build

```bash
flutter pub get
flutter analyze                       # 0 issues
flutter test                          # 8 pruebas del dominio
flutter build apk --release \
  --dart-define=CATALOG_BASE=https://ejemplo.tld
```

El workflow `.github/workflows/build-apk.yml` compila en CI (Flutter 3.24.5,
Java 17), ejecuta `flutter analyze` como *gate* y publica el artefacto
`oxyy-apk`.

---

## 7. Nota legal y de alcance

- El motor **no** implementa ningún bypass de DRM ni de protecciones de acceso.
  El descifrado **AES-128-CBC** incluido es el transporte estándar de HLS
  (RFC 8216, `#EXT-X-KEY`), no un sistema DRM (Widevine/PlayReady/FairPlay).
- Los proveedores específicos de sitios **no** están codificados en duro: se
  configuran vía `--dart-define` (`ConfigurableHtmlProvider`) o se resuelven con
  la URL que aporte el usuario (`DirectLinkProvider`). La responsabilidad del uso
  recae en quien despliega la app.
- `PublicShowcaseProvider` e `InternetArchiveProvider` usan exclusivamente
  contenido público y APIs abiertas.
