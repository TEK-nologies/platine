<p align="center"><img src="docs/icon.png" width="128" alt="Icono de Platine"></p>

<h1 align="center">Platine</h1>

<p align="center">
Tu música en el notch, en el escritorio y en la pantalla bloqueada de tu Mac.<br>
Gratis, de código abierto, sin cuenta ni rastreo.
</p>

<p align="center"><a href="README.md">English</a> · <a href="README.fr.md">Français</a> · <b>Español</b></p>

<p align="center"><img src="docs/appareils.gif" width="480" alt="Los reproductores de Platine en movimiento: tocadiscos, casete, radio, CD, magnetófono, gramola…"></p>

<p align="center"><a href="https://github.com/TEK-nologies/platine/releases/latest/download/Platine.zip"><b>Descargar para Mac</b></a> · o en la Terminal:</p>

```bash
curl -fsSL https://raw.githubusercontent.com/TEK-nologies/platine/main/install.sh | bash
```

<p align="center"><a href="https://ko-fi.com/teknologie"><img src="https://img.shields.io/badge/Ko--fi-ofrece%20un%20disco-FF8C32?logo=kofi&logoColor=white" alt="Ko-fi"></a></p>

<p align="center">
macOS 14.2 o posterior · Apple Silicon e Intel · Spotify, Música y vídeos de YouTube en tu navegador
</p>

---

> **Proyecto independiente.** Platine está escrita desde cero en Swift. No está afiliada a Needle, Apple ni Spotify,
> y no contiene código, imágenes ni recursos de ninguna otra app. Mostrar la música en el notch es una idea que muchas
> apps comparten (véase [Inspiraciones](#inspiraciones)); cómo funciona Platine se explica más abajo, archivo por archivo.
>
> **Idiomas:** español, inglés y francés (la app sigue el idioma de tu Mac).

## Qué hace

| | |
|---|---|
| **La isla** | Una isla en el notch (o en la parte superior de la pantalla en los Mac sin notch). Se abre con muelles al pasar el cursor: portada, título, barra de progreso ajustable, controles, línea de letra actual. Pestañas: Calendario (un clic abre el evento), Tiempo, Temporizador y cronómetro (el temporizador puede detener la música al acabar), Estante (suelta archivos, AirDrop), Espejo, Sistema. Vista previa con cada canción nueva, indicadores de volumen y de carga. |
| **El tocadiscos** | Un tocadiscos de correa en tu escritorio, dibujado con Core Animation: polea del motor, plato que arranca y frena, brazo con contrapeso que avanza con la canción, palanca amortiguada, sonido de la aguja al posarse. Con el ratón: gira el disco para avanzar o retroceder, apoya el brazo para saltar a un momento, levanta la palanca para pausar, 33/45 rpm. El disco entra y sale de su funda al cambiar de canción. |
| **Letras** | Sincronizadas (LRCLIB), en 5 estilos, incluido el karaoke palabra a palabra. En el escritorio se desvanecen cuando el cursor se acerca, para no estorbar nunca. |
| **La Escena** | Letras a pantalla completa (⌃⌥L) sobre la portada difuminada que se desplaza: desplazamiento al estilo de Música de Apple (haz clic en una línea para ir allí), constelaciones donde toda la canción se convierte en un mapa estelar, o karaoke gigante que late al ritmo. |
| **Ajuste automático de letras** | En la primera escucha, Platine compara la energía de la banda de la voz con el inicio de cada palabra y los huecos entre líneas, y desplaza las letras de esa canción si el resultado es claro. Un ajuste manual siempre manda. |
| **Pantalla bloqueada** | Un disco que gira y las letras, colocados entre el reloj y el campo de contraseña de macOS, sin duplicar el reproductor de Apple (experimental). |
| **Face Unlock** | Desbloqueo con la webcam: anillo al estilo de Face ID, registro guiado y comprobación anti-foto (experimental, véase [Seguridad](#seguridad)). |
| **Hecha para macOS** | Acciones en la app Atajos, Siri y Spotlight (“¿Qué suena?”, reproducir/pausar, siguiente, temporizador de sueño); atajos globales ⌃⌥P (isla), ⌃⌥Espacio (reproducir/pausar), ⌃⌥L (Escena); tarjeta “Estoy escuchando” para el menú de compartir de Apple (Mensajes, AirDrop…); desfase de letra por canción; un `now-playing.json` en directo para tus scripts (tmux, SketchyBar…). |
| **Y más** | Beat Glow (el borde de la pantalla brilla al ritmo), sonidos del teclado, diario de escucha, enlaces `platine://` para Raycast/Alfred. |

<p align="center">
<img src="docs/bienvenue.png" width="420" alt="Asistente de bienvenida">
<img src="docs/autorisations.png" width="420" alt="Permisos">
</p>

**También:** junto al tocadiscos, nueve reproductores más (casetera, radio, CD, CD portátil, magnetófono de bobinas, gramola, MiniDisc, reproductor de rueda, llave MP3), en cuatro acabados sobrios (negro, grafito, plata, blanco) donde el color viene de la portada, y un aspecto por modo de concentración de macOS (Ajustes del Sistema › Concentración › Filtros › Platine: aparato, acabado y fondo de pantalla).

<p align="center"><img src="docs/appareils.png" width="860" alt="Los reproductores de Platine"></p>

<p align="center"><img src="docs/ile-minuteur-chrono.png" width="420" alt="Temporizador, temporizador en curso y cronómetro en la isla"></p>

## Instalar

### En una línea (recomendado)

```bash
curl -fsSL https://raw.githubusercontent.com/TEK-nologies/platine/main/install.sh | bash
```

Descarga la última versión, comprueba su huella SHA-256, copia **Platine.app** en Aplicaciones y la abre. Como el
archivo llega por `curl` y no por un navegador, macOS no muestra el aviso de “app descargada”. El script es corto:
[léelo](install.sh) antes de ejecutarlo.

### A mano

1. Descarga `Platine.zip` desde [Releases](../../releases), descomprímelo y arrastra **Platine.app** a **Aplicaciones**.
2. Primer arranque: la app no está notarizada por Apple (proyecto gratuito, sin cuenta de desarrollador de pago), así que
   macOS te avisa. Abre **Ajustes del Sistema › Privacidad y seguridad** y pulsa **Abrir de todos modos**, o ejecuta
   `xattr -dr com.apple.quarantine /Applications/Platine.app`.
3. El asistente de bienvenida detecta tu Mac (con notch o sin él, cámara, reproductores instalados) y te guía con los permisos.

### Compilarla tú mismo

Requisitos: Xcode y [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/Ethan187-afk/platine.git && cd platine
./build.sh
cp -R Platine.app /Applications/ && open /Applications/Platine.app
```

`build.sh` genera un binario universal (Apple Silicon + Intel). Si encuentra un certificado “Apple Development” en tu
llavero, firma con él y macOS conserva tus permisos entre versiones. Si no, firma “ad hoc” y tendrás que volver a dar
el permiso de Accesibilidad tras cada actualización.

Pruebas: `xcodebuild -project Platine.xcodeproj -scheme Platine -derivedDataPath build test`

## Apoyar

Platine es gratuita y de código abierto, y lo seguirá siendo. Si te gusta: dale una estrella al repositorio, habla de
ella a un amigo o abre una [issue](../../issues) con un fallo o una idea. **Ajustes › Apoyar Platine** en la app tiene
los mismos enlaces (y una forma de dejar una propina en [Ko-fi](https://ko-fi.com/teknologie)).

## Comparación

Frente a [Boring Notch](https://github.com/TheBoredTeam/boring.notch), la app de notch gratuita más popular
(comprobado en su página de GitHub y su README, diciembre de 2026). Solo listamos lo que pudimos verificar; si algo
está desfasado, abre una [issue](../../issues).

| | Platine | Boring Notch |
|---|---|---|
| Precio, cuenta, rastreo | Gratis, sin cuenta, sin rastreo | Gratis, sin cuenta |
| Licencia | MIT | GPL-3.0 |
| Música en el notch, calendario, estante + AirDrop, espejo | Sí | Sí |
| Música **en el escritorio** (10 reproductores originales, 4 acabados) | Sí | No figura en su lista de funciones |
| Letras sincronizadas (5 estilos, karaoke palabra a palabra, ajuste auto) | Sí | No figura en su lista de funciones |
| Música en la **pantalla bloqueada** | Sí (experimental) | Indicado como “previsto” |
| Tiempo, temporizador y cronómetro en la isla | Sí | Tiempo indicado como “previsto” |
| Face Unlock con la webcam | Sí (experimental) | No |
| Idiomas | Inglés, francés, español | Traducciones de la comunidad (Crowdin) |
| Qué sale a la red | Detallado en [Privacidad](#privacidad) | Véase su repositorio |

**Donde otros van por delante:** Boring Notch tiene muchos más usuarios y colaboradores (unas 11 000 estrellas, frente a
un proyecto recién nacido aquí), más historia y un instalador pulido. Platine es joven y no está notarizada por Apple.
Nuestro argumento honesto no es “la mejor” sino “la que pone tu música en todo el Mac, sin esconder nada”: el código, las
peticiones de red y los límites de seguridad están escritos en esta página.

## Permisos

Platine solo pide lo que usas. Todo se gestiona en **Ajustes › Permisos**: cada botón muestra la petición de macOS, o
abre el panel correcto de Ajustes del Sistema si lo habías denegado. La página muestra el estado real; por ejemplo, la
captura de audio solo cuenta como concedida cuando el sonido llega de verdad.

| Permiso | Para qué |
|---|---|
| Automatización (Spotify, Música) | Leer la canción actual y controlar la reproducción |
| Grabación de audio | Animar la isla y el Beat Glow al ritmo real, y ajustar las letras automáticamente. El sonido se analiza en directo, nunca se graba |
| Accesibilidad | Sonidos del teclado en todas las apps; Face Unlock escribiendo tu contraseña |
| Cámara | Face Unlock y el espejo. Con el Mac bloqueado y Face Unlock activado, vigila como máximo un minuto y luego se apaga hasta que toques el teclado o el ratón |
| Calendario, Ubicación, Bluetooth | Agenda, tiempo local, batería de los AirPods |

## ¿Algo va mal?

**Ajustes › Este Mac** (o `platine://diagnostic`) muestra tu Mac (modelo, chip, macOS), pantallas, cámaras, dispositivos
USB, salida de audio, reproductores instalados, el estado de cada permiso y una lista de comprobaciones. Cada problema
indica **quién es el responsable**: Platine, un ajuste de macOS, el propio Mac u otra app / la red.
**Copiar el informe** te da un texto para pegar en una [issue](../../issues), sin número de serie, nombre de usuario ni contraseña.

## Cómo funciona

| Módulo | Archivos | Técnica |
|---|---|---|
| Canción actual | `Music/MusicController.swift` | AppleScript (una cola y un tiempo límite de 2 s por app para que nada se bloquee) + notificaciones de Spotify/Música; vídeos de YouTube en pestañas del navegador, controlados con las teclas multimedia |
| Ajuste automático de letras | `Music/LyricsAutoSync.swift` | Energía de la banda de la voz (300–3000 Hz, 20 medidas/s, sin guardar audio) correlacionada con el inicio de las palabras y los huecos entre líneas; solo se aplica si el pico es claro y las dos mitades de la escucha coinciden |
| Letras | `Music/LyricsStore.swift`, `Views/LyricsView.swift` | API pública de [LRCLIB](https://lrclib.net). Admite LRC enriquecido (tiempo por palabra); si no, cada palabra recibe una duración estimada según sus sílabas y la puntuación. Caché en disco con límite de tamaño |
| Ritmo | `Music/AudioLevelMonitor.swift` | “Process tap” de Core Audio (macOS 14.2), activo solo durante la reproducción, con reintento automático si el dispositivo no arranca |
| Isla | `Island/` | `NSPanel` sin bordes sobre la barra de menús; se agranda justo antes de cada animación de SwiftUI y vuelve al tamaño de la isla, así los clics pasan y el Mac nunca compone una ventana grande |
| Tocadiscos | `Desktop/TurntableView.swift` | Capas de Core Animation (disco, polea, correa, brazo): casi nada gira en la CPU |
| Escena | `Views/LyricsStage.swift` | Ventana SwiftUI a pantalla completa con tres diseños; la constelación coloca toda la canción como un cielo y desliza la cámara a lo largo |
| Pantalla bloqueada | `LockScreen/` | Framework privado SkyLight: la ventana se mueve a un espacio por encima del de la pantalla bloqueada |
| Face Unlock | `FaceUnlock/` | Vision (puntos de la cara) y una huella calculada en local; contraseña verificada con OpenDirectory y guardada en el Llavero; escrita mediante Accesibilidad |
| Atajos, Siri | `App/PlatineIntents.swift`, `Core/HotKey.swift` | App Intents de Apple; atajos de teclado globales mediante la API Carbon (sin permiso) |
| Este Mac | `Core/SystemInfo.swift`, `Core/Permissions.swift` | IOKit (modelo, USB), AVFoundation (cámaras), Core Audio (salida), TCC/AppleEvents (permisos) |
| Sonidos | `Core/UISound.swift` | Sintetizados al arrancar (sin archivos de audio) |
| Icono | `tools/make-icon.swift` | Dibujado con Core Graphics: `./tools/make-icon.sh` |

Medido en un Mac mini: ~6–7 % de un núcleo en reproducción (isla + tocadiscos + letras), 0–1 % en pausa, ~125 MB.

## Seguridad

- **Face Unlock no es Face ID.** Una webcam solo ve en 2D: una buena foto o vídeo tuyo puede engañarla, incluso con la
  comprobación anti-foto (parpadeo o movimiento de cabeza). Si tu Mac o tu teclado tiene **Touch ID**, úsalo en su lugar.
- Tu contraseña de sesión solo se guarda tras verificarla, en el Llavero de macOS. La huella de la cara se queda en tu
  Mac. Nunca se guarda ni se envía ninguna imagen.
- Face Unlock solo escribe en la pantalla bloqueada, nunca en las peticiones de administrador (otra app podría
  provocar una). Las teclas van solo a `loginwindow` y se vuelve a comprobar el bloqueo antes de cada una. El método de
  escritura está adaptado de [Glance](https://github.com/jonnyoo/glance) (MIT, © Jonathan Zhou).
- Registrar una cara, activar Face Unlock o relajar el reconocimiento exige Touch ID o la contraseña de tu Mac.
- Las versiones publicadas usan el Hardened Runtime.
- La pantalla bloqueada y el brillo dependen de API privadas de macOS: una actualización puede desactivarlas (la app no
  se cierra, simplemente la función desaparece).

## Privacidad

Sin cuenta, sin analítica, sin rastreo. Peticiones de red y lo que envían:

- **LRCLIB** (letras): título, artista, álbum y duración de la canción.
- **Open-Meteo** (tiempo): tu ubicación aproximada o la ciudad que elegiste.
- **El geocodificador de Apple** (el nombre de tu ciudad, solo con ubicación automática): tu ubicación.
- **iTunes Search API** (portadas que faltan): título y artista de la canción.
- **Servidores de imágenes de Spotify y YouTube** (portadas y miniaturas): la imagen que se muestra.

El registro de diagnóstico (`~/Library/Application Support/Platine/`) se queda en tu Mac y puede contener títulos de canciones.

## Inspiraciones

Apps que mostraron que un Mac puede tener su propia isla: [boring.notch](https://github.com/TheBoredTeam/boring.notch),
[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit), [NotchDrop](https://github.com/Lakr233/NotchDrop),
[LyricsX](https://github.com/ddddxxx/LyricsX) y apps de pago como Needle. Platine toma prestadas ideas de uso (una isla
en el notch, letras, un tocadiscos), no código ni recursos: todo está escrito desde cero.
Gracias a [LRCLIB](https://lrclib.net) y [Open-Meteo](https://open-meteo.com) por sus API gratuitas, y a
[AudioCap](https://github.com/insidegui/AudioCap) por documentar la captura de audio en macOS 14.2.

## Licencia

[MIT](LICENSE). Spotify, Apple Music, Face ID y Touch ID son marcas de sus respectivos propietarios.
