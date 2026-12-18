# Notas — app nativa de letras (iOS)

App de iOS para leer y editar letras de canciones **sin conexión**, con la misma
experiencia que la versión web de `notas`: biblioteca local, buscador al
instante, lector cómodo y **modo evento** a pantalla completa con auto-scroll y
pantalla despierta.

## Estructura

```
project.yml            proyecto XcodeGen (bundle dev.hilary.notas, iOS 17)
Notas.xcodeproj        generado por xcodegen generate (se versiona)
Notas/                 capa SwiftUI
  NotasApp.swift       entrada; inyecta AppModel
  RootView.swift       una columna en el teléfono, dos paneles en pantalla ancha
  AppModel.swift       biblioteca, preferencias, selección, editor, toasts
  Theme.swift          tokens de diseño (paleta oscuro/claro, escenario, métricas)
  SongListView.swift   encabezado, chips de etiquetas, resultados, buscador, FAB, dock
  ReaderView.swift     lector: título, artista, etiquetas, letra y barra inferior
  EventModeView.swift  modo evento: UIScrollView + CADisplayLink + pantalla despierta
  EditorView.swift     editor con borrador local y panel «Editar datos»
  ImportView.swift     importar HTML/JSON/Znote pegando o eligiendo archivos/carpeta
  Components.swift     resaltado de coincidencias, steppers, toast
  Assets.xcassets/AppIcon.appiconset/  ícono de la app (1024x1024)
tools/make-icon.mjs    regenera el ícono con el mismo dibujo que la web
NotasKit/              paquete SwiftPM con la lógica portable (NotasCore)
  Sources/NotasCore/
    Song.swift         Song, SongDraft, emptySong, newId
    Prefs.swift        preferencias con clamps y defaults
    Normalize.swift    minúsculas, sin acentos, puntuación colapsada
    SongStore.swift    biblioteca en songs.json con escritura atómica
    Search.swift       índice invertido, ranking, prefijos, siglas, frases
    Highlight.swift    rangos de coincidencia sobre el texto original
    Duplicates.swift   mismo título, letra idéntica (≥40), Jaccard ≥0.75/0.40
    Html.swift         tokenizer tolerante, selectores y htmlToLyrics
    Tar.swift          lector mínimo de tar
    Znote.swift        cuadernos .znote (Note.znel)
    ImportHtml.swift   estrategias de canción (contenedores, títulos, pre, página)
    ImportFiles.swift  clasificación por archivo, cuadernos y fallos
    Backup.swift       respaldo JSON {app, version, exportedAt, songs}
    EditorDraft.swift  borradores letras.editorDraft.<id>
    AutoScroll.swift   motor determinista del auto-scroll del modo evento
  Tests/NotasCoreTests/ 163 pruebas
```

## Compilar y correr

```bash
# regenerar el proyecto si cambia project.yml o los fuentes de Notas/
xcodegen generate
open Notas.xcodeproj
```

Por línea de comandos (esta máquina tiene Xcode en `/Applications/Xcode.app`
pero `xcode-select` apunta a CommandLineTools, por eso el `DEVELOPER_DIR`):

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project Notas.xcodeproj -scheme Notas \
  -destination 'generic/platform=iOS Simulator' build

cd NotasKit
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

## Deploy al iPhone

La app firma con un *Personal Team* y su perfil vence a los 7 días: hay un script que lo
renueva, recompila, instala y relanza solo (`tools/refresh-signing.sh`, LaunchAgent diario).
Todo está explicado en **[DEPLOY.md](DEPLOY.md)**.

## Qué hace (paridad con la web)

- **Biblioteca local**: las letras viven en `Application Support/notas/songs.json`
  (escritura atómica; un archivo corrupto carga como biblioteca vacía). Nada pide
  red. El JSON de cada letra tiene la misma forma que el respaldo web.
- **Buscador**: índice invertido por campo, insensible a mayúsculas, acentos y
  puntuación; multi-palabra con relajación progresiva; prefijo en la última
  palabra salvo espacio final; siglas del título (`cdl`, `cl`); `"frase entre
  comillas"`; ranking título > siglas > artista > etiquetas > letra; límite 200.
- **Lector**: A−/A+ entre 16 y 40 (19 por defecto), título/artista/etiquetas,
  resaltado de los términos buscados.
- **Modo evento**: fondo negro puro y letra blanca en ambos temas; entra con la
  barra del lector; **el auto-scroll arranca solo al entrar, siempre desde la
  primera línea** (aunque el escenario conserve el offset de la visita anterior;
  10–120 px/s, paso
  de 5, 30 por defecto, guardado en preferencias), frena en la última línea, se
  pausa mientras apoyás el dedo y retoma al soltar, y un toque muestra u oculta
  el panel flotante (A−/A+, play/pausa, velocidad, Salir). Mantiene la pantalla
  despierta con `isIdleTimerDisabled`.
- **Editor**: letra a pantalla completa con la tipografía del lector; Cancelar y
  Guardar arriba; «Editar datos» pliega título, artista, etiquetas tocables +
  «+ Nueva» y «Borrar letra»; borrador local por letra; «La letra necesita un
  título.» si falta el título.
- **Importar**: pegar HTML/JSON o elegir archivos y carpetas (`.znote`, `.znel`,
  `.html`, `.json`); vista previa con casillas; duplicados desmarcados y
  explicados (`ya está: "T"`, `misma letra que "T"`, `muy parecida a "T" (NN%
  igual)`); etiqueta de cuaderno detectada por carpeta; backups con merge por
  `id` (gana la copia más nueva, nunca borra).
- **Exportar**: respaldo JSON descargable/exportable como `letras-AAAA-MM-DD.json`
  vía la hoja de compartir.
- **Borrar**: una letra desde el editor; varias con Seleccionar → Borrar N;
  toast con **Deshacer**. Solo se borran las que están filtradas a la vista.
- **Tema**: claro/oscuro desde el menú ⋯, con los mismos tokens de color.

## Límites conocidos

- El auto-scroll corre con `CADisplayLink` y escribe `contentOffset` entero:
  igual que en la web, el acumulador es flotante para que las velocidades lentas
  no se pierdan.
- Los cuadernos Znote se leen uno por archivo (`.znote`); no hay `.znb`
  comprimido.
- La búsqueda no tolera errores de tipeo (sí prefijos, acentos y siglas).
- Sin sincronización entre dispositivos: el respaldo JSON es el puente.
- La importación de carpetas ignora archivos ocultos (`.DS_Store`).
