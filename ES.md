# Fork ES de whatRust

Parche de español para las cadenas que upstream deja en portugués: los scripts
que whatRust inyecta dentro de WhatsApp Web. La interfaz de ajustes
(`settings-ui/i18n.js`, 300/300 claves) y las cadenas nativas de Rust
(`src-tauri/src/i18n.rs`, 138/138) ya venían traducidas en upstream.

## Qué cambia

- `src-tauri/resources/bridge.js`: tabla `ES` + `L(pt, en, tr)` con español
  (avisos de descarga, "Contas do WhatsApp", "Trocar conta", etc.).
- `src-tauri/resources/integration.js`: tabla `ES` + `L(pt, en, tr)` (botón y
  diálogo de cuentas, engranaje, textos del menú). Desde v0.7.2 upstream ya
  pasa por `L()` las tres cadenas que antes estaban fijas en portugués.
- `src-tauri/resources/privacy.js`: tabla `ES` + `L(pt, en, tr)` para todo el
  panel de desenfoque de privacidad.

`L()` mantiene el comportamiento original: `pt-BR` sin cambios, `tr` usa el
tercer argumento (turco, añadido en v0.7.2), `en` igual que antes, y `es` usa
la tabla nueva con fallback a inglés si falta una clave.

`scripts/check-es-i18n.mjs` comprueba que las tablas `ES` cubren todas las
llamadas `L("...")` de los tres ficheros; se ejecuta en el workflow de CI y en
`whatrust-fork-update`. Si upstream añade una cadena nueva, falla indicando la
clave portuguesa exacta que falta.

## Compilar

CI (recomendado, sin toolchain local):

- push a la rama `es` -> artifact `whatrust-appimage-es` en Actions.
- push del tag `es-v<versión>` (p. ej. `es-v0.7.1`) -> release con el AppImage
  en `https://github.com/<usuario>/whatRust/releases`.

Local (necesita Rust 1.90+, webkit2gtk-4.1, libayatana-appindicator, etc.):

```bash
cd src-tauri
cargo tauri build --bundles appimage
```

## Publicar en tu fork

```bash
# una vez, tras crear el fork en github.com/karem505/whatRust/fork
git remote add fork git@github.com:<usuario>/whatRust.git
git push -u fork es

# opcional: release con el AppImage ya compilado por CI
git tag es-v0.7.1 && git push fork es-v0.7.1
```

## Actualizar desde upstream

Este clon es **superficial** (depth 1). Para rebasar sobre otra versión, trae
antes el historial:

```bash
git fetch --unshallow upstream
git fetch upstream --tags
git rebase vX.Y.Z        # o merge; los conflictos esperados son solo en los 3 JS
# reaplicar/ajustar las tablas ES si upstream añade cadenas nuevas
git push fork es
git tag es-vX.Y.Z && git push fork es-vX.Y.Z
```

Las traducciones nuevas de upstream se conservan; solo hay que añadir a las
tablas `ES` las claves portuguesas que aparezcan sin traducción. El estado se
comprueba con:

```bash
node scripts/check-es-i18n.mjs
node src-tauri/resources/bridge.test.mjs
node --test src-tauri/resources/privacy.test.mjs
node settings-ui/i18n.test.mjs
```

Cuando upstream cambie `L()` o los textos de esos tres JS, el rebase dará
conflicto: se resuelve partiendo del fichero de upstream y recolocando la tabla
`ES` y la función `L(pt, en, tr)` (rama `es` → tabla ES → turco → inglés →
portugués por defecto).

## Nota sobre el actualizador

El actualizador integrado de whatRust consulta el repo de upstream
(`karem505/whatRust`), no este fork. Si se instala este build, las
actualizaciones oficiales seguirían avisando pero no incluirían el parche ES:
hay que reconstruir el fork con la versión nueva (o apuntar un script propio a
las releases de este repo).

## GStreamer y el stack del sistema (Arch)

El AppImage se compila en Ubuntu 22.04 y arrastra WebKitGTK y el **core de
GStreamer 1.20**, pero no sus plugins. En distros con plugins más nuevos (Arch
usa 1.28) el core viejo los rechaza: WebKit se queda sin `playbin`/`opusdec` y
el `WebKitWebProcess` aborta al reproducir una nota de voz.

El workflow empaqueta ahora los plugins 1.20 del runner con
`scripts/bundle-gst-libs.sh`, así que el AppImage funciona tal cual. Aun así, en
Arch es mejor usar el stack nativo (WebKitGTK 2.54 + GStreamer 1.28 + ffmpeg),
que además trae decoders H.264/AAC. Para eso existe
`~/.local/bin/whatrust-systemize`, que el actualizador aplica tras extraer:
borra del bundle toda librería cuyo SONAME ya esté en `/usr/lib`, elimina los
plugins 1.20 y su hook, y deja `usr/lib/gstreamer-1.0` como enlace a
`/usr/lib/gstreamer-1.0`. El enlace es imprescindible: `AppRun.wrapped` fija
`GST_PLUGIN_SYSTEM_PATH_1_0` a esa carpeta y el `:` final no añade la ruta del
sistema; si no existe, la app se queda sin plugins y WebKit aborta al abrir un
chat con audio o vídeo.

Requisitos en el sistema: `webkit2gtk-4.1`, `gstreamer`, `gst-plugins-base`,
`gst-plugins-good` y `gst-libav` (H.264/AAC). Rollback al bundle autocontenido:

```fish
WHATRUST_BUNDLED=1 whatrust-update --force
```

## Actualización automática desde upstream

`~/.local/bin/whatrust-fork-update` hace todo el ciclo. Se lanza solo cuando
ejecutas una actualización completa con `yay`: la función de fish
`~/.config/fish/functions/yay.fish` envuelve `/usr/bin/yay` y, tras un `yay` o
`yay -Syu` correcto, arranca `whatrust-fork-update.service` en segundo plano
(`--no-block`, no bloquea la terminal). No hay timer diario.

1. Consulta la última release **estable** de `karem505/whatRust`.
2. Si la rama `es` ya la incluye, termina sin tocar nada.
3. Si no: rebasa `es` sobre ese tag, pasa los tests JS y publica la rama
   (`git push --force-with-lease fork es`). Si algo falla, `es` se restaura.
4. Crea y empuja `es-vX.Y.Z` y espera al workflow `build-es-appimage.yml`.
5. Cuando la release está publicada, llama a `whatrust-update` para instalarla.

La rama anterior al rebase queda como `es-pre-update` (red de seguridad local).
Cualquier fallo deja aviso de escritorio y log en
`~/.local/state/whatrust-fork-update/last.log`. Los fallos que requieren
intervención manual dejan un marcador `blocked-es-vX.Y.Z` para no repetir el
aviso cada día; se borra solo cuando la release acaba publicada, o a mano para
forzar un reintento.

Uso manual:

```fish
whatrust-fork-update --check        # solo informa (no rebasa ni publica)
whatrust-fork-update                # ciclo completo
whatrust-fork-update --no-install   # compila y publica, sin instalar
systemctl --user start whatrust-fork-update.service   # lanzarlo ya
```
