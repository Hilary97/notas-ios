# Notas iOS — app nativa de letras con paridad completa

- Feature: `notas-ios` · destino `/Users/hilarionavajimenez/Developer/notas-ios`
- Stack: Swift 6 + SwiftUI, proyecto XcodeGen (`project.yml`), lógica portable en SwiftPM `NotasKit` (`swift test` en macOS porque esta máquina no tiene Xcode: `xcodebuild` no corre)
- Origen de la paridad: este repo (`README.md`, `design/system.md`, `src/**`)

## Specs

S1. «muy bien ahora vamos hacer una app nativa en la ruta /User/hilarionavajimenez/Developer. con todad estas especificaciones de esta app»
    — App nativa en `/Users/hilarionavajimenez/Developer/notas-ios` con las especificaciones de la app web de letras de este repo (`README.md` y «En el teléfono»).

S2. «SwiftUI iOS (XcodeGen)» — Stack elegido: Swift 6 + SwiftUI; proyecto generado con `project.yml` (XcodeGen), bundle `dev.hilary.notas`, iOS 17, carpeta `Developer/notas-ios`; la lógica se porta a un paquete SwiftPM `NotasKit` (producto `NotasCore`) para poder verificarla con `swift test` sin Xcode.

S3. «Paridad completa con la web» — Biblioteca, búsqueda (índice invertido, prefijos, siglas, frases), lector con A−/A+, modo evento (auto-scroll que arranca al entrar, velocidad 10–120 px/s en pasos de 5, pantalla despierta, pausa al apoyar el dedo, freno en la última línea), editor con borradores locales, importar (HTML pegado, HTML/Znote/JSON por archivo, tar), exportar/backup, temas claro/oscuro, etiquetas, duplicados, offline total (sin red ni assets remotos).

S4. Datos y respaldo: la biblioteca vive en el dispositivo, las preferencias se recuerdan entre sesiones (tema, tamaño de letra, tamaño de títulos, última canción, velocidad) y el respaldo JSON restaura con merge por `id` ganando la copia más nueva (nunca borra).

S5. Verificación: `swift test` en `NotasKit` cubre la lógica portada; `xcodegen generate` debe producir el `.xcodeproj`; la compilación de la capa SwiftUI con Xcode queda pendiente si la máquina no tiene Xcode.

S6. «Vamos a hacer un scritp como el que hiciste en app-cambio, para que se haga el deploy automatico»
    — Deploy al iPhone físico con renovación del perfil de 7 días (Personal Team `26FK2RH8F9`), instalación y relanzado automáticos, más LaunchAgent diario, con la misma forma que `app-cambio-iphone/tools/refresh-signing.sh`.

## Tasks

| ID | Spec | Ruta | Qué entrega | Commit |
| --- | --- | --- | --- | --- |
| T1 | S2, S4 | inline | Esqueleto: `project.yml`, `NotasKit/Package.swift`, `Song`, `Prefs`, `Normalize`, `Store` JSON local + tests | hecho |
| T2 | S3 | delegado | `Search` (índice invertido, ranking, prefijos, siglas, frases) + `Highlight` + tests | hecho |
| T3 | S3 | delegado | `Duplicates` (mismo título, letra idéntica, Jaccard) + tests | hecho |
| T4 | S3 | delegado | Importadores base: `Html` (parser tolerante + `htmlToLyrics`), `Tar`, `Znote` + tests | `aec6c8f` |
| T9 | S3 | delegado | `ImportHtml` (estrategias de canción) + `ImportFiles` (clasificación, cuadernos, fallos) + tests | `c7f01c7` |
| T10 | S3 | delegado | `Notas/ImportView.swift` + compilación de la app para iOS Simulator y arreglo de errores de la capa SwiftUI | hecho (incluido en el commit de la app) |
| T5 | S3, S4 | delegado | `Backup` (export/parse/merge) + `EditorDraft` + tests | hecho |
| T6 | S3 | delegado | Motor `AutoScroll` (acumulador flotante, tope de frame 100 ms, freno final, reinicio) + tests | hecho |
| T7 | S3 | inline | Capa SwiftUI: tokens de tema, lista, búsqueda, menú, selección/dock, lector, modo evento (auto-scroll + pantalla despierta), editor, diálogo de importar/exportar | hecho |
| T8 | S2, S5 | inline | `xcodegen generate`, README del proyecto, verificación final | hecho |
| T11 | S6 | delegado | Deploy automático al iPhone: `tools/refresh-signing.sh`, LaunchAgent y `DEPLOY.md` portados de `app-cambio-iphone` | `3ba96aa` |

Boundary de entrega: commits en el proyecto nuevo (`Developer/notas-ios`, repo propio) si el dueño lo pide; push/PR quedan a su decisión.

## Log

L1. «muy bien ahora vamos hacer una app nativa en la ruta /User/hilarionavajimenez/Developer. con todad estas especificaciones de esta app»
L2. Decisiones del dueño: stack «SwiftUI iOS (XcodeGen)» y alcance «Paridad completa con la web».
L3. Entorno: `xcodebuild` falla («requires Xcode, but active developer directory is a CommandLineTools instance»); `xcodegen` y `swift 6.4.2` disponibles. La verificación ejecutable será `swift test` sobre `NotasKit`; la capa SwiftUI se valida con `xcodegen generate` y revisión estructural.
L4. Entorno corregido: Xcode 27.3 está en /Applications/Xcode.app; con `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` corren `swift test`, `xcodebuild` y simuladores (el `xcode-select` global sigue apuntando a CommandLineTools, así que todos los comandos llevan el env var). Inventario del comportamiento web obtenido con `gentle-ai-explore` (task mxs9wpy6-1-622o).
L5. Evidencia T1: creado `/Users/hilarionavajimenez/Developer/notas-ios` con `project.yml` (XcodeGen, bundle `dev.hilary.notas`, iOS 17, paquete local NotasKit), `NotasKit/Package.swift` (swift 6, iOS 17/macOS 14), `Sources/NotasCore/{Song,Prefs,Normalize,SongStore}.swift` y `Notas/NotasApp.swift` mínimo. `DEVELOPER_DIR=… swift test` → 21 tests verdes (Song 3, Prefs 6, Normalize 5, SongStore 7); un fallo inicial de test propio corregido (`lastSongId` nil se omite del JSON en vez de escribirse null). El store nativo es un JSON `songs.json` con escritura atómica y el mismo contrato (list/get/put/del/bulkMerge/bulkDelete/count/clear) y misma forma JSON que el backup web.
L6. Evidencia T2 (`Search.swift`, `Highlight.swift`): 41 tests nuevos (33 de búsqueda, 8 de resaltado) portando las reglas de `search.ts`/`highlight.ts`; dos expectativas propias del test corregidas durante el RED. Evidencia T3 (`Duplicates.swift`): 11 tests con las tres reglas, umbrales 40/20/0.75/0.40 y mejor candidato. Evidencia T5 (`Backup.swift`, `EditorDraft.swift`): 20 tests (10+10). Evidencia T6 (`AutoScroll.swift`): 17 tests, incluido el store con truncado a enteros y el hueco de 30 s. Suite completa en `NotasKit`: 110 tests verdes. Commit `845b71f` del repo nuevo.
L7. T4 (primer intento, un solo escritor con 5 módulos) falló sin reporte final y no dejó archivos; relanzado partido en T4 (Html+Tar+Znote) y T9 (ImportHtml+ImportFiles).
L8. T7 en curso (inline): `Notas/Theme.swift` (tokens de styles.css), `AppModel.swift`, `Components.swift`, `SongListView.swift`, `ReaderView.swift`, `EventModeView.swift` (UIScrollView + CADisplayLink + `isIdleTimerDisabled`), `EditorView.swift`, `RootView.swift`, `NotasApp.swift`. `xcodegen generate` produce `Notas.xcodeproj` y resuelve el paquete local NotasKit. Falta `ImportView` (espera la API de T9).
L9. Evidencia T4 (`aec6c8f`): `Html.swift` (tokenizer tolerante, selectores, `htmlToLyrics`), `Tar.swift`, `Znote.swift` + 35 tests nuevos; suite 145 verde (`swift test`).
L10. Evidencia T9: `ImportHtml.swift` (4 estrategias en orden, dedupe por título|artista|primeros 200 normalizados, `ParsedHtml`) e `ImportFiles.swift` (`ImportFile`, `FileImport`, `BatchImport`, `readImportFile`, `readImportFiles`; etiqueta de cuaderno por carpeta, fallos exactos en español). 18 tests nuevos; suite 163 verde. Desvío deliberado: el filtro `closest(selector) === node` del JS es un no-op, así que Swift descarta contenedores anidados (mismo comportamiento en todas las páginas no anidadas y en todos los tests web).
L11. Evidencia T10: `Notas/ImportView.swift` (diálogo de importar: pegar HTML/JSON, elegir archivos y carpeta con rutas relativas para la etiqueta de cuaderno, vista previa con casillas, duplicados desmarcados y explicados, «Etiqueta de cuaderno», resumen `Detectado: …`, `Importar N`, textos de error exactos); `Theme.swift` recibió `import NotasCore` (usaba `Theme` de NotasCore). `xcodegen generate` + `xcodebuild -destination 'generic/platform=iOS Simulator'` → ** BUILD SUCCEEDED **; `swift test` → 163 tests verdes. Se quitó `*.xcodeproj` de `.gitignore` para versionar el proyecto generado.
L12. Límite del entorno: `xcrun simctl list runtimes` está vacío (no hay runtime de simulador instalado), así que no se puede instalar y lanzar la app en un simulador en esta máquina; la verificación ejecutable es la compilación y la suite de NotasKit. Queda pendiente para el dueño abrir `Notas.xcodeproj` en Xcode con un simulador o dispositivo.

L13. Cierre: verificación independiente del padre con `xcodebuild -destination 'generic/platform=iOS Simulator'` → ** BUILD SUCCEEDED ** y `swift test` en NotasKit → 163 tests, 0 fallos. Capa SwiftUI commiteada en `2235841`.
L14. Evidencia T11 (`3ba96aa`): `tools/refresh-signing.sh` (755, 20,8 KB) porta el flujo de app-cambio: chequeo de vencimiento con margen de 2 días y `--force`, aparta el perfil cacheado a `.build-device/profiles-backup/`, compila con `-allowProvisioningUpdates` (Release, `-destination "id=$UDID"`, proyecto XcodeGen), repone el perfil y reintenta si no hay uno nuevo, instala con reintentos por `devicectl`, registra estado solo tras instalar, relanza y avisa por ntfy/iMessage (config `~/Library/Application Support/Notas/notify.conf`). Exporta `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (override `NOTAS_DEVELOPER_DIR`) porque `xcode-select` apunta a CLT. Sin target de watch: se quitaron esas ramas. `tools/com.hilary.notas.refresh.plist` (label `com.hilary.notas.refresh`, diario 10:00 + RunAtLoad) y `tools/tests/refresh-signing.test.sh` (127 asserts) verdes; `bash -n` y `plutil -lint` OK; shellcheck no está instalado en la máquina. No se corrió el deploy real contra el iPhone (no pedido) ni se instaló el LaunchAgent.
L15. Deploy real (autorizado por el dueño): `tools/refresh-signing.sh --force` → apartó el perfil cacheado, compiló Release para el iPhone `00008140-000200893611801C`, Apple emitió perfil nuevo y el estado quedó en `.build-device/refresh-state` (`1798162104 00008140-000200893611801C`); instalado y relanzado, «OK: Notas is signed until 2026-12-24 19:28». El build real confirma que el equipo de firma `26FK2RH8F9` resuelve desde `project.yml`. LaunchAgent instalado en `~/Library/LaunchAgents/com.hilary.notas.refresh.plist` (label `com.hilary.notas.refresh`): `launchctl print` muestra `runs = 1`, `last exit code = 0`, y esa corrida (RunAtLoad) decidió «Nothing to do» con próximo refresh después de 2026-12-22 19:28. Avisos al teléfono omitidos porque no existe `~/Library/Application Support/Notas/notify.conf`.
L16. «Tambien me va a notificar en la app nty como lo hace la otra??» — faltaba la config: el script lee `~/Library/Application Support/Notas/notify.conf`, que no existía, así que los avisos se omitían. Con autorización del dueño («Reusar el mismo topic de Cambio») se copió el `notify.conf` de Cambio a Notas con permisos 600 (sin imprimir el topic). Prueba real: POST a `https://ntfy.sh/<topic>` con los mismos headers del script (`Title: Notas`, `Tags: bell`, `Priority: high`) → HTTP 200; el mensaje de prueba queda en la misma suscripción de ntfy que ya usa Cambio, con título «Notas».
L17. «Bien ya nada mas agrega el incono que tiene la web al al agbregar incio para que este en la app nativa para que se vea en mi iphone» — `tools/make-icon.mjs` (port del dibujo de `scripts/make-icons.mjs` de la web, sin dependencias) escribe `Notas/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` (PNG 1024×1024 RGB sin alfa, full-bleed sobre negro) con su `Contents.json`; `project.yml` fija `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`. `xcodegen generate` + `tools/refresh-signing.sh --force` → Release compilada con `CFBundleIconName = AppIcon` y `AppIcon60x60@2x.png`/`Assets.car` en el `.app`; instalada y relanzada en el iPhone (firmada hasta 2026-12-24 19:32); los avisos de ntfy salieron («phone alert sent to ntfy topic cambio...»).
