# Changelog

Historial de versiones públicas de Miusicx. El formato sigue [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) y [Semantic Versioning](https://semver.org/).

## [Unreleased]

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

[0.2.0]: https://github.com/SphereTicx-Co/Miusicx/releases/tag/v0.2.0
[0.1.0]: https://github.com/SphereTicx-Co/Miusicx/releases/tag/v0.1.0
