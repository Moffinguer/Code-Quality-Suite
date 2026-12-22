# Imagen compartida y actualizaciones

## Actualizar a 8.0.0: comprobaciones en el servidor, entrega y fichero de reglas

La 8.0.0 añade rechazos al hook pre-push, un fichero de reglas de CI versionado y los modos de
entrega de `git publicar`. Los árboles de trabajo no cambian: los rechazos nuevos se aplican a lo
que subes.

### Rechazos nuevos al hacer push

El hook pre-push ejecuta las comprobaciones de `scripts/flow-check/` en modo bloqueo (el valor por
defecto, `QS_BR_ENFORCE=block`). Un hallazgo detiene el push e imprime cómo arreglarlo. CI repite las
mismas en cada push, en su job `flow`, pero no puede rechazarlo: deja la ejecución en rojo.

| Código | Se rechaza |
| --- | --- |
| G1 | un commit de `develop` que no es ni un commit de release de un solo padre (`chore(release): <tag>` con `Refs: <v>/RELEASE -> develop`) ni una fila de errores conocidos (solo `KNOWN_BUGS.md`, trailer `Known-bug:`) ni un enlace de etiquetas (varios padres, árbol del primero, y los demás con etiqueta de release) |
| G2 | mover `main` a algo que no sea un avance hasta un commit con etiqueta de release de la línea del primer padre de `develop` |
| G3 | una etiqueta no anotada o mal formada, una etiqueta que se mueve o se borra, una etiqueta `refs/tags/ot/*`; una `refs/ot/*` existente que se mueve o se borra |
| G4 | un mensaje de commit con un coautor de IA prohibido (`commit.forbidden_coauthors`) o una línea `Generated with` |
| G5 | un asunto `fixup!`, `squash!` o `amend!` en un ORIGINAL, `develop` o `main` |
| G7 | borrar `develop` o `main` |

Borrar un `<F>/ORIGINAL` que aún tiene hijos en origin solo da un aviso. Se comprueban únicamente
los commits que añade el push; la ejecución semanal de CI revisa todo el historial. Un hallazgo que
deba quedarse se anota en `.github/history-baseline.json` y pasa a ser un aviso.

Para entender un rechazo, ejecuta la comprobación que nombra (ver [API.md, sección 6](../API.md)):

```bash
bash scripts/ci-flow-check.sh <check> --ref refs/heads/<branch> --before <sha> --after <sha>
```

### El fichero de reglas de CI y su comprobación

El repositorio versiona `.github/quality-rules.json`, y CI lo lee en lugar del `.quality-rules.json`
que git ignora: así CI aplica la política del equipo. Puede tener solo algunas claves; las demás
toman los valores por defecto de `engine/policy.py`. El job de CI ejecuta `tools/ci-rules-drift.py`
(regla G8) cuando el fichero cambia: un valor que debilita uno por defecto necesita una clave `why`
en el mismo objeto, o `<clave>_why`, con el motivo. Sin ella el job queda en rojo.

### Modos de entrega (`branches.delivery`)

`git publicar` lleva una release a `develop` de una de estas formas, según `branches.delivery`
(entorno: `QS_BR_DELIVERY`):

| Valor | Comportamiento |
| --- | --- |
| `auto` (por defecto) | una PR cuando el proveedor de `origin` dice que la rama la exige y `gh` tiene la sesión iniciada; si no, un push directo. La decisión se imprime una vez |
| `pr` | una pull request `<v>/RELEASE -> develop` (y `develop -> main` para `main`); necesita `gh auth login` |
| `push` | un push directo de `develop` y la etiqueta, en un solo push atómico |

Los pasos de la PR (`git publicar --version <v> --completar`, `git publicar --main`) son del humano.
Con `pr`, `develop` no se mueve hasta que la PR se fusiona. Si el servidor rechaza un push directo
(`GH013` en GitHub), se sugiere poner `branches.delivery` a `pr`.

### Qué debe hacer un repositorio existente

1. Actualizar la suite (`git actualizar-suite`, o `bash <suite>/install.sh <repo>`). Las claves nuevas
   toman su valor por defecto hasta que las pongas; ninguna tuya se sobrescribe.
2. Elegir la entrega. Con `auto` no hay que hacer nada. Para exigir pull requests en `develop` y
   `main`, pon `"branches": { "delivery": "pr" }` en `.quality-rules.json` y ejecuta
   `gh auth login` una vez.
3. Decidir si CI usa la política del equipo. Si es así, haz commit de `.github/quality-rules.json`
   con las claves que quieras; un valor más débil que el de por defecto necesita su clave `why`.
4. Revisar los commits que vas a subir. Se rechaza un commit con un coautor prohibido (G4) o un
   asunto `fixup!`/`squash!` en una rama compartida (G5): enmienda tus commits aún sin subir
   (`git amend`). Un commit ya subido nunca se reescribe.
5. Mantener `develop` con la forma de G1: un commit `chore(release)` con la línea `Refs:` de la
   release, o una fila de errores conocidos. Se rechaza cualquier otro commit directo.
6. Etiquetas: una que ya está en origin nunca se mueve ni se borra. Una release que incumple las
   reglas de etiquetas se arregla con una versión nueva, no moviendo la etiqueta.

## Migración a 5.0.0: el flujo de git

5.0.0 cambia el flujo de integración y de publicación (ver [GIT-WORKFLOW.md](GIT-WORKFLOW.md)). El
fichero de reglas se migra una vez, por el motor, en la siguiente ejecución (commit, `git instalar`,
`git actualizar-suite`). No hace falta nada más para seguir trabajando.

- **Los repositorios existentes se quedan en el flujo 4.x.** La migración escribe `branches.flow = merge`
  (el comportamiento 4.x: `git integra` fusiona, publicación de un nivel, `git publicar` fusiona) y
  `branches.model = 5`. Se registra un aviso una vez: "existing rules file: `branches.flow` set to `merge`
  to keep the 4.x behaviour ...". Los árboles de versión 4.x en curso están a salvo.
- **Se actualiza `levels[1]` existente.** La regla de OT `^[0-9]+$` (el valor por defecto de 4.0.0) pasa a
  `^[A-Za-z0-9]+$`, para que funcionen las OT con texto. Un valor propio se conserva. Se registra como
  `migrated branches.levels[1]: ...`. Repetir la ejecución no cambia nada.
- **Los repositorios nuevos empiezan en el flujo 5.x.** Un fichero de reglas creado por `git iniciar`, `git instalar`
  o el primer commit recibe `flow = squash` y `model = 5`, sin aviso.
- **Las líneas antiguas de CHANGELOG se conservan.** Las entradas con autores o con el formato de referencia 4.x
  no se reescriben.
- El flujo `merge` está obsoleto y se elimina en la 6.0.

### Cómo cambiar un repositorio al flujo squash

1. Termina o publica los árboles de versión iniciados con 4.x: los dos flujos no deben mezclarse dentro
   de un mismo árbol.
2. Edita `.quality-rules.json` (ignorado por git, personal) y define la clave bajo `branches`:

   ```json
   "branches": { "flow": "squash" }
   ```

3. Ejecuta cualquier commit o `git instalar`; comprueba con `git arbol` y `git es -n` en una rama de prueba.

Con `flow = squash`, `git integra` aplasta y después pregunta si borrar la rama integrada (`--yes`
responde que sí); `git release` y `git publicar` siguen el proceso de publicación en dos pasos de 5.x.

## Cómo se comparten las piezas

```text
                      ~/.config/code-quality-suite/hooks/*   (one copy per machine)
                          ^            ^            ^
       repo A .git/hooks -+   repo B --+   repo C --+          symbolic links (or one-line stubs)
                          |
                          v
          suite folder (hooks, scripts, engine)  -- VERSION 2.2.0
                          |
                          v
   docker image code-quality-suite:2.2.0   (one per suite version, shared by every repository)
     = base-2.2.0 (engine + installer) + a layer per batch of languages installed so far
                          |
                          v
   docker run --rm --network none --read-only ...   (a throw-away container per check)
```

- El nombre de la imagen sigue el `VERSION` de la carpeta de la suite en el momento de ejecutar; los repositorios no lo guardan.
  Actualizar la carpeta de la suite lleva cada repositorio a la imagen nueva.
- Las etiquetas de la imagen registran lo que contiene: `qs.langs` (lenguajes y herramientas instalados) y
  `qs.layers` (tras 40 capas se reconstruye en una sola).
- Un cerrojo de toda la máquina (`~/.config/code-quality-suite/image.lock`) serializa los cambios de la imagen. Un
  repositorio que espera vuelve a leer las etiquetas tras la espera e instala solo lo que aún falta. Un cerrojo
  dejado por un proceso terminado se toma por otro proceso.

## Procedimiento de actualización

Desde la carpeta nueva de la suite:

```bash
git actualizar-suite                 # = bash <suite>/scripts/qs-update.sh
```

Pregunta una vez y después:

1. elimina los contenedores parados de la suite (normalmente ninguno: las comprobaciones usan `--rm`). Un contenedor
   que sigue en marcha nunca se para ni se elimina, y su imagen se conserva;
2. elimina las imágenes de **todas las demás** versiones de la suite, con sus herramientas y capas antiguas (el
   par actual también se elimina y se reconstruye desde cero). Las etiquetas que no son versiones, como
   `code-quality-suite:wt-textot`, se conservan y la salida indica el comando para eliminarlas;
3. construye la imagen base de esta versión sin caché (necesita red; `--lazy` lo deja para el primer
   commit);
4. reapunta cada repositorio de `repos.list` y la configuración global de git (`git clonar`, la plantilla de
   clon, `git actualizar-suite`) a esta carpeta;
5. aplica la migración del fichero de reglas de [5.0.0](#migración-a-500-el-flujo-de-git) a cada repositorio registrado.

Después, el primer commit de cada repositorio vuelve a instalar las herramientas de sus lenguajes, exactamente como
una primera instalación. Para tenerlas listas antes de hacer commit: `qs-update.sh --langs "java css python c"`.

Opciones: `--yes` (sin preguntar), `--lazy`, `--langs "..."`, `--keep-old` (no elimina ninguna imagen ni
contenedor; la imagen actual tampoco se reconstruye), `--status` (qué está instalado, qué repositorios apuntan a
dónde, y qué eliminaría o conservaría una limpieza, sin eliminar nada).

## Imágenes antiguas al instalar

`install.sh`, `git instalar`, `git clonar` y los scripts de bootstrap también limpian, después de que la imagen
de esta versión se haya construido correctamente (nunca antes, para no quedarte sin ninguna):

- eliminan las imágenes y los contenedores parados de versiones **anteriores** solamente. Una versión más nueva, y
  una más antigua que otro repositorio registrado todavía usa (la salida indica el repositorio), se conservan con
  una nota; `git actualizar-suite` elimina ambas;
- una versión cuyo contenedor está en marcha se conserva con `WARN: kept ...: container <id> is running`.
  Vuelve a ejecutar la limpieza cuando termine (`git actualizar-suite`);
- los hooks nunca limpian: un commit que construye una versión nueva de forma diferida solo imprime la nota sobre
  las otras versiones en disco.

Para conservarlo todo (por ejemplo, los desarrolladores de la suite que cambian entre ramas de versiones distintas),
define `QS_KEEP_OLD_IMAGES=1` en el entorno del comando.

Si solo reemplazaste la carpeta y hiciste commit sin ejecutar la actualización, nada se rompe: la nueva
versión construye su propia imagen e instala herramientas bajo demanda, y los hooks muestran un recordatorio de que
las imágenes de versiones antiguas siguen ocupando disco.

## Lo mismo, a mano

```bash
# 1. stopped containers and images of the suite (no -f: Docker refuses what is still in use)
docker ps -aq --filter label=org.opencontainers.image.title=code-quality-suite --filter status=exited | xargs -r docker rm
docker image ls code-quality-suite --format '{{.Repository}}:{{.Tag}}' | xargs -r docker image rm
docker image prune -f --filter label=org.opencontainers.image.title=code-quality-suite
# 2. only if the suite folder changed: re-point each repository
bash /c/dev/code-quality-suite/install.sh /path/to/repo
# 3. commit: the base image and the tools are rebuilt on demand
```

## OT alfanumérica (4.0.1)

El valor por defecto de `branches.levels[1]` (la OT, segundo segmento de `<version>/<ot>/...`) pasó de
`^[0-9]+$` a `^[A-Za-z0-9]+$`, así que `ABC123` es una OT igual que `188858`. La suite nunca reescribe
un `.quality-rules.json` existente más allá de la migración 5.0.0 de arriba, y un fichero creado antes de 4.0.1
guarda el valor antiguo. Para aceptar OT con texto en un repositorio, define a mano el segundo elemento de
`branches.levels`:

```json
"branches": { "levels": ["<keep the first item, the semver regex>", "^[A-Za-z0-9]+$"] }
```

Las OT numéricas siguen funcionando. `ABC1` y `abc1` son ramas distintas (no se comprueban las mayúsculas).
`RELEASE`, `ORIGINAL` y (con el flujo squash) `TESTING` no pueden usarse como nombre de OT.

## Copia fijada de la suite (7.2.0)

Desde la 7.2.0 `install.sh` apunta cada repositorio a una copia de la suite por versión
(`$QS_HOME/suite/<version>`), no al checkout de la suite. Los repositorios instalados antes siguen
apuntando al checkout, y por tanto siguen sus cambios de rama, hasta que los reinstales con
`install.sh <repo>`, `git instalar` o `git actualizar-suite`. Para comprobar uno, mira
`QUALITY_SUITE_DIR` en `.git/hooks/quality-suite.env`: una ruta bajo `suite/<version>` está fijada.
En el repositorio de la propia suite usa `install.sh --dev` (o `QS_DEV_SUITE=1`): apunta al checkout.

## Carpeta compartida de IA (7.2.0)

- **Dónde:** `~/.code-quality-suite/shared` (`QS_SHARED_HOME` la mueve; para pruebas). Contiene
  `.agents/skills/` (con `git-commands`), `.claude/agents/`, `.opencode/agents/`, `manifest.json`
  (versión, ruta de la suite y sha256 de cada fichero) y `<home>.history` (cada ruta y sha256
  distribuidos hasta ahora). Los ficheros son de solo lectura.
- **La crea** `install.sh` desde la copia fijada de la versión: la construye en una carpeta hermana y
  luego la intercambia, así que una construcción fallida conserva la anterior y solo avisa.
- **Una sola para todas las versiones:** gana la última instalación. Instalar una versión reescribe
  la carpeta, y todos los repositorios enlazados ven los ficheros nuevos al momento. Los
  repositorios no quedan fijados a la versión de sus enlaces.
- **Refresco:** una reinstalación convierte además en enlaces las copias antiguas sin cambios de los
  repositorios de `repos.list`, e imprime `[install] N repos refrescados`. Tus ficheros propios no se
  tocan.
- **Comprobar y reparar:** `git ia --estado` (estados en
  [GIT-COMMANDS.md, git ia](GIT-COMMANDS.md#git-ia)); `git ia --actualizar --reenlazar` enlaza lo que
  falta o está roto, vuelve a enlazar las copias y convierte en enlaces las copias antiguas sin editar.
- **Carpeta borrada o movida:** sus enlaces aparecen como `broken`. `git ia --actualizar` sin carpeta
  en uso convierte cada enlace roto en una copia normal; una reinstalación la reconstruye, y
  `git ia --actualizar` vuelve a enlazar los elementos.
- **Desactivarla:** `QS_SHARED=0` (para un comando o para la instalación): los repositorios guardan
  copias normales. No hay clave de configuración.

## Tabla de ramas especiales (6.0.0)

`branches.special` (ver `docs/QUALITY-RULES.md`) guarda las reglas de los tipos de rama reservados.
Un fichero de reglas escrito por 5.x se migra una vez (`branches.model` pasa a 6) y recibe
`branches.special.DOCS.on_release: "optional"`: el escritor de changelog de 5.x (publicación de OT) sigue
funcionando. Los ficheros nuevos reciben `required`: DOCS escribe el changelog. Para cambiar un repositorio
existente, termina sus árboles de versión abiertos y después define `on_release` como `"required"` en `.quality-rules.json`.
`"FORMAT": false` (o cualquier tipo) desactiva un tipo; cualquier propiedad puede sobrescribirse por separado.

`branches.ot_tag` ahora es `branches.ot_ref` (por defecto `refs/ot/{version}/{ot}`): las etiquetas son solo
números de versión, así que la publicación de OT escribe una referencia oculta en lugar de la etiqueta `ot/<v>/<ot>`. La
migración renombra la clave y asocia `ot/...` con `refs/ot/...`. Las etiquetas `ot/...` ya subidas se quedan
como están; para mover una: `git update-ref refs/ot/<v>/<ot> ot/<v>/<ot>`, sube la referencia y después
borra la etiqueta (`git push origin --delete ot/<v>/<ot>`).

## Lo que conserva una actualización

| Se conserva | Dónde |
| --- | --- |
| las reglas de cada repositorio y sus versiones fijadas | `<repo>/.quality-rules.json` (las claves nuevas de la nueva versión se añaden; las tuyas nunca se sobrescriben; 5.0.0 también migra `branches.flow`/`model` y `levels[1]`, ver arriba) |
| las respuestas a las preguntas de versión, `QUALITY_HEAVY_CMD` | `<repo>/.git/hooks/quality-suite.env` |
| los alias de rama y las ramas | configuración del repositorio (se refresca) |
| la lista de repositorios | `~/.config/code-quality-suite/repos.list` |

Se elimina: las imágenes de las otras versiones y las herramientas que contienen, y los contenedores parados de la suite.
Se conserva: los contenedores en marcha y su imagen, las etiquetas que no son versiones (`wt-textot`), las imágenes que no
son de la suite. Nada cambia en los árboles de trabajo.

## Skill nueva en 4.0.0

La skill `dev-documents` (formato e ids de los ficheros de `dev_documents/`) llega a un repositorio con
`git ia --actualizar` (añade la carpeta de la skill nueva), y después `bash <suite>/scripts/ai-sync.sh`
(la copia en `.claude/skills/` para Claude Code).

## Actualizar los ficheros de IA a 3.0.0

`git ia --actualizar` reescribe los ficheros de IA propios de la suite (skills, `.claude/agents/*`,
`.claude/settings.json`) y añade los nuevos (la skill `team-flow`). Nunca borra un fichero
y nunca reescribe `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `opencode.json` ni `knowledge/`.

- **`analyst` ahora es `systems-analyst`.** Borra la copia antigua y después regenera los agentes de OpenCode
  (elimina `.opencode/agents/analyst.md`):

  ```bash
  git ia --actualizar
  rm -f .claude/agents/analyst.md
  bash <suite>/scripts/ai-sync.sh
  ```

  Sustituye `analyst` por `systems-analyst` en tus propios prompts y notas.
- **`AGENTS.md` es tuyo.** Actualiza a mano su tabla de roles: `analyst` -> `systems-analyst`, la
  sesión principal es también el analista de negocio, y el flujo es la skill `team-flow` (compara con
  `<suite>/ai-template/AGENTS.md`). Lo mismo para las líneas de delegación de `CLAUDE.md`. Para 5.0.0,
  la regla 5 de `AGENTS.md` gana la excepción de `git integra` sobre un `<F>/ORIGINAL` (flujo squash).

## Detrás de un proxy

Las descargas de herramientas se hacen en `docker build`. Define el proxy una vez en Docker Desktop (Settings >
Resources > Proxies) o en `~/.docker/config.json` (`"proxies"`), y Docker lo pasa a las
construcciones. Las comprobaciones nunca usan la red.

## Solución de problemas

| Mensaje | Solución |
| --- | --- |
| `the suite is not at '...' (moved or deleted)` | `git actualizar-suite` desde la carpeta nueva, o `bash <suite>/install.sh <repo>` |
| `Another repository is changing the image; waiting...` | otro commit está instalando herramientas; continúa solo |
| `Images of other suite versions are still on disk` | `git actualizar-suite` las libera (o `bash <suite>/install.sh <repo>` para las más antiguas) |
| `WARN: kept code-quality-suite:<v>: container <id> is running` | una comprobación sigue en marcha; vuelve a ejecutar `git actualizar-suite` cuando termine |
| `kept code-quality-suite:<tag> (not a version tag ...)` | no se elimina a propósito; `docker image rm code-quality-suite:<tag>` si ya no la necesitas |
| `used by <repo>` | ese repositorio sigue apuntando a una carpeta de suite antigua; `git actualizar-suite` lo reapunta y libera la imagen |
| una herramienta no se pudo instalar | `QS_RETRY_FAILED=1 git commit ...` (las comprobaciones integradas se ejecutan mientras tanto; las demás herramientas del lote se conservan) |
| `could not be added to the image` | falló toda la construcción (red, proxy); registro en `~/.config/code-quality-suite/install.log`; el siguiente commit lo reintenta |
| `existing rules file: branches.flow set to merge` | informativo: ver [Migración a 5.0.0](#migración-a-500-el-flujo-de-git) |
| `TESTING is a sandbox: it cannot be merged, rebased or integrated` | mueve los commits con `git testing repartir`; ver [GIT-WORKFLOW.md](GIT-WORKFLOW.md) |
| `git ia --estado` muestra `broken` | la carpeta compartida se movió o se borró; reinstala y ejecuta `git ia --actualizar` |
| `git ia --estado` muestra `override` | un fichero tuyo donde se espera un enlace compartido; se conserva (bórralo para recuperar el compartido) |
