# Integración con GitHub

Esta guía explica qué impone la suite en GitHub (versión 8.0.0), de qué solo informa, cómo
reproducir en tu máquina una comprobación en rojo y qué debe hacer el humano a mano. Cubre este
repositorio; cualquier proyecto instalado desde `ai-template/` obtiene el mismo mecanismo.

La suite sigue siendo independiente de la forja. GitHub es el primer proveedor de forja; los hooks
locales funcionan sin él.

## Qué se ejecuta en GitHub

El workflow `.github/workflows/ci.yml` se ejecuta en cada push, pull request, etiqueta, borrado,
programación semanal y lanzamiento manual. Tiene estos jobs:

- `plan`: calcula los rangos de commits y decide qué comprobaciones se aplican. Un push sin
  commits nuevos termina aquí ("nothing new").
- `flow`: ejecuta las comprobaciones de ramas, mensajes, historial, etiquetas, ramas especiales y
  develop.
- `quality`: ejecuta la puerta de calidad en la imagen Docker, sobre los ficheros cambiados en el
  rango.
- `selftest`: ejecuta la batería completa de pruebas sobre el código subido.
- `notify`: abre o comenta una incidencia cuando hay una ejecución en rojo en `develop`, `main`,
  una etiqueta de entrega o la ejecución semanal.

Las comprobaciones de estado obligatorias son `ci / plan`, `ci / flow`, `ci / quality` y
`ci / selftest`. Sus valores están en `.github/repo-settings.json` (clave `required_checks`).

### Plataformas de selftest

El job `selftest` de `selftest.yml` une dos jobs, así que la comprobación de estado conserva su
nombre.

| Sistema | Cuándo | Qué se ejecuta |
| --- | --- | --- |
| Linux (`linux`) | en cada ejecución de `selftest`, en tres partes a la vez | tests unitarios, `gen.py --check`, la batería completa de hooks |
| Windows, Git for Windows (`portable`) | cada semana, en etiquetas y a mano | tests unitarios, los casos de `tests/hooks/portable.list`, una instalación con `bootstrap.ps1` |
| macOS (`portable`) | cada semana, en etiquetas y a mano | `brew install bash` (hace falta bash 5), tests unitarios, los casos de `tests/hooks/portable.list` |

El push de una rama o una pull request omiten `portable`, y `selftest` acepta la omisión. Un fallo en
Windows o en macOS deja `selftest` en rojo. La imagen Docker solo se prueba en Linux: los casos de
hooks usan un comando `docker` falso y las herramientas instaladas en el runner.

Los casos que no se ejecutan ahí figuran en `portable.list` con su motivo.

## Límites de lo que la suite impone en GitHub

- github.com no tiene hooks pre-receive. Actions se ejecuta después de aceptar el push. Marca la
  ejecución en rojo; nunca rechaza el push. Un commit malo en `ORIGINAL`, `develop` o `main` se
  corrige con un commit nuevo.
- En GitHub solo los rulesets rechazan un push. Los rulesets no conocen los bloques `Files:`, el
  squash ni las ramas TESTING. La protección de push de secret scanning es una función aparte de
  GitHub, no una comprobación de la suite.
- Los rulesets solo cubren ramas y etiquetas. Las referencias ocultas `refs/ot/<v>/<ot>` no se
  pueden proteger, y un push de ellas no lanza ningún evento de Actions. Las protegen el hook
  local `pre-push` y la comprobación semanal.
- Un ruleset que exige pull requests rechaza todo push directo salvo el de un actor con bypass.
  Ese actor es el administrador del repositorio. Los agentes de esta máquina usan las credenciales
  del humano, así que el bypass también está a su alcance. Los permisos de Claude Code no son una
  frontera de seguridad.
- GitHub no tiene botón de fusión fast-forward. Las fusiones con squash y con rebase escriben un
  commit nuevo con un SHA nuevo. Un push directo de la cabecera de la PR a la rama base (solo el
  actor con bypass) conserva el SHA y marca la PR como fusionada.
- El autor de una PR no puede aprobarla. Las aprobaciones obligatorias se quedan en 0. La
  aprobación del humano es el comando `git publicar --version <v> --completar` (ver el
  procedimiento).
- Una comprobación de estado obligatoria que nunca informa queda pendiente para siempre. Los jobs
  obligatorios no tienen filtro `paths:` a nivel de workflow; siempre se ejecutan y deciden
  dentro.
- Los eventos `schedule` y `delete` ejecutan el fichero de workflow de la rama por defecto
  (`main`). La comprobación semanal y las de borrado empiezan a funcionar cuando `main` contiene
  los workflows.
- Las pull requests desde forks reciben un token de solo lectura y ningún secreto. Ningún workflow
  usa `pull_request_target`.
- Los logs de este repositorio público son públicos. Ningún job imprime valores de entorno ni
  rutas locales.
- Un evento de push lista como máximo 2048 commits. Los jobs usan `git rev-list` sobre un clon
  completo.

## Rechazar o informar, por comprobación

Términos usados a continuación:

- **Rechazar**: un hook local (`pre-commit`, `commit-msg` o `pre-push`) detiene el commit o el
  push en tu máquina.
- **Ruleset**: GitHub rechaza el push. Solo lo hacen los rulesets listados en
  `.github/repo-settings.json`.
- **Informar**: la ejecución de Actions se pone en rojo después del push. Un aviso se muestra,
  pero no cuenta como hallazgo.

| Comprobación | Rechazado en local | Informado por Actions |
| --- | --- | --- |
| names | nombre de rama no válido o reservado; una rama final por detrás de su padre (bypass: `QUALITY_SKIP_PARENT_CHECK=1`); una rama `CHECKPOINT-*` en origin | lo mismo; además, un ruleset rechaza la creación de un `CHECKPOINT-*` |
| messages | reglas de Conventional Commits, bloque `Files:`, líneas de coautor de IA (G4), líneas `Generated with`, asuntos `fixup!`, `squash!`, `amend!` en `ORIGINAL`, `develop` o `main` (G5) | lo mismo, salvo: los commits de PR de forks y bots dan avisos (G4 sigue siendo error); un commit hecho en el editor web de GitHub da un aviso (G6) |
| history | fusiones en una rama `ORIGINAL`, reescrituras de historial, fugas de ramas TESTING | lo mismo; un push forzado a una referencia compartida; un squash cuyo `Squashed:` nombra una rama TESTING, SPIKE, REVIEW, QUARANTINE, CHECKPOINT o ATTEMPT |
| tags | etiqueta de entrega no anotada, con nombre erróneo, o `VERSION`, `CHANGELOG.md` o badge sin actualizar (TC1); mover o borrar una etiqueta en origin (TC4); una etiqueta `refs/tags/ot/*`, o mover o borrar `refs/ot/<v>/<ot>` (TC3); borrar `develop` o `main` (TC6); una actualización de `main` que no sea un fast-forward a un commit de `develop` con etiqueta de entrega (TC5, G2) | lo mismo; una versión combinada que pierde una etiqueta o una sección `## <v>` absorbida (TC2); borrar `<F>/ORIGINAL` cuando tiene ramas hijas (G7, aviso) |
| develop | un commit de `develop` que no sea un commit de entrega (`chore(release): <tag>`, con `(#<n>)` opcional, `Refs: <v>/RELEASE -> develop`) ni un commit de fila de error ni el que une etiquetas de versión sueltas sin cambiar ficheros (G1) | lo mismo; una etiqueta ausente queda pendiente en un evento de `develop` y es error en la ejecución semanal; con entrega `pr`, un commit sin PR fusionada |
| specials | CHANGELOG o badge cambiados fuera de ramas `DOCS`; reglas de rutas de las ramas especiales | lo mismo; la comprobación FORMAT se ejecuta en la imagen y se omite con un aviso cuando no hay imagen disponible |
| gate | la puerta de calidad sobre los ficheros preparados (`pre-commit`) | la puerta sobre los ficheros cambiados en el rango; un escaneo completo solo informa mientras `full-scan-blocking` sea false |
| reglas de CI | nada | un valor por defecto de `.github/quality-rules.json` relajado sin clave `why` (G8, solo cuando el fichero ha cambiado) |
| selftest | la etapa de pruebas de `pre-push` | la batería completa sobre el código subido |

La ejecución semanal (`flow.yml` con `weekly: true`, sobre la rama por defecto) comprueba cada
commit first-parent de `develop` y `main`, cada etiqueta de entrega y cada referencia
`refs/ot/*`. Los hallazgos listados en `.github/history-baseline.json` (pares `{sha, check}`) son
avisos; cualquier otro hallazgo es un error.

## Tabla de comprobaciones y hooks

Cada regla de las comprobaciones de flujo es una función compartida. El comando de CI es
`scripts/ci-flow-check.sh <check>`; el hook local llama a la misma función (`fc_<check>_local`)
por cada referencia subida.

| Comprobación (nombre en CI) | Fichero | Entrada local | Se ejecuta en CI |
| --- | --- | --- | --- |
| `names` | `names.sh` | `pre-push`, `fc_names_local` | sí |
| `messages` | `messages.sh` | `commit-msg` | sí |
| `messages` | `messages-coauthor.sh` | `commit-msg`, `pre-push` (`fc_messages_coauthor_local`) | sí |
| `messages` | `messages-fork.sh` | ninguna | sí (PR de forks y bots) |
| `history` | `history.sh` | `pre-push` (protecciones FG4 y TESTING en el propio hook; no hay `fc_history_local`) | sí |
| `tags` | `tags.sh` | etapa de etiquetas de `pre-push`, `fc_tags_local` | sí |
| `tags` | `tags-immutable.sh` | `pre-push`, `fc_tags_immutable_local` | sí |
| `tags` | `tags-refs.sh` | `pre-push`, `fc_tags_refs_local` | sí |
| `tags` | `tags-main.sh` | `pre-push`, `fc_tags_main_local` | sí |
| `tags` | `tags-trace.sh` | ninguna | sí (semanal, versiones combinadas) |
| `develop` | `develop.sh` | `pre-push`, `fc_develop_local` | sí |
| `develop` | `develop-pr.sh` | ninguna | sí (entrega `pr`) |
| `specials` | `specials.sh` | `pre-commit` (rutas especiales, `special_check_staged`) y `pre-push` (`fc_specials_local`) | sí |

## Modos de entrega

La clave de política `branches.delivery` decide cómo `git publicar` lleva una entrega a `develop`
y cómo se mueve `main`. Valores: `push`, `pr`, `auto`. El valor por defecto es `auto`. Este
repositorio fija `pr` en `.github/quality-rules.json`.

| Modo | La entrega llega a `develop` con | `main` se mueve con |
| --- | --- | --- |
| `push` | un push atómico de `develop`, la etiqueta y el borrado de `<v>/RELEASE` | push fast-forward |
| `pr` | pull request `<v>/RELEASE -> develop`, completada con `--completar` | pull request `develop -> main`, fast-forward |
| `auto` | `pr` cuando el proveedor dice que la rama destino exige pull request; si no, `push` | igual que el modo resuelto |

Cómo decide `auto`: debe existir el proveedor para el host de origin y `gh` debe tener la sesión
iniciada. Una llamada de solo lectura decide si se aplica una regla `pull_request`. Un host
desconocido, sin `gh`, sin sesión o un error de la API hacen que se use `push`, con una línea que
lo dice.

Si se rechaza un push directo porque el remoto exige una pull request (GitHub `GH013`), se
conserva el estado para reanudar y el mensaje indica que pongas `branches.delivery` a `pr` (hace
falta `gh auth login`).

Con entrega `pr`, `git bug-conocido` entrega su fila de `KNOWN_BUGS.md` mediante una rama efímera
`<version>/bug/<slug>-<sha7>` y una pull request.

## Procedimiento de entrega con PR

Pasos de una entrega cuando `branches.delivery` es `pr`. Todos los ejecuta el humano: `git
publicar` es solo humano (GIT-COMMANDS, `Who:`), y las listas de permisos además deniegan
`--completar` y `--main` a los agentes (PG1).

1. Construye el commit de entrega y abre la PR:

   ```bash
   git publicar --version <v>
   ```

   Crea el único commit `chore(release): <tag>` en `<v>/RELEASE` (encima de `develop`), crea la
   etiqueta anotada en local (sin subirla), sube `<v>/RELEASE` con un lease basado en un fetch
   reciente, abre la PR `<v>/RELEASE -> develop` y la registra en
   `git config qs.publish.<v>.pr`. `develop` no se mueve. Imprime el siguiente comando.

2. Revisa la PR en la forja. Espera a que las comprobaciones obligatorias (`ci / plan`,
   `ci / flow`, `ci / quality`, `ci / selftest`) estén en verde. Un squash del proveedor puede
   añadir `(#<n>)` al asunto y se acepta: `.github/repo-settings.json` fija
   `squash_merge_commit_title` a `COMMIT_OR_PR_TITLE`, la comprobación `develop` (G1) admite ese
   sufijo y `--completar` compara el árbol, no el asunto.

3. Completa la entrega:

   ```bash
   git publicar --version <v> --completar
   ```

   Repetir sin más `git publicar --version <v>` también reanuda. El comando se niega cuando la PR
   está cerrada, cuando su cabecera difiere de la punta de `<v>/RELEASE` o cuando una
   comprobación obligatoria está pendiente o en rojo; en ese caso no cambia nada. Después sigue
   uno de estos caminos:

   - (a) La cabecera de la PR hace fast-forward de `develop`: un push atómico de `develop` y la
     etiqueta. El proveedor marca la PR como fusionada. `<v>/RELEASE` se borra cuando el
     proveedor informa de la fusión.
   - (b) El push se rechaza porque se exige una pull request: el comando para y pide al humano que
     fusione la PR en la web (squash) y repita `--completar`, que sigue por (c).
   - (c) La PR ya está fusionada: se comprueba que el commit de fusión está en `develop` y tiene el
     mismo árbol que `<v>/RELEASE`; la etiqueta local se pone en él y se sube. Que tenga un solo
     padre y el asunto de release lo comprueba CI (G1).

   Si la verificación falla, se conservan `<v>/RELEASE`, la etiqueta y el estado para reanudar, y
   se imprime el comando exacto de recuperación.

4. Mueve `main` (solo el humano):

   ```bash
   git publicar --main [<tag>]
   git publicar --main [<tag>] --completar
   ```

   El destino es un commit con etiqueta de entrega del historial first-parent de `develop` (por
   defecto, el más reciente). Con entrega `pr`, `--main` abre la pull request `develop -> main`
   solo cuando la punta de `develop` es el commit etiquetado; después `--completar` solo hace el
   push fast-forward. Un destino que no sea fast-forward se rechaza. `main` nunca se fusiona con
   squash ni con commit de fusión; si se rechaza el push fast-forward, hace falta el actor con
   bypass.

Para olvidar el estado de publicación de una versión, ejecuta
`git publicar --reset --version <v>`.

## Pull requests de forks y bots

- Las pull requests desde forks deben apuntar a `develop`. Cualquier otro destino es un error.
- En las PR de forks, los hallazgos de mensaje de commit y de `Files:` son avisos. Las líneas de
  coautor de IA (G4) siguen siendo un error.
- Nunca fusiones una PR de fork con el botón.
- Adopción (humano): ejecuta `git nr <task>` en el árbol de la versión, aplica la PR como un solo
  commit con `git cherry-pick -n <base>..<head>` y escribe un commit con un trailer
  `Reviewed-by:` y un trailer `Co-authored-by:` para quien contribuyó. Cierra la PR con un enlace
  al commit adoptado.
- Las ramas de Dependabot (`dependabot/**`) pasan la comprobación de nombres gracias a la clave
  `branches.allow` (`^dependabot/`). Se tratan como las PR de forks. Dependabot actualiza GitHub
  Actions cada semana y apunta a `develop`.

## Reproducir en local un push en rojo

1. Abre el paso en rojo del job `ci / flow`. Su nombre es la comprobación: `names`, `messages`,
   `history`, `tags`, `specials` o `develop`. Las anotaciones dan el fichero y el mensaje.
2. Toma `before` y `after` del evento de push en el log del job. Omite `--before` si la
   referencia es nueva.
3. Ejecuta la comprobación en tu rama:

   ```bash
   bash scripts/ci-flow-check.sh <check> --ref refs/heads/<branch> --before <sha> --after <sha>
   ```

   El remoto por defecto es `origin`; usa `--remote <name>` para otro. El código de salida es 0
   si no hay hallazgos, 1 si hay al menos uno y 2 ante un error de uso o una comprobación
   desconocida. Cada hallazgo es una línea: `<check>: <ref>: <message>; fix: <hint>`.

4. Corrige el commit (por ejemplo, reescribe el mensaje en tu propia rama y vuelve a subir). No
   uses `--no-verify` para saltarte un rechazo local: la misma regla se ejecuta en el servidor y
   pone la comprobación en rojo.

Para ver el formato de anotaciones que usa Actions, define `QS_CI_FORMAT=github` antes del
comando.

## Ajustes manuales de respaldo (solo el humano)

Los ajustes de GitHub son código: `.github/repo-settings.json`, aplicado por
`scripts/gh-settings.sh` (comando `git configurar-github`). Solo lo ejecuta el humano. Los
agentes lo tienen denegado por sus permisos.

- `git configurar-github --diff`: solo lectura; muestra las diferencias entre el JSON y GitHub.
  Es el modo por defecto.
- `git configurar-github --apply`: cambia solo las diferencias; volver a ejecutarlo no cambia
  nada.
- `git configurar-github --apply --prune`: además borra los rulesets que no estén en el JSON (por
  ejemplo, un antiguo ruleset `ot-tags`). `--prune` solo se admite con `--apply`.
- Opciones adicionales: `--repo owner/repo` (por defecto se deduce de la URL de `origin`),
  `--config file` (por defecto, `.github/repo-settings.json` de la suite) y `-h` o `--help`.

El comando se niega cuando `gh` no tiene la sesión iniciada, cuando un token procede de un
fichero versionado y cuando origin no es GitHub. Nunca guarda un token. Ejecuta antes `--diff`.
Aplica los ajustes solo cuando 8.1.0 esté en `develop`, porque las reglas `pr` necesitan la vía
de publicación de 8.1.0.

Si el comando no puede ejecutarse, aplica a mano los mismos valores en los ajustes del
repositorio en GitHub, usando `.github/repo-settings.json` como lista de valores y nombres. Cada
ruleset debe conceder al rol de administrador del repositorio el bypass con `always`.

## Lista de comprobaciones [live] para el humano

Estas comprobaciones necesitan el repositorio real y no pueden ejecutarse en la batería de
pruebas. Marca cada una tras la primera ejecución real y anota la fecha.

- [ ] GJ8: una segunda ejecución de Actions restaura la caché GHA de Buildx; la vía rápida (nada
  nuevo) termina en menos de 1 minuto.
- [ ] FJ8: un push hecho con `--no-verify` de un mensaje de commit malo a una rama de usar y
  tirar pone `ci / flow` en rojo. Los eventos de borrado y las ejecuciones semanales se
  comprueban cuando `main` contenga los workflows.
- [ ] RS10: después de `git configurar-github --apply`, `--diff` no informa de diferencias; se
  rechaza un push de `x/CHECKPOINT-y`; se rechaza un force-push a una rama `*/ORIGINAL` de usar
  y tirar; se rechaza la actualización de una etiqueta de entrega; con entrega `pr`, se rechaza
  un push directo a `develop` desde una cuenta sin bypass.
- [ ] ST5: el job `selftest` termina en menos de 20 minutos con la caché de herramientas
  caliente.
- [ ] Squash: ver qué asunto escribe GitHub con `COMMIT_OR_PR_TITLE` al fusionar una PR de
  entrega.
- [ ] Ajustes manuales: confirmar las rutas de menú de GitHub para aplicar a mano
  `.github/repo-settings.json`.
