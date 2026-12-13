<p align="center">
  <img src="assets/branding/miusicx_mark.webp" alt="Logotipo de Miusicx" width="96">
</p>

# Miusicx

Reproductor de música local de **SphereTicx** para Android. Organiza y escucha tu biblioteca sin conexión desde las carpetas que autorices.

![Android 7.0 o posterior](https://img.shields.io/badge/Android-7.0%2B-3DDC84)
![Flutter](https://img.shields.io/badge/Flutter-Dart-02569B)
[![Licencia GPL v3](https://img.shields.io/badge/Licencia-GPL%20v3-blue)](LICENSE)

## Características

- Biblioteca local por géneros, álbumes, artistas y carpetas con subcarpetas, con búsqueda local, filtros combinables por género, carpeta, año, duración, incorporación, favoritas y playlist, y navegación alfabética A–Z.
- Selección múltiple con pulsación larga, arrastre o teclado para reproducir, encolar, reproducir a continuación, añadir a una lista, marcar favoritas o compartir varias canciones.
- Reproducción en segundo plano con controles en la notificación y la pantalla de bloqueo.
- Cola, repetición y restauración de la sesión. El aleatorio dinámico guarda el historial y vuelve a elegir al avanzar tras retroceder. En Ajustes puedes elegir el modo clásico para mantener el orden mezclado.
- Reproducción por carpeta con opción de incluir subcarpetas. Puedes añadir canciones y colecciones a la cola o a una playlist.
- Edición de etiquetas y carátulas dentro de Miusicx. Para escribir en un archivo compatible debes confirmar el original en el selector de Android.
- Búsquedas opcionales de etiquetas y portadas que envían los términos de búsqueda a MusicBrainz, Wikidata o Wikimedia Commons. Las portadas también pueden proceder de Cover Art Archive. Puedes gestionar la caché en Ajustes.
- Listas manuales, favoritos, historial de escuchas y canciones añadidas recientemente.
- Carátulas incrustadas, minirreproductor e interfaz oscura Inferno.
- Retratos opcionales de Wikimedia Commons, con collage de tus propias carátulas cuando no hay retrato. Si activas las descargas, solo se consulta el nombre del artista y el retrato guardado queda disponible sin conexión.

## Descarga

La compilación oficial está disponible para **Android ARM64**. Descarga el APK desde [la última versión publicada](https://github.com/SphereTicx-Co/Miusicx/releases/latest).

## Desarrollo

El proyecto usa Flutter, Dart, Kotlin y las API de Android. Necesitas Flutter con Dart 3.14 o posterior, el SDK de Android, Java 17 o posterior y ADB.

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

Para compilar un APK ARM64 en modo release:

```sh
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

La firma de distribución usa las variables `MIUSICX_RELEASE_STORE`, `MIUSICX_RELEASE_ALIAS` y `MIUSICX_RELEASE_PASSWORD`. La clave PKCS#12 debe guardarse fuera del repositorio. Con el APK firmado puedes instalarlo mediante `adb install -r <archivo.apk>`.

## Estado

Aplicación Android en desarrollo activo. El historial de versiones está en [CHANGELOG.md](CHANGELOG.md).

Desarrollado por [SphereTicx](https://github.com/SphereTicx-Co).

## Licencia

Copyright © 2026 Bryan Jamir Fuentes Casallo.

El código de Miusicx se distribuye bajo la [Licencia Pública General de GNU, únicamente en su versión 3](LICENSE) (`GPL-3.0-only`).

La licencia no concede derechos sobre las marcas Miusicx ni SphereTicx.

Los componentes de terceros conservan sus licencias y avisos, incluidos los de [Inter](assets/fonts/OFL-Inter.txt), [Plus Jakarta Sans](assets/fonts/OFL-PlusJakartaSans.txt) y [Lucide](assets/licenses/Lucide.txt).
