# Changelog

Historial de versiones públicas de Miusicx. El formato sigue [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) y [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.5.0] - 2026-12-18

### Added

- Letras estáticas y sincronizadas desde etiquetas o archivos locales. El editor permite marcar versos, ajustar el desfase, guardar borradores e importar y exportar LRC o TXT.
- Apertura temporal de archivos de audio desde otras aplicaciones de Android.
- Temporizador por tiempo o número de canciones, con fundido de salida opcional.
- Listas inteligentes por actividad y favoritas, importación y exportación M3U/M3U8 y varias colas guardadas. Se pueden reordenar las pistas y cambiar de cola en pausa.
- Historial con tiempo escuchado por pista, canciones nunca escuchadas, posibles duplicados y favoritos de álbumes y artistas.

### Changed

- APK universal para ARM de 32 bits, ARM64 y x86-64. Android 7.0 sigue siendo el mínimo.
- La biblioteca conserva hasta 20 000 registros de etiquetas y usa las carátulas locales para representar a los artistas.

### Fixed

- La mezcla conserva las canciones elegidas para reproducir a continuación y la cola mantiene visible la pista activa.
- El editor evita perder borradores cuando coinciden varias operaciones de guardado.

### Known Issues

- La búsqueda opcional de letras en LRCLIB puede fallar en Android. La lectura y edición de letras locales funcionan sin conexión.

## [0.4.2] - 2026-12-12

### Added

- Filtros de canciones por género, carpeta (directa o con subcarpetas), año, duración, incorporación, favoritas y playlist. Los criterios de un mismo grupo se suman y los de grupos distintos se combinan, con búsqueda de criterios y consulta contextual.
- Selección múltiple en las listas de canciones con pulsación larga, arrastre y teclado (Ctrl, Shift y Ctrl+A). Las acciones por lote permiten reproducir, añadir a la cola, reproducir a continuación, añadir a una playlist, marcar o quitar favoritas y compartir varias canciones.
- Secciones alfabéticas fijas (# y A–Z) con encabezados persistentes y barra de arrastre con la letra activa en Inicio, Artistas y resultados de búsqueda.
- Panel de filtros compartido entre Buscar y los resultados de canciones, con el mismo índice de búsqueda reutilizado.
- Reproducción aleatoria por contexto en álbumes, artistas, listas, carpetas, géneros, búsqueda y biblioteca, usando las pistas visibles y el motor existente.

### Changed

- Inicio retira la fila de filtros locales y usa el índice alfabético compartido; conserva el carrusel de escuchadas recientemente y abre la selección desde la barra principal.
- Recientes y Más escuchadas usan el historial de reproducción. Restablecer los filtros conserva la consulta escrita y el cambio de tipo de contenido limpia los criterios de canción incompatibles.
- Compartir admite varias canciones a la vez y las acciones de selección incluyen reproducir a continuación.
- Las búsquedas de metadatos y portadas reintentan una vez los errores 502 y 504, informan del proveedor ocupado, distinguen fallos de DNS y TLS, prueban una consulta alternativa por título si el álbum no coincide y filtran los resultados por artista.

### Fixed

- La conexión con el motor de reproducción no duplica la suscripción y se recupera si el flujo se cierra. La portada ya no se mezcla al cambiar de pista durante un salto ni después de editar etiquetas.
- Las favoritas por lote actualizan el estado del reproductor y la notificación, y el refresco tras editar una pista espera a ambos canales.
- Las cachés de etiquetas, retratos y carátulas se protegen ante limpiezas y escaneos parciales. Las descargas descartadas no vuelven a la caché después de vaciarla.
- Un fallo puntual de red en las búsquedas en línea ya no deja la sesión marcada como sin conexión.

### Performance

- La lista de canciones solo calcula los límites de sección de forma anticipada y virtualiza las filas; el índice se construye fuera del hilo principal y se reutiliza mientras no cambian las listas ni la actividad.
- El filtrado se procesa en bloques para no bloquear el hilo principal en bibliotecas grandes.

### Known Issues

- La validación funcional y visual manual de esta entrega en Android queda pendiente.
- El primer escaneo de bibliotecas grandes puede seguir siendo costoso, y los archivos sin fecha o tamaño fiables se releen en cada escaneo.
- La lectura de letras LRC y el apagado programado siguen pendientes.

## [0.4.0] - 2026-12-12

### Added

- Géneros en Biblioteca con collages, recuentos de canciones y álbumes y agrupación «Sin género». Las ediciones de etiquetas actualizan la clasificación.
- Navegación por carpetas autorizadas con ruta, última ubicación y reproducción del nivel actual o de todo el árbol. Se pueden añadir canciones o colecciones a la cola y a las playlists.
- Aleatorio dinámico predeterminado con historial persistente. Tras retroceder, Siguiente busca otra canción si hay alternativas. Ajustes permite elegir el orden clásico estable.
- Información, ubicación y uso compartido de canciones. Edición local de etiquetas y portadas, con escritura opcional confirmada en archivos compatibles.
- Búsqueda opcional de metadatos y portadas con MusicBrainz, Cover Art Archive, Wikidata y Wikimedia Commons.

### Changed

- Paneles de opciones integrados en el reproductor y la biblioteca. Caché de imágenes, collages y consultas en memoria y disco con controles en Ajustes.
- Los controles del reproductor, la notificación y la pantalla de bloqueo usan el mismo historial de reproducción.

### Known Issues

- Al actualizar, la primera lectura de géneros renueva el índice de etiquetas y puede tardar en bibliotecas grandes. Las búsquedas en línea dependen de la disponibilidad de los proveedores.
- Esta entrega se ha preparado para Android arm64-v8a. La validación funcional y visual en dispositivo queda pendiente.


## [0.3.5] - 2026-12-12

### Added

- Menús contextuales compartidos con iconos Lucide y superficie Inferno en canciones, listas y reproductor.
- Navegación alfabética A–Z fija en Inicio, visible desde el primer momento, con pulsación y arrastre.
- Portada única de artista en búsqueda, artistas y detalle: retrato cuando existe, con créditos consultables, y collage de carátulas de la colección como alternativa. Se usa una sola portada cuando el artista tiene menos de cuatro álbumes.

### Changed

- La búsqueda admite filtros por tipo sin escribir una consulta y agrupa canciones, álbumes, artistas, listas y el resto de canciones. La escritura espera 160 ms antes de filtrar.
- El índice alfabético ya no depende del desplazamiento: mantiene su posición y su tamaño con la lista de canciones.

### Performance

- Las consultas de retratos se serializan de una en una y descartan la descarga si el artista dejó de estar visible al liberarse el turno.
- El collage reutiliza sus carátulas en una caché en memoria acotada mientras la lista de pistas no cambia, y comparte la caché de carátulas existente.

## [0.3.0] - 2026-12-10

### Added

- Búsqueda local de canciones, álbumes, artistas y listas, con filtros por tipo.
- Vistas de artistas y retratos opcionales de Wikimedia Commons con créditos y disponibilidad sin conexión. Las descargas se activan en la pantalla Artistas.

### Changed

- Reproductor Inferno con un fondo que toma los colores de la carátula, transiciones sincronizadas y posiciones estables cuando cambian los metadatos.
- Selección directa de pistas en la cola. «Limpiar» conserva la pista activa y su posición. Se retiró «Guardar como lista».
- Las listas muestran collages de carátulas, permiten añadir canciones desde el menú y mantienen la superficie oscura durante el reordenamiento.
- Inicio incorpora un índice alfabético visible desde el principio que admite pulsación y arrastre. También se ajustaron los paneles de álbumes y la navegación en los detalles.
- Los controles multimedia de Android sincronizan los saltos, reproducción, aleatorio y repetición con el motor. Los botones visibles dependen de la versión de Android y del fabricante.
- El código se distribuye bajo GPL-3.0-only.

### Performance

- Caché acotada en disco y memoria para carátulas y retratos. Las carátulas se reutilizan según el tamaño del componente y se prepara por adelantado la de la siguiente pista.

### Known Issues

- Las pantallas de Letras y Temporizador están disponibles. La lectura de archivos LRC y el apagado programado siguen pendientes.
- Las carátulas de archivos sin fecha de modificación o tamaño fiable solo se guardan durante la sesión.

## [0.2.0] - 2026-12-10

### Performance

- Guardar la posición de reproducción ya no reescribe toda la cola: el progreso se guarda en un archivo aparte asociado a la cola actual.
- La caché de etiquetas conserva sus entradas válidas en bibliotecas con más de 4096 archivos, en lugar de descartarlas durante el propio escaneo. Los archivos que no caben en la caché se siguen leyendo mediante SAF.
- El escaneo y la consulta de actividad comparten una sola lectura de la base de datos, en lugar de dos lecturas completas por escaneo.
- La codificación de carátulas se ejecuta fuera del hilo principal, tanto en el minirreproductor como en el reproductor completo.

### Improved

- Inicio y Biblioteca agrupan los artistas una única vez por escaneo y reutilizan las colecciones de recientes, añadidas, más escuchadas y favoritas mientras no cambie la actividad.
- La búsqueda se desactiva mientras la biblioteca no dispone de resultados.

### Known Issues

- El primer escaneo de bibliotecas grandes puede tardar; los archivos sin fecha o tamaño fiables se vuelven a leer en cada escaneo.

## [0.1.0] - 2026-12-09

### Added

- Reproductor local para Android con controles en segundo plano, aleatorio y repetición.
- Biblioteca de carpetas autorizadas con búsqueda local y vistas de álbumes y artistas.
- Listas manuales, favoritos, historial de escuchas y canciones añadidas recientemente.
- Carátulas incrustadas, cola de reproducción y minirreproductor.

### Known Issues

- El primer escaneo de bibliotecas grandes puede tardar.

[0.5.0]: https://github.com/SphereTicx/Miusicx/releases/tag/v0.5.0
[0.4.2]: https://github.com/SphereTicx/Miusicx/releases/tag/v0.4.2
[0.4.0]: https://github.com/SphereTicx/Miusicx/releases/tag/v0.4.0
[0.3.5]: https://github.com/SphereTicx/Miusicx/releases/tag/v0.3.5
[0.3.0]: https://github.com/SphereTicx/Miusicx/releases/tag/v0.3.0
[0.2.0]: https://github.com/SphereTicx/Miusicx/releases/tag/v0.2.0
[0.1.0]: https://github.com/SphereTicx/Miusicx/releases/tag/v0.1.0
