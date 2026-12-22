# API

<!-- Convention: OpenAPI Specification (https://spec.openapis.org/oas/latest.html) for HTTP APIs; RFC 9110 for HTTP semantics. -->

Las interfaces que usan otras herramientas y scripts. La suite no tiene API HTTP propia; la
pasarela de IA (sección 5) es compatible con OpenAI.

## 1. Motor (`engine/qs.py`, punto de entrada de la imagen)

```bash
MSYS_NO_PATHCONV=1 docker run --rm --network none --read-only -v "$(pwd -W 2>/dev/null || pwd):/workspace" -w /workspace code-quality-suite:<version> <command> ...
```

| Comando | Qué hace | Salida |
| --- | --- | --- |
| `run <files...>` | puerta de codificación, sincronización de reglas, pipelines (`QUALITY_MODE=fix\|check`) | 0 ok, 1 hallazgos, 2 reglas inválidas |
| `explain <files...>` | clasificación y herramientas previstas | 0 |
| `langs <files...>` | ids de lenguaje (y `lang/subtype`, `tool:<id>`) a instalar | 0 |
| `sync <files...>` | solo crea o rellena el fichero de reglas | 0 |
| `ask <files...>` | versiones a preguntar para lenguajes nuevos (TSV) | 0 |
| `policy` | política de commits y ramas como líneas `KEY='value'` | 0 |
| `encoding [--fix] <files...>` | informe de codificación y mojibake; `--fix` repara en el sitio | 0 limpio, 1 problemas |
| `version-set <v> [--pom update\|snapshot\|check\|off] [--version-file F]` | escribe la versión en VERSION, pom.xml, package.json; imprime los ficheros cambiados | 0 |
| `version-get` | versiones declaradas (JSON) | 0 |
| `version-align WINNER FILE...` | da a los ficheros la versión de WINNER (merge driver) | 0 |
| `release-notes --version V --tip REV --base REV [--date D] [--tag T] [--previous V] [--write]` | entrada de Common Changelog (stdout); consejo de semver (stderr); `--write` la fusiona en CHANGELOG.md | 0 |
| `release-docs --version V [--date D]` | badge del README y CITATION.cff; imprime los ficheros cambiados | 0 |
| `repo-files [--force] [-n] [NAME...]` | crea los ficheros estándar que faltan | 0 |

Los ficheros también pueden venir de una lista separada por NUL: `QS_FILES_FROM=/qs-state/files.lst`.

## 2. Variables de entorno

| Variable | La lee | Significado |
| --- | --- | --- |
| `QUALITY_MODE` | motor | `fix` (commit) o `check` (push, CI) |
| `QUALITY_LEVEL` | motor | sustituye el nivel del fichero de reglas |
| `QUALITY_LOG_LEVEL` / `_FORMAT` / `_FILE` / `_CONSOLE` | motor, hooks | registro ([docs/LOGGING.md](docs/LOGGING.md)) |
| `QS_ROOT`, `QS_RULES`, `QS_STATE` | motor | raíz del repositorio, fichero de reglas, carpeta de estado |
| `QS_BASE_REV` | motor | revisión de la versión anterior (codificación: el daño antiguo solo avisa) |
| `QS_GIT_DIR` | motor | almacén de objetos de solo lectura (los hooks lo montan en `/qs-git`) |
| `QS_BRANCH` | motor | rama de la que se hace commit o push (comprobación de VERSION) |
| `QS_REPO_NAME` | motor | nombre de la carpeta del clon (repo-files) |
| `QUALITY_HEAVY_CMD` | pre-push | etapa pesada, p. ej. `mvn -B verify` |
| `QS_HOOK_LINKS=0`, `QS_REPO_FILES=0`, `QS_SKIP_IMAGE=1` | install.sh | stubs, sin ficheros de repositorio, solo hooks |
| `QS_RETRY_FAILED=1` | ensure-langs | reintenta las herramientas cuya instalación falló |
| `QS_BR_DELIVERY` | comprobaciones de flujo, publicar | exportada desde `branches.delivery`: `auto` (por defecto), `pr` o `push` |
| `QS_BR_MAIN` | comprobaciones de flujo, publicar | exportada desde `branches.main`: la rama de producción (por defecto `main`) |
| `QS_COMMIT_FORBIDDEN_COAUTHORS` | commit-msg, comprobación `messages` | exportada desde `commit.forbidden_coauthors`: los globs unidos por `\|` |
| `QS_CI_FORMAT=github` | `ci-flow-check.sh`, `ci-check.sh`, `ci-rules-drift.py` | imprime los hallazgos como anotaciones de GitHub (`::error`); otro valor, texto plano |
| `QS_FC_WEEKLY=1` | `ci-flow-check.sh` (`tags`) | la pone la ejecución semanal de CI: revisa todo el historial, no solo los commits subidos |
| `QUALITY_ALLOW_REBASE=1` | pre-rebase | salta la protección de rebase una vez |

## 3. Fichero de reglas

`.quality-rules.json` en la raíz del repositorio, validado por `schema/quality-rules.schema.json`
(los editores lo autocompletan). Secciones: `level`, `exclude`, `encoding`, `commit`, `branches`, `global`,
`languages`, `tests`. Referencia: [docs/QUALITY-RULES.md](docs/QUALITY-RULES.md) and
[docs/GIT-WORKFLOW.md](docs/GIT-WORKFLOW.md) (`branches`).

### 3.1 Claves de política añadidas en 8.0.0

| Clave | Por defecto | Valores | Entorno | Significado |
| --- | --- | --- | --- | --- |
| `branches.delivery` | `auto` | `auto`, `pr`, `push` | `QS_BR_DELIVERY` | cómo llega a la forja una release integrada: `push` sube directamente, `pr` abre una pull request, `auto` pregunta al proveedor (PR si la exige, si no push) |
| `branches.main` | `main` | un nombre de rama | `QS_BR_MAIN` | la rama de producción que mueve `git publicar --main` y comprueba la parte `main` de `tags` |
| `commit.forbidden_coauthors` | Claude, Anthropic, GPT, OpenAI, Copilot, Gemini, Aider, Codex, `*@anthropic.com`, `*@openai.com` | lista de globs no vacíos (sin distinguir mayúsculas) | `QS_COMMIT_FORBIDDEN_COAUTHORS` | globs de nombre o correo rechazados en los trailers `Co-Authored-By:` (regla 10 de AGENTS.md) |

`auto` se resuelve en cada `git publicar`: con proveedor para el host del remoto y sesión de `gh`
iniciada, decide una sola llamada de lectura; si no, la release se sube directamente y una línea
lo dice. Pon `pr` o `push` para saltarte la detección. `engine/policy.py` valida la política: un
valor de `delivery` desconocido se rechaza.

CI lee el fichero de reglas versionado `.github/quality-rules.json` en lugar del
`.quality-rules.json` personal cuando el repositorio lo incluye. Sus claves tienen los mismos
nombres. La comprobación `tools/ci-rules-drift.py` (regla G8) rechaza un valor que debilite uno por
defecto, salvo que el mismo objeto lleve una clave `why` (o `<clave>_why`) con el motivo.

## 4. Alias de git

Cada comando del flujo de trabajo es un alias de git. El manual de cada uno (sintaxis, qué hace,
quién lo ejecuta) es [docs/GIT-COMMANDS.md](docs/GIT-COMMANDS.md); `git ayuda [command]` lo imprime
en el terminal. Los alias de repositorio los registra `install.sh` (`configure_repo`); los globales,
`setup-global.sh`. La columna Versión es la versión que registra el alias por primera vez.

| Alias | Versión | Sintaxis | Propósito | Manual |
| --- | --- | --- | --- | --- |
| `np` / `nueva-padre` | 4.2.1 | `git np <name> [--from <branch>]` | rama padre nueva (versión u OT) | [np](docs/GIT-COMMANDS.md#git-np) |
| `nr` / `nueva-final` | 4.2.1 | `git nr <name> [--from <ORIGINAL>]` | rama final nueva para una tarea | [nr](docs/GIT-COMMANDS.md#git-nr) |
| `convertir-padre` | 4.2.1 | `git convertir-padre [--yes]` | una rama final pasa a ser padre | [convertir-padre](docs/GIT-COMMANDS.md#git-convertir-padre) |
| `subir` | 4.2.1 | `git subir` | sincroniza una rama con su padre y la sube | [subir](docs/GIT-COMMANDS.md#git-subir) |
| `integra` | 4.2.1 | `git integra [-m "<subject>" [-m "<body>"]] [--force]` | integra en el ORIGINAL padre | [integra](docs/GIT-COMMANDS.md#git-integra) |
| `arbol` | 4.2.1 | `git arbol [prefix]` | muestra el árbol de ramas y su estado | [arbol](docs/GIT-COMMANDS.md#git-arbol) |
| `estructura` / `es` | 4.2.1 | `git es [file] [-n] [--push] [--convertir]` | crea un árbol de ramas desde stdin | [es](docs/GIT-COMMANDS.md#git-estructura--git-es) |
| `changelog` | 4.2.1 | `git changelog [tag] [--version <v>] [-o <file>]` | vista previa del contenido de una release | [changelog](docs/GIT-COMMANDS.md#git-changelog) |
| `release` | 4.2.1 | `git release [tag] [--version <v>] [--yes] [--no-push]` | prepara la release de una versión | [release](docs/GIT-COMMANDS.md#git-release) |
| `publicar` | 4.2.1 | `git publicar [tag] [--version <v>] [--yes] [--no-push]` | publica en develop la release revisada | [publicar](docs/GIT-COMMANDS.md#git-publicar) |
| `combinar` | 4.2.1 | `git combinar [--incluir <v1,v2...>] [--version <v>] [--yes]` | une varias releases preparadas en una | [combinar](docs/GIT-COMMANDS.md#git-combinar) |
| `nueva-version` / `nv` | 4.2.1 | `git nv <version> [--from <branch>] [--arbol-completo] [-n]` | árbol de versión de prueba o prerrelease | [nv](docs/GIT-COMMANDS.md#git-nueva-version--git-nv) |
| `repo-files` / `ficheros-repo` | 4.2.1 | `git repo-files [-n] [--force NAME...]` | crea los ficheros estándar que faltan | [repo-files](docs/GIT-COMMANDS.md#git-repo-files) |
| `encoding` | 4.2.1 | `git encoding [--fix] [file...]` | comprueba o repara la codificación de los cambios | [encoding](docs/GIT-COMMANDS.md#git-encoding) |
| `clonar` | 4.2.1 | `git clonar <url> [folder]` | clona y configura (global) | [clonar](docs/GIT-COMMANDS.md#git-clonar) |
| `iniciar` | 4.2.1 | `git iniciar [folder] [--sin-ia] [--remoto <url>]` | inicia un proyecto nuevo (global) | [iniciar](docs/GIT-COMMANDS.md#git-iniciar) |
| `instalar` | 4.2.1 | `git instalar [repo]` | configura un clon que ya está en disco (global) | [instalar](docs/GIT-COMMANDS.md#git-instalar) |
| `ia` | 4.2.1 | `git ia [--actualizar [--reenlazar] \| --estado]` | añade o refresca los ficheros de agentes de IA; enlaza con la carpeta compartida (global) | [ia](docs/GIT-COMMANDS.md#git-ia) |
| `ayuda` | 4.2.1 | `git ayuda [command]` | imprime el manual (global) | [ayuda](docs/GIT-COMMANDS.md#git-ayuda) |
| `actualizar-suite` | 4.2.1 | `git actualizar-suite [--status \| --langs "..." \| --lazy \| --yes]` | actualiza la suite en esta máquina (global) | [actualizar-suite](docs/GIT-COMMANDS.md#git-actualizar-suite) |
| `testing` | 5.0.0-RC1 | `git testing crear \| estado \| repartir ...` | prueba varias ramas juntas en un sandbox | [testing](docs/GIT-COMMANDS.md#git-testing) |
| `migracion` | 6.0.0 | `git migracion`; también `git np <v> --migracion` | crea `<v>/MIGRATION` (humano) | [migracion](docs/GIT-COMMANDS.md#git-migracion) |
| `intentos` | 6.0.0 | `git intentos <task> <N>` | ramas ATTEMPT con worktrees (lead) | [intentos](docs/GIT-COMMANDS.md#git-intentos--git-elegir) |
| `elegir` | 6.0.0 | `git elegir <task>` | ordena los intentos; el humano confirma (humano) | [elegir](docs/GIT-COMMANDS.md#git-intentos--git-elegir) |
| `revision` | 6.0.0 | `git revision <task> [--aplicar [c...]] [--descartar]` | rama REVIEW de una tarea (reviewer, autor) | [revision](docs/GIT-COMMANDS.md#git-revision) |
| `cuarentena` | 6.0.0 | `git cuarentena <task> [--borrar]` | rama QUARANTINE (external-worker; lead o humano) | [cuarentena](docs/GIT-COMMANDS.md#git-cuarentena--git-aceptar) |
| `aceptar` | 6.0.0 | `git aceptar <c...> --a <branch>` | cherry-pick de un commit en cuarentena, `Reviewed-by:` (lead o humano) | [aceptar](docs/GIT-COMMANDS.md#git-cuarentena--git-aceptar) |
| `checkpoint` | 6.0.0 | `git checkpoint "<msg>" [--lista] [--volver <n>]` | puntos de guardado locales (cualquier agente) | [checkpoint](docs/GIT-COMMANDS.md#git-checkpoint) |
| `spike` | 6.0.0 | `git spike [--llevar <branch> <task>]` | rama SPIKE; `--llevar` saca commits (cualquiera) | [spike](docs/GIT-COMMANDS.md#git-spike) |
| `limpiar-unmerged` | 5.0.0-RC1 | `git limpiar-unmerged [-n] [--yes]` | borra las ramas archivadas `unmerged/...` ya integradas | [limpiar-unmerged](docs/GIT-COMMANDS.md#git-limpiar-unmerged) |
| `amend` | 5.0.0-RC1 | `git amend [git commit --amend options]` | enmienda un commit pasando por los hooks | aún ninguno en GIT-COMMANDS.md |

No listados, aplazados a una versión posterior: `git refactor`, `git tests`, `git formatear`,
`git docs` y `git changelog --escribir`. El estado de las ramas especiales está en
[GIT-COMMANDS.md sección 5](docs/GIT-COMMANDS.md#5-branches).

Merge driver `qs-version` (`.git/info/attributes`: `/VERSION`, `pom.xml`, `package.json`):
`bash scripts/merge-version.sh %O %A %B %P`.

### 4.1 Guía de uso

Cinco recorridos habituales. Cada paso indica quién lo ejecuta; los detalles están en el
[manual](docs/GIT-COMMANDS.md). Nombres de rama: `<version>/<ot>/<task>`.

1. **Empezar una versión** (humano):

   ```bash
   git checkout develop && git np patch          # 6.22.7/ORIGINAL
   ```

2. **Hacer una tarea** (developer, en su propia rama final):

   ```bash
   git nr login --from 6.22.7/188858/ORIGINAL    # 6.22.7/188858/login
   # edit, then: git add -A && git commit -m "feat(login): add certificate login"
   git subir                                     # rebase onto the OT ORIGINAL and push
   ```

3. **Ciclo de corrección** (developer, misma rama final):

   ```bash
   git arbol                                     # where am I, what is behind
   git encoding --fix                            # only if a commit stopped with ENCODING
   git commit -m "fix(login): accept expired certificates"
   git subir                                     # after the parent moved
   ```

4. **Cerrar una OT** (lead): cada tarea integrada en el ORIGINAL de la OT y luego la OT sube:

   ```bash
   git checkout 6.22.7/188858/login && git integra -m "feat(login): add certificate login"
   git checkout 6.22.7/188858/ORIGINAL && git integra -m "feat(login): OT 188858 login" -m "<why>"
   ```

5. **Publicar una versión** (humano, tras integrar todas las OT):

   ```bash
   git changelog                                 # preview: changes, semver advice, checks
   git release                                   # 6.22.7/RELEASE for review
   git publicar                                  # after review: into develop, tagged
   git limpiar-unmerged -n                       # later: preview the archive cleanup
   ```

## 5. Pasarela de IA (`ai-stack/`)

Proxy LiteLLM en `http://localhost:4000/v1`, compatible con OpenAI (`POST /v1/chat/completions`,
`GET /v1/models`), clave `LITELLM_MASTER_KEY` (o una clave virtual) como `Authorization: Bearer`.

| Nombre del modelo | Uso |
| --- | --- |
| `role-lead`, `role-review` | planificación, revisión (de pago, sin alternativa gratuita) |
| `role-dev` | cambios de código |
| `role-intern` | tareas baratas (cadena gratuita) |
| `role-long` | contexto largo |
| `role-local` | modelo local de Ollama: código regulado |

`LITELLM_CONFIG=demo.yaml` pone todos los roles en niveles gratuitos (solo código público o
inventado). Detalles: [docs/AI-SETUP.md](docs/AI-SETUP.md), [docs/AI-DEMO.md](docs/AI-DEMO.md).

```bash
curl -s http://localhost:4000/v1/chat/completions -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -H 'Content-Type: application/json' \
  -d '{"model": "role-dev", "messages": [{"role": "user", "content": "hello"}]}'
```

## 6. Comprobaciones de flujo en CI (`scripts/ci-flow-check.sh`)

La línea de comandos de las comprobaciones de flujo del servidor. El job `flow` de CI ejecuta una
por paso, y las mismas se ejecutan en local en el hook pre-push (`fc_<check>_local`), donde un
hallazgo rechaza el push. Para reproducir en tu máquina un paso en rojo:

```bash
bash scripts/ci-flow-check.sh <check> --ref <ref> [--before <sha>] [--after <sha>] [--remote <name>]
```

| Opción | Significado |
| --- | --- |
| `<check>` | la comprobación (tabla de abajo); se rechaza un nombre con otros caracteres |
| `--ref REF` | la referencia subida, completa (`refs/heads/x`, `refs/tags/x`); obligatoria |
| `--before SHA`, `--after SHA` | punta antigua y nueva del push; una antigua vacía o a ceros es una referencia nueva |
| `--remote NAME` | remoto con el que se excluyen los commits que ya tiene (por defecto `origin`) |

| Comprobación | Qué detecta |
| --- | --- |
| `names` | nombres de rama que incumplen las reglas; una rama final por detrás de su padre (para saltarlo: `QUALITY_SKIP_PARENT_CHECK=1`) |
| `messages` | mensajes de commit: asunto Conventional, bloque `Files:`, coautor de IA prohibido (G4), `fixup!`/`squash!`/`amend!` en ramas compartidas (G5); en PR de forks o bots es un aviso, salvo G4 |
| `history` | merges que meten un hijo en un ORIGINAL, squashes que nombran un tipo de rama prohibido, reescrituras de referencias compartidas (HC1, HC2, HC6) |
| `tags` | etiquetas de release (anotadas, bien formadas, coherentes con VERSION, CHANGELOG y la insignia), etiquetas inmutables, ninguna `refs/tags/ot/*`, `refs/ot/*` nunca movidas ni borradas, `main` solo avanza a un commit de `develop` con etiqueta de release (G2) |
| `develop` | cada commit nuevo de `develop` es un commit de release de un solo padre con `Refs: <v>/RELEASE -> develop`, o una fila de errores conocidos, o el commit que une etiquetas de versión sueltas sin cambiar ficheros (G1); con entrega `pr`, un commit que no pertenece a ninguna PR fusionada |
| `specials` | rutas de los tipos especiales de rama (HC5); `CHANGELOG.md` y la insignia solo en `DOCS` |

Las partes de una comprobación (`tags-main`, `messages-coauthor`, `develop-pr`, ...) se ejecutan con
ella y no se llaman por su nombre.

Salida: una línea por hallazgo, `<check>: <subject>: <problem>; fix: <hint>`. Los avisos también se
imprimen, pero no cuentan. Con `QS_CI_FORMAT=github` cada hallazgo es una anotación
`::error title=<check>::...`, que GitHub muestra en la ejecución. `QS_FC_WEEKLY=1` (la pone la
ejecución semanal) hace que `tags` revise todo el historial.

| Código | Significado |
| --- | --- |
| `0` | sin hallazgos |
| `1` | al menos un hallazgo |
| `2` | error de uso, comprobación desconocida o fichero de comprobación sin punto de entrada |

La comprobación del fichero de reglas es otra herramienta: `python3 tools/ci-rules-drift.py [<file>]`
(por defecto `.github/quality-rules.json`); código `0` sin hallazgos, `1` con hallazgos, `2` fichero
ilegible.
