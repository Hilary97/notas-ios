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

## Tasks

| ID | Spec | Ruta | Qué entrega | Commit |
| --- | --- | --- | --- | --- |
| T1 | S2, S4 | inline | Esqueleto: `project.yml`, `NotasKit/Package.swift`, `Song`, `Prefs`, `Normalize`, `Store` JSON local + tests | hecho |
| T2 | S3 | delegado | `Search` (índice invertido, ranking, prefijos, siglas, frases) + `Highlight` + tests | — |
| T9 | S3 | delegado | `Html` (tokenizer tolerante) base para importadores | — |
| T3 | S3 | delegado | `Duplicates` (mismo título, letra idéntica, Jaccard) + tests | — |
| T4 | S3 | delegado | Importadores: `Tar`, `Znote`, `ImportHtml`, `ImportFiles` + tests | — |
| T5 | S3, S4 | delegado | `Backup` (export/parse/merge) + `EditorDraft` + tests | — |
| T6 | S3 | delegado | Motor `AutoScroll` (acumulador flotante, tope de frame 100 ms, freno final, reinicio) + tests | — |
| T7 | S3 | inline | Capa SwiftUI: tokens de tema, lista, búsqueda, menú, selección/dock, lector, modo evento (auto-scroll + pantalla despierta), editor, diálogo de importar/exportar | — |
| T8 | S2, S5 | inline | `xcodegen generate`, README del proyecto, verificación final | — |

Boundary de entrega: commits en el proyecto nuevo (`Developer/notas-ios`, repo propio) si el dueño lo pide; push/PR quedan a su decisión.

## Log

L1. «muy bien ahora vamos hacer una app nativa en la ruta /User/hilarionavajimenez/Developer. con todad estas especificaciones de esta app»
L2. Decisiones del dueño: stack «SwiftUI iOS (XcodeGen)» y alcance «Paridad completa con la web».
L3. Entorno: `xcodebuild` falla («requires Xcode, but active developer directory is a CommandLineTools instance»); `xcodegen` y `swift 6.4.2` disponibles. La verificación ejecutable será `swift test` sobre `NotasKit`; la capa SwiftUI se valida con `xcodegen generate` y revisión estructural.
L4. Entorno corregido: Xcode 27.3 está en /Applications/Xcode.app; con `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` corren `swift test`, `xcodebuild` y simuladores (el `xcode-select` global sigue apuntando a CommandLineTools, así que todos los comandos llevan el env var). Inventario del comportamiento web obtenido con `gentle-ai-explore` (task mxs9wpy6-1-622o).
L5. Evidencia T1: creado `/Users/hilarionavajimenez/Developer/notas-ios` con `project.yml` (XcodeGen, bundle `dev.hilary.notas`, iOS 17, paquete local NotasKit), `NotasKit/Package.swift` (swift 6, iOS 17/macOS 14), `Sources/NotasCore/{Song,Prefs,Normalize,SongStore}.swift` y `Notas/NotasApp.swift` mínimo. `DEVELOPER_DIR=… swift test` → 21 tests verdes (Song 3, Prefs 6, Normalize 5, SongStore 7); un fallo inicial de test propio corregido (`lastSongId` nil se omite del JSON en vez de escribirse null). El store nativo es un JSON `songs.json` con escritura atómica y el mismo contrato (list/get/put/del/bulkMerge/bulkDelete/count/clear) y misma forma JSON que el backup web.
