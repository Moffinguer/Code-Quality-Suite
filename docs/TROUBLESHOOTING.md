# Solución de problemas (casos reales resueltos)

Problemas encontrados al montar el proyecto, y sus soluciones, para que se despliegue y
funcione sin sorpresas.

## Instalación / Windows

- **`execvpe(/bin/bash) failed` al lanzar `bootstrap.bat`** - el PATH tiene el stub de WSL
  (`System32\bash.exe`) sin distribución. Los lanzadores ahora prefieren Git Bash
  e ignoran ese stub. Alternativa: abrir Git Bash y ejecutar `./bootstrap.sh`.
- **`svc: not found` o "needs a program to open it"** - en Windows ejecútalo con
  `bash svc ...` (no `./svc`).
- **`Python was not found` / falta `python3`** - en Windows el binario es
  `python`, no `python3`. `svc` detecta el que exista. Si un alias de la Microsoft Store
  interfiere, desactívalo en Configuración -> Aplicaciones -> Alias de ejecución de aplicaciones.
- **Aider no se instala en Windows/Python 3.13** (trae `aider-chat 0.16` y
  falla al compilar `libcst`/Rust) - usa el instalador aislado:
  `pip install aider-install` y después `aider-install`; o
  `uv tool install --python 3.12 aider-chat`.

## Docker / construcción

- **El primer commit con un lenguaje tarda minutos** - es lo esperado una vez: el hook añade una capa
  de imagen con las herramientas de ese lenguaje (`qs-install`). Los commits siguientes la reutilizan. Preinstala con
  `QUALITY_LANGS="java python" ./install.sh` o `./bootstrap.sh <repo>`.
- **`tool 'X' not installed; skipped`** - la instalación de esa herramienta falló (mira la salida de
  construcción: `[qs-install] ERROR X: …`, por ejemplo un asset de publicación renombrado en origen o sin
  build para tu arquitectura de CPU). El lenguaje sigue recibiendo las comprobaciones integradas. Corrige la entrada en
  `registry/src/`, ejecuta `python3 tools/gen.py` y después `QS_REBUILD=1 scripts/build-image.sh`.
- **`skipped: needs dependencies or network that are not available offline`** - los analizadores de
  proyecto completo (Clippy, golangci-lint, tsc, PHPStan, dart analyze, cue vet) no pueden resolver
  dependencias dentro del contenedor sin red. Ejecútalos en la etapa pesada o en el CI con la construcción.
- **Demasiadas capas de imagen** - tras `QS_MAX_LAYERS` (por defecto 40) instalaciones incrementales, la
  imagen se reconstruye desde la base en una sola capa automáticamente.
- **Suite actualizada** - ejecuta `git actualizar-suite` (limpia: elimina los contenedores parados y las
  imágenes de todas las demás versiones, reconstruye la base, reapunta los repositorios; las herramientas vuelven
  en el primer commit). `install.sh` también elimina las versiones antiguas después de construir. Sin ninguno de los
  dos, el nuevo `VERSION` construye su propia imagen y las antiguas solo ocupan disco
  (`INSTALL.md`, sección 6). `QS_KEEP_OLD_IMAGES=1` o `--keep-old` desactivan la limpieza.
- **`WARN: kept code-quality-suite:<v>: container <id> is running`** - una comprobación o un `docker run`
  manual sigue usando esa versión, así que la limpieza nunca la para y conserva la imagen. Espera
  a que termine (`docker ps --filter label=org.opencontainers.image.title=code-quality-suite`)
  y vuelve a ejecutar `git actualizar-suite`.
- **`kept code-quality-suite:<tag> (not a version tag ...)`** - las etiquetas como `wt-textot` o `dev`
  nunca se eliminan automáticamente; elimina la que ya no necesites con `docker image rm`.
- **`kept ...: used by <repo>`** - ese repositorio sigue apuntando a una carpeta de suite antigua;
  `git actualizar-suite` lo reapunta y libera la imagen.
- **`the suite is not at '...' (moved or deleted)`** - la carpeta de la suite de ese repositorio
  ya no existe; `git actualizar-suite` desde la carpeta nueva, o `bash <suite>/install.sh <repo>`.
- **`the tools for '...' could not be added to the image`** - la construcción de la imagen falló (red,
  proxy, una publicación renombrada en origen). La imagen conserva lo que tenía, las comprobaciones integradas se ejecutan, y
  el siguiente commit lo reintenta; el registro completo de la construcción está en `~/.config/code-quality-suite/install.log`.
  Las herramientas sueltas que fallan no descartan las demás: se listan como `not installed` y
  se reintentan con `QS_RETRY_FAILED=1 git commit ...`.
- **`Another repository is changing the image; waiting...`** - otro commit está instalando herramientas
  en la imagen compartida; continúa solo. Un cerrojo dejado por un commit interrumpido se toma por otro proceso.
- **Los hooks son stubs en lugar de enlaces simbólicos (Windows)** - los enlaces necesitan el Modo de desarrollador (Configuración >
  Sistema > Para programadores); los stubs se comportan igual. Vuelve a ejecutar `install.sh` tras activarlo.
- **Las descargas de herramientas fallan tras un proxy** - configúralo en Docker Desktop (Settings > Resources >
  Proxies) o en `~/.docker/config.json`; `QS_BUILD_NETWORK=host` solo en Linux con el proxy en localhost.
- **CRLF en los scripts de shell** - los `.sh`/hooks guardados en Windows con CRLF fallan dentro del
  contenedor Linux. `.gitattributes` fuerza LF; mantén LF al editar a mano.
- **"The formatter changes overlap your unstaged edits; nothing was changed"** - preparaste solo una parte de
  un fichero y el formateador necesita tocar líneas junto a la parte sin preparar. Prepara el fichero completo o usa
  `git stash --keep-index`, haz commit y después `git stash pop`. Mientras un commit se ejecuta se guarda una copia de los
  cambios sin preparar en `.git/quality-suite/unstaged.backup.patch`.
- **Los hooks no se ejecutan** - si `core.hooksPath` está definido (Husky, herramientas corporativas) `install.sh`
  se detiene; instala con `QS_FORCE_HOOKS=1` o llama a `.git/hooks/pre-commit` desde esa herramienta. Los hooks
  que no eran nuestros se conservan como `<hook>.pre-cqs`.
- **`[ci] base 'origin/main' not found`** - el clon de CI es superficial: usa `fetch-depth: 0`
  (GitHub) o `GIT_DEPTH: "0"` (GitLab), o descarga antes la rama base.
- **`.quality-rules.json` no es válido** - el commit se bloquea indicando línea y columna; corrige el
  JSON (o borra el fichero: se recrea con las reglas base en el siguiente commit).
- **Un formateador y un linter no están de acuerdo** - repórtalo: el arnés sin conflictos
  (`tests/noclash/run.py`) debe pasar para cada lenguaje; mientras tanto desactiva la regla del linter en
  el fichero de reglas.

## Codificación, mensajes de commit, ramas y publicaciones

- **`ENCODING: N file(s) with encoding problems. Nothing was formatted or analysed.`** - el commit se detuvo
  antes de ejecutar ninguna herramienta; las líneas de abajo listan cada fichero. `git encoding --fix
  <file>` repara bytes Windows-1252, acentos con doble codificación y acentos convertidos en `?` o U+FFFD
  (de la versión anterior); después `git diff` y vuelve a hacer commit. Previene el problema en VS Code:
  `"files.encoding": "utf8"`, `"files.autoGuessEncoding": false`.
- **`not valid UTF-8 at line L, column C ... saved as Windows-1252`** / **`mixed encodings`** -
  el fichero se guardó con otro juego de caracteres (o en parte). `git encoding --fix <file>`; si el fichero
  debe seguir en formato heredado, decláralo en `.quality-rules.json` -> `encoding.by_glob` (entonces se comprueba
  frente a ese juego de caracteres y los formateadores nunca lo reescriben).
- **`WARN encoding <file>: ... [already in HEAD]`** - daño antiguo en una línea que no tocaste: el
  commit sigue; repáralo cuando convenga (`git encoding --fix <file>`).
- **`starts with a UTF-8 BOM ... forbidden here`** - guarda sin BOM (`encoding.bom`; los scripts de PowerShell lo permiten
  por defecto).
- **Mensaje de commit rechazado (no ASCII)** - se rechazan los acentos, la eñe, la diéresis y las comillas tipográficas;
  el hook imprime una versión ASCII para copiar. Cámbialo con `commit.charset`.
- **`does not follow <version>/<ot>/.../ORIGINAL`** - crea las ramas con `git np` / `git nr`.
  `fatal: cannot lock ref ... exists` significa que una rama `a/b` bloquea `a/b/c` (git guarda las referencias como
  ficheros): por eso los padres son `<folder>/ORIGINAL`; usa `git convertir-padre`.
- **`'x' is behind its parent`** al hacer push - `git subir` (rebasa una rama final sobre su ORIGINAL).
- **`git integra`: children not integrated yet** - integra primero las ramas listadas, o usa
  `--force` si están abandonadas (y después bórralas).
- **`branch '6.22.6/...' belongs to version 6.22.6 but this file says ...`** - `VERSION` debe
  tener la versión de su árbol; `git np` la escribe al crear el árbol. Corrige el fichero, o
  `printf '6.22.6\n' > VERSION`.
- **`<version>X</version> does not match VERSION`** - `mvn versions:set -DnewVersion=<VERSION>
  -DgenerateBackupPoms=false` (o `branches.pom_version: "check"` / `"off"`).
- **`the version badge says X but the last release in CHANGELOG.md is Y`** - la insignia del README la
  escribe `git release`; edita a mano el texto entre los marcadores `<!-- qs:version -->` si hace falta.
- **Errores de CHANGELOG.md (`release heading must be ...`, `group ... is not allowed`)** - el fichero
  sigue Common Changelog ([docs/GIT-WORKFLOW.md](GIT-WORKFLOW.md)); `## [x.y.z] - YYYY-MM-DD`,
  grupos Changed / Added / Removed / Fixed, sin `Unreleased`.
- **`there are N RELEASE branches ...; publish one at a time`** - `git publicar --version <v>`, o
  únelas antes con `git combinar`.
- **`git combinar`: `... conflicts with the ones before it`** - no se cambió nada; fusiona esas dos a mano
  en una rama RELEASE (`git checkout a/RELEASE && git merge b/RELEASE`), o combina menos.
- **Worktrees de agentes (ramas `worktree-...`)** - Claude Code las crea para los subagentes; nunca se suben.
  Dentro de una, crea la rama real con `git nr <name> --from <ORIGINAL>`.

## Proveedores gratuitos (también relevante con Goose)

- **Gemini `no longer available to new users`** - usa un alias flash actual de tu
  `/v1beta/models`.
- **429 / límite de tasa** - límite del nivel gratuito (por minuto o por día, por modelo, y en
  Gemini por proyecto y no por clave). Groq limita a unos 12k tokens/min, que el trabajo agéntico
  supera. No hay un techo real: Ollama local, o el gateway `ai-stack` (los respaldos por rol y el
  pool de FreeLLMAPI rotan entre proveedores).
- **El slug `:free` devuelve 404** (p. ej. `qwen/qwen3-coder:free`) - los catálogos gratuitos rotan;
  verifica el id en la web del proveedor.

## Costes

- **¿Estoy gastando dinero?** Con claves del nivel gratuito (Groq, Gemini, OpenRouter, Cerebras)
  y DeepSeek **sin método de pago**, los cargos son imposibles: los niveles gratuitos devuelven 429
  cuando se agotan (sin cargo) y DeepSeek sin saldo simplemente deja de responder.
  Solo gastas si añades saldo o tarjeta a un proveedor de pago y una petición llega a
  su modelo.

## Git: los mismos conflictos que se resuelven en cada rebase

Comportamiento normal de git: un rebase repite tus commits y vuelve a mostrar los conflictos cada vez.
Soluciones (ambas aplicadas por esta suite): `rerere` recuerda una resolución y la reaplica
automáticamente; y tras un rebase usa `git subir` (force-push), nunca `git pull`
(que volvería a rebasar). Si un push se rechaza por no ser fast-forward tras un rebase,
es lo esperado: haz force-push con lease mediante `git subir`, no hagas pull.

## Lección transversal (agentes que editan código)

Cuando un agente (Aider/Cline) reescribe ficheros: revisa siempre el diff. En este proyecto
un agente eliminó comentarios y notas de seguridad, subió la versión sin preguntar, y
añadió dependencias frágiles que rompieron la compilación. Pide cambios mínimos ("no reformatees
ni elimines comentarios") y deja que el pre-push/CI con `docker build` lo detecte
antes de que llegue.

## Git: bloque `Files:` incorrecto tras `git commit --amend -m` (corregido en 5.0.0-RC1)

Síntoma: tras `git commit --amend -m "..."` el bloque `Files:` lista solo los ficheros recién
preparados (índice frente a HEAD) en lugar de todo lo que cambia el commit enmendado (HEAD~1 frente al índice).
Ocurría en Windows / Git Bash; `--amend` con el editor y `--amend --no-edit` funcionaban bien.

Causa: con `--amend -m` git llama a prepare-commit-msg con `message` y sin sha, igual que
un commit normal. La suite adivinaba el amend a partir de `/proc/$PPID/cmdline`, que no existe en
Git Bash (PPID es 1), así que el amend pasaba desapercibido.

Solución: `git amend` (alias, instalado por la suite) ejecuta `git commit --amend` con `QS_AMEND=1`, que el
hook acepta: usa `git amend -m "..."`. El nuevo hook post-commit también compara el bloque con los
ficheros reales de HEAD e imprime un AVISO con la corrección cuando no coinciden; nunca
reescribe nada y respeta `commit.files` (off = silencioso).

Commits escritos antes: ejecuta `git commit --amend --no-edit` (o `git amend --no-edit`) sobre el
último para reconstruir su bloque. Los commits antiguos conservan el bloque incorrecto; `git rebase -r --exec
"git commit --amend --no-edit"` solo los reescribe si no están subidos.

## La comprobación de formato informa de un fichero que el commit no toca (limitación conocida)

Síntoma: `qs-run.sh --check` (o la comprobación de pre-push) dice `not formatted (a commit formats
it)`, pero un commit no cambia el fichero.

Causa: los formateadores sin un modo de comprobación fiable se comprueban formateando una copia del fichero
en una carpeta temporal y comparando (`"check": "diff"`). Una herramienta que busca su configuración, o la
estructura del proyecto, subiendo desde el fichero o desde el directorio de trabajo no encuentra nada allí,
así que la copia puede formatearse con otros ajustes que el fichero real. ruff-format tuvo este
error (los imports de los paquetes propios del repositorio se ordenaban como de terceros); desde 5.0.0-RC1 se
comprueba pasando el fichero real por stdin con su ruta real (`"check": {"pipe": ...}`).

Todavía afectado, previsto para una versión posterior:

- configuraciones que se buscan subiendo directorios: `.editorconfig`, `.rubocop.yml`, `.sqlfluff`;
- ktlint, rubocop-layout, perltidy, sqlfluff-format, markdownlint-fix, html-beautify-*,
  vsg-fix y npm-groovy-lint-format;
- herramientas que la suite ejecuta sin `--config`: fprettify, nimpretty, dockerfmt, cue-fmt y
  puppet-lint-fix;
- herramientas que buscan una configuración del proyecto junto al fichero: juliaformatter (`.JuliaFormatter.toml`),
  mh-style (`miss_hit.cfg`) y bicep-format (`bicepconfig.json`).

Alternativa: ejecuta la corrección (`qs-run.sh <file>`, o haz commit) y confía en su resultado. Para una herramienta
a la que la suite pasa una configuración generada, pon el ajuste en `.quality-rules.json`: esa configuración es la
misma en ambos modos.
