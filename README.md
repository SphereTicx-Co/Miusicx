<p align="center">
  <img src="assets/readme/icono.webp" width="112" alt="Logotipo de Miusicx">
</p>
<h1 align="center">Miusicx</h1>
<p align="center"><strong>Tu música. Tus reglas.</strong></p>

<p align="center">
  <a href="https://github.com/SphereTicx/Miusicx/releases/latest"><img src="https://img.shields.io/github/v/release/SphereTicx/Miusicx?label=versi%C3%B3n" alt="Última versión publicada"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licencia-GPL--3.0--only-FF7849" alt="Licencia GPL-3.0-only"></a>
  <img src="https://img.shields.io/badge/Android-7.0%2B-3DDC84" alt="Android 7.0 o posterior">
  <a href="https://github.com/SphereTicx/Miusicx/releases"><img src="https://img.shields.io/github/downloads/SphereTicx/Miusicx/total?label=descargas" alt="Descargas totales en GitHub"></a>
</p>
<p align="center">
  <strong><a href="https://github.com/SphereTicx/Miusicx/releases/latest">Descargar APK para Android</a></strong> ·
  <a href="https://github.com/SphereTicx/Miusicx/releases">Todas las versiones</a>
</p>

Si tu música está repartida entre carpetas, **Miusicx** reúne tus canciones en una biblioteca que puedes escuchar, organizar y administrar sin depender de un catálogo en línea. Elige las carpetas de tu dispositivo y vuelve a tus discos favoritos incluso cuando estés sin cobertura.

## Miusicx en imágenes

<p align="center">
  <img src="assets/readme/Inicio.jpeg" width="19%" alt="Inicio">
  <img src="assets/readme/Reproductor%20Completo.jpeg" width="19%" alt="Reproductor completo">
  <img src="assets/readme/Biblioteca.jpeg" width="19%" alt="Biblioteca">
  <img src="assets/readme/Albumes.jpeg" width="19%" alt="Álbumes">
  <img src="assets/readme/Listas.jpeg" width="19%" alt="Listas de reproducción">
</p>

## ¿Por qué elegir Miusicx?

- **Tu colección sigue en tus carpetas.** Puedes explorarla por artista o álbum sin reorganizar los archivos.
- **Escucha sin interrupciones.** Sin anuncios, cuentas obligatorias ni suscripciones.
- **Software libre y de código abierto.** Puedes estudiar cómo funciona, modificarlo y compartir tus cambios conforme a la licencia.

## Características principales

- **Reproducción y controles.** Pausa, avanza, repite o cambia de canción desde el minirreproductor, la notificación o la pantalla de bloqueo. Al volver a abrir la aplicación, retoma la sesión en pausa.
- **Biblioteca y búsqueda.** Explora artistas, álbumes, géneros y carpetas. Combina filtros para encontrar, por ejemplo, tus favoritas de un año concreto que duren menos de cuatro minutos.
- **Listas y cola.** Crea listas, selecciona varias pistas y decide cuáles sonarán a continuación y cuáles irán al final de la cola.
- **Carátulas.** Visualiza las portadas incrustadas en tus archivos o busca una alternativa por álbum.
- **Metadatos.** Corrige títulos, artistas y álbumes en Miusicx. Para escribir los cambios en un archivo compatible, confirma el original en el selector de Android.
- **Letras en desarrollo.** El código local permite crear y editar letras e importar archivos LRC o TXT. Estas herramientas aún no están en el APK publicado.
- **Aleatorio dinámico.** Si retrocedes y vuelves a pulsar *Siguiente*, Miusicx elige otra pista cuando hay alternativas. El modo clásico conserva el orden de la mezcla.

## Privacidad y uso sin conexión

La reproducción, la búsqueda en tu biblioteca y las listas funcionan sin Internet. Tú decides a qué carpetas puede acceder Miusicx.

Las consultas en línea son opcionales. Según lo que busques, Miusicx envía términos como el título, el artista o el álbum a MusicBrainz, Wikidata o Wikimedia Commons. También obtiene portadas de Cover Art Archive. Puedes gestionar la caché en **Ajustes**. La versión en desarrollo permite consultar letras en LRCLIB.

## Formatos y requisitos

El APK oficial requiere **Android 7.0 o posterior y un dispositivo ARM64**.

La biblioteca reconoce MP3, FLAC, AAC, M4A, WAV, OGG, OGA, Opus, AMR, AIF, AIFF, ALAC y WMA. La reproducción depende de los códecs disponibles en el dispositivo. La edición del archivo original solo está disponible para algunos formatos.

## Descarga e instalación

1. Abre [la última versión en GitHub](https://github.com/SphereTicx/Miusicx/releases/latest) y descarga el archivo `.apk` de la sección de archivos adjuntos.
2. Abre el APK y sigue las indicaciones de Android para instalarlo.
3. Inicia Miusicx y selecciona las carpetas de música que quieras incluir en la biblioteca.

## Estado del desarrollo

Miusicx está en desarrollo activo para Android. Las capturas muestran la interfaz en desarrollo y pueden diferir de la [versión publicada](https://github.com/SphereTicx/Miusicx/releases/latest).

## Errores, sugerencias y contribuciones

[Abre una incidencia](https://github.com/SphereTicx/Miusicx/issues) para informar de un error o proponer una mejora. Si algo falla, indica la versión de Miusicx, el modelo del dispositivo, la versión de Android y los pasos para reproducir el problema. Omite datos personales y rutas privadas.

Para contribuir, crea una copia del [repositorio](https://github.com/SphereTicx/Miusicx) en GitHub, trabaja en una rama y envía una solicitud de incorporación con una descripción del cambio y las pruebas realizadas.

## Compilar desde el código fuente

Necesitas Git, Flutter con Dart 3.14 o posterior de la serie 3, el SDK de Android y Java 17. Para ejecutar la aplicación, conecta un dispositivo con depuración USB o inicia un emulador.

```sh
git clone https://github.com/SphereTicx/Miusicx.git
cd Miusicx
flutter pub get
flutter analyze
flutter test
flutter run
```

Para generar un APK de depuración, ejecuta `flutter build apk --debug`.

<details>
<summary>Compilación de distribución para ARM64</summary>

Guarda la clave PKCS#12 fuera del repositorio y configura las variables de entorno `MIUSICX_RELEASE_STORE`, `MIUSICX_RELEASE_ALIAS` y `MIUSICX_RELEASE_PASSWORD`.

```sh
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

</details>

## Desarrollo y marca

[Bryan Jamir Fuentes Casallo](https://github.com/jfuentesdev-jpg) desarrolla Miusicx bajo la marca [SphereTicx](https://github.com/SphereTicx). Visita el [sitio oficial de SphereTicx](https://sphereticx.github.io/).

## Historial y licencia

Consulta el [historial de cambios](CHANGELOG.md) para conocer las novedades de cada versión.

Copyright © 2026 Bryan Jamir Fuentes Casallo.

El código de Miusicx se distribuye bajo la [Licencia Pública General de GNU, únicamente en su versión 3](LICENSE) (`GPL-3.0-only`).

La licencia no concede derechos sobre las marcas Miusicx ni SphereTicx.

Los componentes de terceros conservan sus licencias y avisos, incluidos los de [Inter](assets/fonts/OFL-Inter.txt), [Plus Jakarta Sans](assets/fonts/OFL-PlusJakartaSans.txt) y [Lucide](assets/licenses/Lucide.txt).
