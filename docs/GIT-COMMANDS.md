# Comandos git - el manual

Cada comando del flujo de code-quality-suite es un alias de git. Esta página es el manual: qué
hace cada uno, cuándo usarlo y quién lo ejecuta. `git ayuda` la imprime; `git ayuda <command>`
imprime un solo comando. Los agentes de IA reciben su versión en inglés
([en/GIT-COMMANDS.md](en/GIT-COMMANDS.md)) como la skill `git-commands`.

**Who** indica quién ejecuta un comando: *cualquiera* (personas y agentes), *lead* (la sesión del
agente principal o una persona), *humano* (lo decide una persona; los agentes lo proponen y se
detienen).

## 1. Once per machine: the only script you run by hand

Una vez por máquina: es el único script que se ejecuta a mano.

```bash
bash /c/dev/code-quality-suite/git-integration/setup-global.sh
```

Define los alias globales de abajo (funcionan en cualquier carpeta) y la variable `QS_SUITE` con
la carpeta de la suite (en `~/.bashrc` para Git Bash y, en Windows, también para PowerShell y
cmd). Vuelve a ejecutarlo si mueves la suite; `git actualizar-suite` lo ejecuta por ti después de
una actualización.

## 2. Qué comando usar y cuándo

| Quiero... | Comando |
| --- | --- |
| empezar un proyecto nuevo en esta carpeta | `git iniciar` |
| clonar un proyecto y configurarlo | `git clonar <url>` |
| configurar un clon que ya tengo | `git instalar` |
| añadir o refrescar los ficheros de agentes de IA | `git ia` / `git ia --actualizar` |
| ver este manual | `git ayuda [command]` |
| empezar la siguiente versión | `git np patch` (o `minor`, `major`, o `git np 6.22.7`) desde `develop` |
| abrir una orden de trabajo (OT) dentro de una versión | `git np <ot>` desde `<version>/ORIGINAL` |
| empezar mi tarea | `git nr <name>` desde el `ORIGINAL` de la OT |
| planificar un árbol entero de una vez | `git es` (stdin), `git es -n` para previsualizar |
| dar hijas a una rama final | `git convertir-padre` |
| poner mi rama al día y subirla | `git subir` |
| entregar mi rama terminada a su padre (squash) | `git integra` |
| cerrar una OT | `git release` dentro de la OT |
| probar varias ramas juntas | `git testing crear <branch...>` |
| ver cómo está todo | `git arbol`, `git testing estado` |
| borrar ramas archivadas que ya están en develop | `git limpiar-unmerged -n`, después sin `-n` |
| comprobar o reparar la codificación de mis cambios | `git encoding` / `git encoding --fix` |
| documentar un bug encontrado en una versión publicada | `git bug-conocido "<where>" "<symptom>"` |
| una copia de pruebas de una versión (SNAPSHOT, rc) | `git nv <version> --from <branch>` |
| ver qué contendrá una release | `git changelog` |
| cerrar una versión (preparar la release para revisión) | `git release` en `<version>/ORIGINAL` |
| publicar la release revisada en `develop` | `git publicar` |
| terminar una release por pull request (delivery `pr`) | `git publicar --version <v> --completar` (humano) |
| mover `main` a una versión publicada | `git publicar --main [<tag>]` (humano) |
| configurar los ajustes del repositorio en GitHub | `git configurar-github` (humano) |
| juntar varias releases preparadas en una | `git combinar` |
| crear los ficheros estándar que faltan (README...) | `git repo-files` |
| actualizar la suite en esta máquina | `git actualizar-suite` |

## 3. El modelo de ramas en un minuto

```text
develop
└─ 6.22.6/ORIGINAL                   version (Semantic Versioning), always a parent
   └─ 6.22.6/188858/ORIGINAL         work order (OT: letters and digits, e.g. 188858 or ABC123)
      ├─ 6.22.6/188858/login         final branch: one task
      └─ 6.22.6/188858/bank/ORIGINAL a branch with children
         └─ 6.22.6/188858/bank/bugfix
```

- Una rama con hijas acaba en `ORIGINAL`; cualquier otra es final. `ORIGINAL` y `RELEASE` (y
  `TESTING`, con el flujo squash) son hojas reservadas, rechazadas con cualquier combinación de
  mayúsculas y minúsculas (`original`).
- Las ramas finales hacen **rebase** sobre su `ORIGINAL`; las ramas `ORIGINAL` hacen **merge** de
  su padre y nunca se rebasan ni se suben con force (otros construyen sobre ellas). La única
  excepción: `git integra` rebasa un `<F>/ORIGINAL` sobre su padre justo antes de hacerle el
  squash.
- Mensajes de commit: Conventional Commits, solo ASCII, asunto de 50 caracteres como máximo:
  `feat(login): add certificate login`. Cada commit lista los ficheros que cambia (`Files:`).

## 4. Global commands (any folder)

Comandos globales, en cualquier carpeta.

### git iniciar

- **Syntax:** `git iniciar [folder] [--sin-ia] [--remoto <url>]`
- **Qué hace:** `git init` en `main` (si la carpeta aún no es un repositorio), un commit raíz vacío
  (`chore: initial commit`) en `main`, `develop` en ese commit y HEAD en `develop`; después los
  hooks de calidad y los alias del repositorio, la imagen base, los ficheros estándar del
  repositorio (README, CHANGELOG, VERSION...), los ficheros de agentes de IA (`git ia`) y el bloque
  de `.gitignore`; `--remoto` añade `origin`. Su único commit es ese commit raíz vacío: imprime los
  siguientes pasos. Un fichero de reglas nuevo recibe `branches.flow = squash`.
- **Úsalo cuando:** empiezas un proyecto desde una carpeta vacía (o aún sin versionar).
- **Who:** humano.

```bash
mkdir pokemon_test && cd pokemon_test
git iniciar
git add -A && git commit -m "chore: initial project skeleton"
```

### git clonar

- **Syntax:** `git clonar <url> [folder]`
- **Qué hace:** clona y hace todo lo que hace `git instalar`.
- **Úsalo cuando:** empiezas a trabajar en un proyecto remoto existente.
- **Who:** humano.

### git instalar

- **Syntax:** `git instalar [repo]`
- **Qué hace:** en un clon que ya tienes: hooks, alias, bloque de `.gitattributes`, las
  herramientas de los lenguajes que ya contiene (pregunta una vez las versiones que no puede
  detectar), los ficheros estándar que faltan y la migración, una sola vez, de un
  `.quality-rules.json` existente (ver [UPDATING.md](UPDATING.md)). Es idempotente.
- **Úsalo cuando:** un clon no tiene los hooks, o después de que `git actualizar-suite` haya
  informado de un repositorio que no pudo reapuntar.
- **Who:** humano.

### git ia

- **Syntax:** `git ia [--actualizar [--reenlazar] | --estado] [repo]`
- **Qué hace:** añade los ficheros de agentes de IA: `AGENTS.md` (+ `CLAUDE.md`, `GEMINI.md`),
  skills en `.agents/skills` (copiadas a `.claude/skills`), subagentes de Claude Code y OpenCode, el
  hook que ejecuta el gate después de cada edición de un agente y `knowledge/`. Escribe el bloque
  de `.gitignore` que mantiene todos ellos **fuera del repositorio** (también
  `.quality-rules.json`) y saca del índice los que ya estuvieran commiteados (siguen en disco;
  después haz commit). Los ficheros existentes se conservan; `--actualizar` reescribe los ficheros
  propios de la suite (skills, subagentes, este manual) y fusiona las filas de la suite en
  `.claude/settings.json` (tus claves y filas se mantienen). Si la suite cambió de sitio, reescribe
  la carpeta de sus scripts en `AGENTS.md` y retira las filas viejas. Borra la carpeta que deja una
  skill renombrada, salvo que la hayas editado. No toca nada más de `AGENTS.md`, ni `CLAUDE.md`,
  `opencode.json`, `knowledge/` o `dev_documents/`. También añade las cuatro plantillas de
  `dev_documents/` (Requirements, Functional_Design, Technical_Design, Tests) cuando faltan; los
  documentos rellenados nunca se sobrescriben, ni siquiera con `--actualizar`.
- **Carpeta compartida:** cuando existe `~/.code-quality-suite/shared` (la crea `install.sh`, ver
  abajo), cada carpeta de skill y cada fichero de agente es un **enlace** a ella en lugar de una
  copia.
  - Elementos: un enlace por carpeta `.agents/skills/<skill>`, uno por fichero
    `.claude/agents/<f>.md` y uno por fichero `.opencode/agents/<f>.md`. Nunca la carpeta entera,
    así que tus skills y agentes propios conviven con los de la suite.
  - Tipo de enlace: primero symlink; en Windows una carpeta recurre a una junction y un fichero
    (agente) a una copia. `QS_LINK_MODE=symlink|junction|copy` fuerza un tipo; si el tipo forzado
    falla, el elemento queda sin enlazar, sin recurrir a otro tipo.
  - Los ficheros enlazados son de solo lectura: editar uno cambia todos los repositorios que lo
    enlazan.
  - `.claude/skills/` es siempre una copia normal, hecha por `ai-sync.sh` desde `.agents/skills`,
    porque Claude Code solo lee esa carpeta.
- **Sobrescritura local (override):** un fichero o carpeta real donde se espera un enlace es tuyo.
  `git ia` nunca lo sobrescribe, ni siquiera con `--actualizar`. Para recuperar un elemento, borra
  tu versión y ejecuta `git ia`.
- **`--estado`:** imprime una línea por elemento: `<state> <path>`, con estado:
  - `link`: un symlink o una junction a la carpeta compartida (una junction también se muestra
    como `link`);
  - `copy`: una copia normal idéntica al elemento compartido (sin carpeta compartida en uso, o
    copia de respaldo);
  - `override`: un fichero o carpeta real que difiere del elemento compartido; nunca se toca;
  - `broken`: un enlace cuyo destino ya no existe (la carpeta se movió o se borró);
  - `missing`: un elemento de la carpeta compartida que el repositorio no tiene.
  Sin carpeta compartida en uso (`QS_SHARED=0`, o no creada) informa de que todos los ficheros son
  copias normales y solo lista los enlaces rotos.
- **`--actualizar`:** enlaza los elementos `missing` y `broken`, vuelve a enlazar los `copy` y
  reapunta los enlaces que apuntan a otra carpeta. Los enlaces y los override se quedan como están.
- **`--actualizar --reenlazar`:** además convierte un **override** de nuevo en enlace cuando es una
  copia antigua que nunca editaste: todos sus ficheros coinciden con una versión publicada en el
  historial compartido. Un override que no coincide con ninguna versión compartida se mantiene.
- **`QS_SHARED=0`:** cada elemento es una copia normal, como antes de la carpeta compartida.
  Defínela para un comando (`QS_SHARED=0 git ia`), o para que `install.sh` no cree la carpeta. No
  hay clave de configuración.
- **Úsalo cuando:** después de `git iniciar`/`git clonar` en una máquina con agentes, después de
  actualizar la suite (`git actualizar-suite` ejecuta `--actualizar` por sí mismo), cuando
  `--estado` muestra `broken` o `missing`, o cuando se han commiteado ficheros de agentes.
- **Who:** humano.

### git ayuda

- **Syntax:** `git ayuda [command]`
- **Qué hace:** imprime este manual, o la sección de un comando (`git ayuda limpiar-unmerged`).
- **Who:** cualquiera.

### git actualizar-suite

- **Syntax:** `git actualizar-suite [--status | --langs "java python" | --lazy | --yes]`
- **Copia fijada:** los repositorios pasan a la copia de la nueva versión en `$QS_HOME/suite/`; para
  el repositorio de la propia suite ejecuta en su lugar `install.sh --dev` (apunta al checkout).
- **Qué hace:** después de descomprimir una nueva versión de la suite: elimina todas las imágenes de
  la suite, construye la nueva base, reapunta todos los repositorios (hooks, alias, ficheros de IA),
  vuelve a ejecutar la configuración de la máquina y aplica la migración del fichero de reglas a
  cada repositorio registrado. El primer commit en cada repositorio reinstala sus herramientas.
  `--status` solo informa.
- **Who:** humano.

## 5. Branches

Ramas.

### git np

- **Syntax:** `git np <name> [--from <branch>]` (forma larga: `git nueva-padre`)
- **Qué hace:** una nueva rama **padre**. Desde `develop`: `<version>/ORIGINAL`, donde `<version>`
  es una versión semver o `patch` / `minor` / `major` (la siguiente al mayor tag, árbol de versión o
  `VERSION`), con un primer commit `chore(version): <version>` que escribe `VERSION`, los ficheros
  `pom.xml` y `package.json`. Desde `<F>/ORIGINAL`: `<F>/<name>/ORIGINAL` (una OT son letras y
  dígitos ASCII: `git np 188858` o `git np ABC123`). Los nombres reservados se rechazan con
  cualquier combinación de mayúsculas y minúsculas: `ORIGINAL`, `RELEASE`, `TESTING`. Deja activa
  la rama nueva.
- **Úsalo cuando:** empiezas una versión (desde `develop`), una OT o un grupo de tareas que tendrá
  varias ramas finales.
- **Who:** lead y systems-analyst (una versión: human only, solo una persona).

```bash
git checkout develop && git np patch      # 6.22.7/ORIGINAL
git np 188858                             # 6.22.7/188858/ORIGINAL
```

### git nr

- **Syntax:** `git nr <name> [--from <ORIGINAL>]` (forma larga: `git nueva-final`)
- **Qué hace:** una nueva rama **final** `<F>/<name>` desde el `ORIGINAL` actual (o `--from`).
- **Úsalo cuando:** empiezas una tarea. En un worktree de agente (el `ORIGINAL` está activo en otro
  sitio) pasa siempre `--from`.
- **Who:** lead y systems-analyst; los developers nunca (el lead crea su rama).

```bash
git nr login --from 6.22.7/188858/ORIGINAL
```

### git convertir-padre

- **Syntax:** `git convertir-padre [--yes]`
- **Qué hace:** la rama final actual `<F>/<x>` pasa a ser `<F>/<x>/ORIGINAL` (también en origin:
  borra y sube, tras confirmación).
- **Úsalo cuando:** una tarea resulta necesitar subtareas.
- **Who:** lead (pregunta a la persona); developer y qa nunca (qa informa de la necesidad de un
  bugfix).

### git estructura / git es

- **Syntax:** `git es [file] [-n] [--push] [--convertir]` (árbol por stdin)
- **Qué hace:** crea cada rama que falta de un árbol, cada una desde la punta de su padre; las
  ramas existentes solo se comprueban (`=`, con `N behind` cuando necesitan `git subir`); una
  versión nueva recibe su commit de versión. Valida todo antes de crear nada. `-n` solo muestra el
  plan.
- **Úsalo cuando:** planificas una OT con varias tareas a la vez, o copias una estructura.
- **Who:** `-n` cualquiera; crear: lead y systems-analyst (después del plan aprobado).

```bash
printf '6.22.7\n  188858\n    login\n    bank/\n      bugfix\n' | git es -n
```

### git nueva-version / git nv

- **Syntax:** `git nv <version> [--from <branch>] [--arbol-completo] [-n]`
- **Qué hace:** un nuevo árbol de versión junto a los demás, que arranca en cualquier rama, con su
  commit de versión; las ramas por debajo de esa rama se copian bajo la nueva versión (la misma
  ruta bajo la versión, con su trabajo conservado, fusionadas con su nuevo padre).
  `--arbol-completo` copia el árbol de origen entero.
- **Úsalo cuando:** necesitas una copia de pruebas o prerelease (`6.22.7-SNAPSHOT`,
  `6.22.7-rc.1`) que deba vivir separada del árbol principal.
- **Who:** lead y systems-analyst (una versión: human only, solo una persona).

### git promover

- **Syntax:** `git promover <ot> --version <v> [-n]` (alias `git promote`)
- **Qué hace:** mueve el árbol de una OT nightly `nightly/<ot>/...` a `<v>/<ot>/...`: cada rama se
  reaplica sobre `<v>/ORIGINAL` (las hijas sobre su padre ya movido, conservando mensajes y
  autores) y después UN push atómico crea los nombres nuevos y borra los antiguos (nunca un force
  push). Se rechaza, sin cambiar nada, cuando el árbol de trabajo tiene cambios, hay una rama del
  árbol activa, el destino ya existe, falta `<v>/ORIGINAL` o un commit entra en conflicto (rebásalo
  antes a mano dentro de nightly). `-n` solo muestra el plan.
- **Úsalo cuando:** un experimento de la línea nightly (`nightly/ORIGINAL`, ver GIT-WORKFLOW) debe
  llegar a `develop`: viaja a través de una versión como cualquier OT. `git release` /
  `git publicar` rechazan las ramas `nightly/...` y remiten aquí.
- **Who:** humano o lead.

### git arbol

- **Syntax:** `git arbol [prefix] [--limpiar [--yes]]`
- **Qué hace:** el árbol con padres (`+`), finales (`-`), commits pendientes de integrar, ramas por
  detrás de su padre, ramas apartadas (`~ unmerged/...`) y dónde estás. Con `flow: squash` lee las
  líneas `Refs:`/`Squashed:` igual que `git integra`: una rama integrada aparece como
  `= integrated as <sha>`; se marcan TESTING (con sus orígenes), la RELEASE de OT y la RELEASE de
  versión. `--limpiar` lista las ramas integradas y las borra en local y en origin tras preguntar
  (`--yes` omite la pregunta); conserva un ORIGINAL con hijas pendientes, cualquier RELEASE,
  TESTING y una rama activa en un worktree. Una rama se borra solo cuando todas sus copias (local y
  origin) están integradas (trailer de squash, o ancestro de su padre) en su padre del mismo lado;
  las copias divergentes y un squash aún sin subir (`git push origin <parent>`) se conservan y se
  informan. Las copias de origin van en un push atómico con lease; las locales se borran solo si
  ese push tuvo éxito. Las ramas especiales llevan una marca (`[docs]`, `[migration]`,
  `[refactor]`, `[format]`, `[tests]`, `[spike]`, `[attempt]`, `[review]`, `[quarantine]`,
  `[checkpoint]`, `[testing]`); una MIGRATION abierta genera un aviso
  (`MIGRATION open: nothing else can be created`).
- **Úsalo cuando:** antes de integrar o publicar; siempre que te pierdas.
- **Who:** cualquiera.

### Ramas especiales (6.0.0)

Nombres reservados (sin distinguir mayúsculas; con las mayúsculas exactas en su propio sitio):
`DOCS` y `MIGRATION` bajo la versión; `REFACTOR`, `FORMAT`, `TESTS` y `SPIKE` bajo un nodo;
`ATTEMPT-<n>` bajo una tarea; `REVIEW-<task>`, `QUARANTINE-<task>` y `CHECKPOINT-<task>` junto a
la tarea. `git np`, `git nr` y `git es` los rechazan e indican el comando de abajo; un tipo puesto
a `false` en `branches.special` libera su nombre. Mientras una versión tiene una MIGRATION abierta
(local o solo en origin) no se puede crear nada más en ella. Los comandos de abajo se describen a
medida que llegan.

### git migracion

- **Syntax:** `git migracion` (stub: aún no disponible; crea `<version>/MIGRATION`)
- **Who:** human only (solo una persona).

### git docs

- **Syntax:** `git docs` (stub: aún no disponible; crea `<version>/DOCS`)
- **Who:** human only (solo una persona).

### git refactor

- **Syntax:** `git refactor` (stub: aún no disponible; crea `<node>/REFACTOR`)
- **Who:** lead y systems-analyst.

### git tests

- **Syntax:** `git tests` (stub: aún no disponible; crea `<node>/TESTS`)
- **Who:** lead y qa.

### git formatear

- **Syntax:** `git formatear [paths]` (stub: aún no disponible; crea `<node>/FORMAT`)
- **Who:** human only (solo una persona).
- **Gate:** los commits y pushes de una rama FORMAT se juzgan sobre ficheros enteros
  (`QS_GATE_SCOPE=full`); las demás ramas juzgan solo las líneas cambiadas.

### git spike

- **Syntax:** `git spike` (stub: aún no disponible; crea `<node>/SPIKE`)
- **Who:** cualquiera.

### git intentos / git elegir

- **Syntax:** `git intentos <task> <N>`, `git elegir <task>` (stub: aún no disponibles)
- **Who:** lead; la persona confirma.

### git revision

- **Syntax:** `git revision <task>` (stub: aún no disponible; crea `<node>/REVIEW-<task>`)
- **Who:** reviewer, autor.

### git cuarentena / git aceptar

- **Syntax:** `git cuarentena <task>`, `git aceptar <c...> --a <branch>` (stub: aún no disponibles)
- **Who:** external-worker; lead o humano.

### git checkpoint

- **Syntax:** `git checkpoint "<msg>"` (stub: aún no disponible; puntos de guardado locales)
- **Who:** cualquier agente.

## 6. Sync and integrate

Sincronizar e integrar.

### git subir

- **Syntax:** `git subir`
- **Qué hace:** rama final: rebase sobre su `ORIGINAL` y push `--force-with-lease`. `ORIGINAL`:
  hace merge de su remoto y de su padre cuando va por detrás, y push. Nunca rebasa una rama
  compartida. En un `<v>/RELEASE`: rebase sobre `develop` y push `--force-with-lease`. Se rechaza en
  una rama TESTING.
- **Úsalo cuando:** antes de integrar, después de que otra persona integre en tu padre, o cuando un
  push dice `behind its parent`. Úsalo en lugar de `git pull` después de un rebase.
- **Who:** cualquiera (en su propia rama).

### git integra

- **Syntax:** `git integra [-m "<subject>" [-m "<body>"]] [--force] [--keep] [--yes]`
- **Qué hace:** (flujo squash) rama final -> su `ORIGINAL`: se rebasa sobre él y después **un solo
  commit squash**; la rama se borra entonces en local y en origin, por defecto y sin preguntar, en
  un push atómico del `ORIGINAL` y del borrado (`--keep` la conserva).
  `<F>/ORIGINAL` -> su `ORIGINAL` padre cuando todas sus hijas ya están dentro (`--force` omite esa
  comprobación): se rebasa sobre el padre y después se le hace squash. Se rechaza para el
  `ORIGINAL` de una OT y para un `<v>/ORIGINAL`: usa `git release`. Se rechaza para un
  `<F>/ORIGINAL` activo en otro worktree.
  El mensaje se genera (asunto, cuerpo, `Commits:`, `Files:`, `Norms:`, `Refs:`, `Squashed:`); el
  asunto pasa a ser una línea de `CHANGELOG.md`, así que escríbelo para quien lo lea. Los agentes
  pasan `-m`.
  (flujo merge: el comportamiento de 4.x, merge `--no-ff`.)
  Se rechaza antes de cambiar nada cuando `branches.flow` difiere del historial del destino, o
  cuando un worktree enlazado no tiene fichero de reglas o tiene uno generado; pre-push rechaza los
  commits de merge que integran una hija en un `ORIGINAL` con `flow: squash`. Cada rechazo imprime
  cómo recuperarse.
- **Aviso:** ejecútalo solo desde el checkout principal, donde está el `.quality-rules.json` real
  (un worktree puede usar el `flow: merge` por defecto y crear un commit de merge). Comprueba antes
  `"flow":` y, antes de hacer push, `git log -1 --format=%P <ORIGINAL>` (un solo padre).
- **Úsalo cuando:** una tarea (o una OT entera) está terminada, revisada y pasa el gate.
- **Who:** lead y systems-analyst, con el OK de la persona (en un `ORIGINAL`). Una versión no se
  integra en `develop` con este comando: usa los comandos de release.

```bash
git checkout 6.22.7/188858/login && git integra -m "feat(login): add certificate login"
```

### git amend

- **Syntax:** `git amend [--no-edit] [-m "<subject>"]`
- **Qué hace:** `git commit --amend` con `QS_AMEND=1`, para que los hooks sepan que es un amend. El
  bloque `Files:` del commit modificado se recalcula contra `HEAD^`. Después, el hook `post-commit`
  avisa si el bloque no coincide con los ficheros del commit; nunca reescribe nada.
- **Úsalo cuando:** cambias el último commit. Corrige un aviso con `git amend --no-edit`.
- **Who:** cualquiera.

### git testing

- **Syntax:**
  - `git testing crear <branch...> [--nivel <F>] [--recrear [--force]]`
  - `git testing estado [<F>]`
  - `git testing repartir [<F>] [--map <commit>=<branch>]... [--on-applied skip|apply]`
- **Qué hace:** TESTING es una rama desechable `<F>/TESTING`, una por nivel, que prueba varias
  ramas juntas. `crear` la arranca en `<F>/ORIGINAL` y fusiona cada origen (cualquier rama, en el
  orden dado); después hace el commit marcador `chore(testing): create` con `Sources:` y
  `Testing-Create:`. El nivel es el de la rama actual salvo que se indique `--nivel`. Un conflicto
  aborta y no cambia nada. `--recrear` la vuelve a crear desde los orígenes actuales; se rechaza
  mientras haya commits sin repartir, salvo con `--force`. `estado` lista los orígenes (y cuántos
  commits nuevos tiene cada uno desde la creación) y los commits hechos en TESTING, cada uno
  marcado `applied in <branch>` cuando su cambio ya está en un origen. `repartir` mueve cada commit
  de TESTING, del más antiguo al más reciente, a la rama que elijas en un menú numerado (primero
  los orígenes; `o` otra rama existente; `s` saltar; `q` salir), con `cherry-pick -x` en un
  worktree temporal. Antes de aplicarlo comprueba si el cambio ya está en el destino (por defecto
  se salta). Con `--map` no hay preguntas: los commits sin asignar se saltan. No se sube nada.
- **Protecciones.** TESTING nunca se fusiona, rebasa ni integra: `git merge` hacia o desde ella,
  `git rebase` de ella o sobre ella, `git integra` y `git subir` en ella, y los pushes de sus
  commits a una referencia `ORIGINAL` o `RELEASE` se rechazan con "TESTING is a sandbox: it cannot
  be merged, rebased or integrated. Move its new commits to their source branches with `git testing
  repartir`." Subirla a su propio nombre está permitido. La hoja reservada es `TESTING` solo con el
  flujo squash; con `flow = merge` el comando se niega a ejecutarse.
- **Úsalo cuando:** quieres compilar o probar varias ramas juntas sin fusionarlas.
- **Who:** lead y systems-analyst (crear); cualquiera trabaja en un sandbox TESTING.

```bash
git testing crear 6.22.7/188858/login 6.22.7/188858/menu
git testing repartir --map 3f2a1c9=6.22.7/188858/login
```

## 7. Releases (publicación de versiones)

### git limpiar-unmerged

- **Syntax:** `git limpiar-unmerged [-n] [--yes]`
- **Qué hace:** lista las ramas archivadas (`unmerged/...`, `unmerged-<stamp>/...`, locales o solo
  en origin) con un estado. `integrated`: un merge simulado con `develop` no cambia nada salvo
  ficheros de release (`VERSION`, `CHANGELOG.md`, `CITATION.cff`, la insignia del README, las líneas
  de versión de pom/package.json), así que los squash cuentan; o un squash publicado
  apunta el sha de la punta (`Commits:`, `Squashed:`, `Squashes:`), aunque el merge tenga conflicto;
  el asunto solo no vale. `superseded by <ref>`: se demuestra
  que es ancestro de una rama archivada integrada o de un tag de release, o que tiene el mismo
  contenido. `pending`: cualquier otra cosa (lista sus cambios `M <file>`, un conflicto o la falta
  de merge base); nunca se borra. Borra las integradas y las superadas en origin (un push atómico
  con leases) y en local, imprimiendo `deleted <branch> (was <sha>)`; `git branch <branch> <sha>`
  restaura una. Una rama activa en un worktree conserva su copia local.
- **Úsalo cuando:** después de `git release` / `git publicar`, para ordenar el archivo.
- **Who:** lead. `-n` previsualiza sin hacer fetch ni cambiar nada; `--yes` omite la pregunta.

### git changelog

- **Syntax:** `git changelog [tag] [--version <v>] [-o <file>]`
- **Qué hace:** previsualiza, no cambia nada. En una rama de OT previsualiza la release de la OT; en
  una rama de versión, en `develop` o con `--version`, la release de versión. Muestra lo que aportó
  cada rama, la entrada de `CHANGELOG.md` (Common Changelog), el consejo de semver (un `feat`
  necesita MINOR, un cambio incompatible MAJOR), la comprobación recursiva del árbol y el plan.
- **Úsalo cuando:** antes de `git release`, y en cualquier momento para ver cómo va una versión.
- **Who:** cualquiera.

### git release

- **Syntax:** `git release [tag] [--version <v>] [--ot <v>/<ot>] [--yes] [--no-push]`
  y `git release --reset --version <v> [--yes]`
- **Qué hace:**
  - **Dentro de `<v>/<ot>/...` (o con `--ot`): la release de la OT.** Comprueba que todas las ramas
    de la OT estén integradas (las demás se apartan como `unmerged/<name>`); lista las finales cuyo
    contenido ya está en el ORIGINAL como seguras de borrar (incluida una final conservada con una
    copia obsoleta en origin) y las borra con el árbol. Crea `<v>/<ot>/RELEASE` en la punta del
    ORIGINAL de la OT con un commit `docs(changelog)` (una línea por cambio, `(<hash>; <ot>)`),
    escribe la referencia oculta `refs/ot/<v>/<ot>` (`branches.ot_ref`, sin tag) en la punta del
    ORIGINAL de la OT, sube RELEASE y la referencia, y borra el subárbol de la OT. Reanudable.
  - **En `<v>/ORIGINAL`, en `develop` o con `--version <v>`: la release de versión.** Se rechaza,
    listándolas, mientras haya OT sin RELEASE o con otras ramas. En caso contrario `<v>/RELEASE` =
    `<v>/ORIGINAL` + cada RELEASE de OT aplicada con squash como un commit, de la más antigua a la
    más reciente, y después los commits de la versión, `CHANGELOG.md` (la unión de las secciones de
    las OT) y la insignia del README. Se crea en local un tag anotado. Un solo push; las RELEASE de
    OT y `<v>/ORIGINAL` se borran. Un conflicto detiene el proceso con los pasos: `git commit`, y
    después `git release` continúa con la siguiente OT.
  - `--reset --version <v>`: olvida el estado de reanudación de una release de versión abandonada.
    Se rechaza mientras exista `<v>/RELEASE`.
- **Úsalo cuando:** todas las ramas de la OT están integradas (release de OT), o todas las RELEASE
  de OT están hechas (release de versión).
- **Who:** human only (solo una persona). Revisa `CHANGELOG.md` en `<v>/RELEASE` antes de
  `git publicar` (edítalo y haz commit allí).

### git release --reset

- **Syntax:** `git release --reset --version <v> [--yes]`
- **Qué hace:** olvida el estado de reanudación de una release de versión abandonada:
  `qs.release.<v>.plan`, `.ots`, `.current` y `.tag` (solo configuración de git). Pregunta antes;
  `--yes` omite la pregunta. Se rechaza, sin cambiar nada, mientras exista `<version>/RELEASE` (es
  la release en curso o preparada, y `git publicar` necesita el nombre de tag que guarda) o haya un
  rebase detenido. El tag local no se borra (eso lo hace `git tag -d <tag>`). Dice
  "nothing to reset" cuando no queda ningún estado.
- **Úsalo cuando:** una release cancelada no debe reanudarse: borra primero `<version>/RELEASE` a
  mano y después haz el reset. Normalmente no hace falta: el siguiente `git release` limpia por sí
  mismo un estado obsoleto.
- **Who:** human only (solo una persona).

### git publicar

- **Syntax:** `git publicar [tag] [--version <v>] [--yes] [--no-push]`
  y `git publicar --reset --version <v> [--yes]`; con `branches.delivery = pr`:
  `git publicar --version <v> --completar [tag]` y `git publicar --main [tag] [--completar]`
  (cualquier otra combinación de esas opciones se rechaza mostrando el uso)
- **Qué hace:** `<version>/RELEASE` se rebasa sobre `develop` (si `develop` avanzó) y aterriza en
  ella como **un solo commit** `chore(release): <tag>`, con `Commits:`, `Files:`, `Refs:` y
  `Squashed:` (y `Squashes:` para una versión combinada). El tag se anota con su entrada de
  `CHANGELOG.md` y se mueve al commit nuevo cuando hace falta. Las etiquetas de release que
  `develop` no alcanza (versiones combinadas) se enlazan con un commit más, sin cambios de ficheros,
  encima del de release; el plan las lista. Un push atómico de `develop` y el
  tag; RELEASE se borra. Con dos o más ramas `RELEASE` es obligatorio `--version`: una release cada
  vez. Los conflictos en líneas propias de la release (versión, insignia del README, entradas del
  CHANGELOG) se resuelven solos; cualquier otro conflicto detiene el proceso con los pasos, y
  ejecutarlo de nuevo tras `git rebase --continue` lo reanuda.
  `--reset --version <v>` olvida el estado de publicación guardado durante el rebase; se rechaza
  mientras haya un rebase detenido.
- **Entrega (delivery):** `branches.delivery` decide cómo llega la release a `develop`: `push`, `pr`
  o `auto` (por defecto; `QS_BR_DELIVERY` lo sobrescribe). `auto` es `pr` cuando el remoto tiene un
  proveedor de forja y `gh` tiene sesión iniciada; si no, `push`, y lo dice una vez. Con `push` el
  comando anterior es el paso completo. Con `pr`, el paso 1 no toca `develop`: crea el commit de
  release en `<v>/RELEASE` (un commit de un solo padre con el árbol de RELEASE), crea el tag en
  local (anotado, sin subir), sube `<v>/RELEASE` con lease, abre el pull request
  `<v>/RELEASE` -> `develop`, guarda su número y URL en `qs.publish.<v>.pr` e imprime el siguiente
  comando: `git publicar --version <v> --completar`. Un servidor que rechaza el push directo
  (GH013, rama protegida) imprime la sugerencia de usar `pr`.
- **Úsalo cuando:** la release ya se ha revisado.
- **Who:** human only (solo una persona).

### git publicar --version <v> --completar

- **Syntax:** `git publicar --version <v> --completar`
- **Qué hace:** completa una versión publicada con `delivery pr`, una vez fusionado su pull request
  o con sus checks en verde. Se rechaza, sin cambiar nada, cuando el pull request está cerrado, su
  head no es la punta de la release, o sus checks están pendientes o en rojo. Después aterriza la
  versión: (a) un push fast-forward de la punta de la release y del tag a `develop`; (b) cuando el
  proveedor hizo squash del pull request, verifica que el commit de merge tiene el árbol de
  `<v>/RELEASE` y mueve el tag a ese commit de merge; (c) cuando el pull request ya está fusionado,
  solo limpia. Al final enlaza las etiquetas sueltas. Cualquier fallo conserva `<v>/RELEASE`, el
  tag y el estado `qs.publish.<v>.*` e indica qué volver a ejecutar. Necesita `origin`.
- **Úsalo cuando:** el pull request de `git publicar --version <v>` se ha fusionado en el proveedor
  (con squash está bien), o sus checks están en verde y está a punto de fusionarse.
- **Who:** human only (solo una persona).

### git publicar --main [<tag>] [--completar]

- **Syntax:** `git publicar --main [<tag>] [--completar]`
- **Qué hace:** mueve `main` (`branches.main`, por defecto `main`) a un commit de `develop` con tag
  de release. Sin `<tag>` toma el tag de versión más reciente de la línea de `develop`. El tag
  debe estar en el historial de primer padre de `develop`; si no, no cambia nada. Con `push` hace
  fast-forward de `main` a ese commit con lease. Con `pr` abre el pull request `develop` -> `main`,
  y solo cuando la punta de `develop` es ese commit etiquetado (o un enlace encima). `--completar`
  solo aterriza el fast-forward y rechaza cualquier otra cosa; úsalo después de que el pull request
  esté fusionado o en verde.
- **Úsalo cuando:** una versión está publicada en `develop` y `main` debe seguirla.
- **Who:** human only (solo una persona).

### git combinar

- **Syntax:** `git combinar [--incluir <v1,v2...>] [--contenida <v1,v2...>] [--version <v>] [--yes]`
- **Qué hace:** pregunta sí/no por cada `<v>/RELEASE` y la versión del resultado. Una `RELEASE` sin
  `develop` recibe un merge temporal de `develop` (no se mueve ninguna rama; los conflictos en
  ficheros de release se resuelven a favor de `develop`; cualquier otro conflicto detiene el proceso
  con "nothing was changed"). El resultado arranca en `develop` y recibe un squash
  `chore(combine): <v> changes` por RELEASE solo con sus propios cambios, y después los commits de
  la versión, `CHANGELOG.md` (la **unión** de las secciones combinadas, cada commit una vez) y la
  insignia del README. Una RELEASE que otra elegida posterior ya contiene (ancestro, sus commits
  listados en el historial posterior, o los mismos cambios) no se vuelve a aplicar con squash;
  `--contenida` indica, a mano, las versiones cuyo contenido incorporó una posterior con su propia
  resolución de conflictos. Las ramas unidas se conservan como `unmerged/<v>/RELEASE` (local y
  origin). El plan lista cada renombrado antes de la confirmación (`--yes` la responde). Todo o
  nada: los commits se hacen en un worktree temporal, las ramas locales se mueven en una
  transacción y después un solo `git push --atomic` a origin. Después
  `git publicar --version <v>` aterriza el resultado como un commit.
- **Úsalo cuando:** varias versiones preparadas deben llegar a `develop` como una sola.
- **Who:** human only (solo una persona).

## 8. Ramas archivadas, calidad y ficheros del repositorio

### git limpiar-unmerged

- **Syntax:** `git limpiar-unmerged [-n] [--yes]`
- **Qué hace:** lista cada rama bajo `unmerged/` y `unmerged-<date>/` (local, y en origin tras
  `git fetch --prune`) como **integrated** (sus cambios están en `develop`: un merge simulado solo
  difiere en ficheros de release, o un squash en `develop` apunta el sha de la punta), **superseded by <ref>** (ancestro de una rama archivada integrada
  o de un tag de release, o con el mismo contenido) o **pending** (cualquier otra cosa). Borra solo
  las integradas y las superadas: en local con `git branch -D`, en origin con un push atómico con
  leases. Cada borrado imprime `deleted <branch> (was <sha>)`, así que `git branch <branch> <sha>`
  la restaura. `-n` muestra los estados y el plan y no cambia nada. Una rama activa en un worktree
  conserva su copia local (con una nota).
- **Úsalo cuando:** después de las releases, para ordenar el archivo. Ejecuta primero `-n`; el
  borrado local lo decide el lead, el borrado en origin la persona.
- **Who:** lead (local); humano (origin).

### git encoding

- **Syntax:** `git encoding [--fix] [file...]`
- **Qué hace:** comprueba que los ficheros cambiados (en stage, modificados, nuevos) son UTF-8 y no
  tienen texto dañado por un guardado con la codificación equivocada; `--fix` los repara (bytes
  Windows-1252, acentos doblemente codificados y acentos perdidos, que recupera de la versión
  anterior cuando quedaron como `?` o `�`). <!-- qs-allow-mojibake -->
- **Úsalo cuando:** un commit se detiene con `ENCODING`, o después de editar con una herramienta de
  la que no te fías.
- **Who:** cualquiera. Revisa `git diff` después de `--fix`.

### git repo-files

- **Syntax:** `git repo-files [-n] [--force NAME...]`
- **Qué hace:** crea los ficheros estándar que faltan (README, CHANGELOG, VERSION, CONTRIBUTING ...
  DEVELOPMENT) a partir del historial de git y de `pom.xml`; nunca sobrescribe; `--force NAME`
  regenera uno.
- **Úsalo cuando:** un repositorio no los tiene; para refrescar `CONTRIBUTORS.md` o `API.md`.
- **Who:** `-n` cualquiera; escribir: lead.

### git configurar-github

- **Syntax:** `git configurar-github [--diff | --apply [--prune]] [--repo owner/repo] [--config file]`
- **Qué hace:** aplica los ajustes del repositorio de GitHub guardados como código en el fichero de
  ajustes (por defecto: `.github/repo-settings.json` de la suite; `--config` elige otro). `--diff`
  (por defecto) imprime las diferencias con el repositorio real y no cambia nada (solo llamadas
  GET). `--apply` envía solo los ajustes que difieren: el repositorio, los permisos de actions y
  los rulesets, emparejados por nombre (POST para crear, PUT para actualizar), de modo que una
  segunda ejecución no envía nada. `--prune`, con `--apply`, borra además los rulesets que no están
  en el fichero. `--repo` toma por defecto el remoto de GitHub `origin`. Las credenciales salen solo
  de `gh auth login`; el comando se niega cuando `GH_TOKEN` o `GITHUB_TOKEN` contiene un valor que
  aparece en un fichero versionado. Salida: 0 hecho, 1 rechazado o fallido, 2 uso incorrecto.
- **Úsalo cuando:** una vez para configurar un repositorio de GitHub, y después de cambiar su
  fichero de ajustes.
- **Who:** human only (solo una persona). Los agentes tienen denegado este comando.

### git bug-conocido

- **Syntax:** `git bug-conocido [-n] "<where>" "<symptom>"`
- **Regla:** un bug encontrado en una versión publicada se documenta **primero** en
  `KNOWN_BUGS.md`, y esa fila llega a todas las ramas abiertas (develop, cada `ORIGINAL`, cada
  final) **antes** de los commits del arreglo; el arreglo después actualiza o elimina la fila.
- **Qué hace:** en la rama actual (árbol limpio) commitea un fichero: la fila nueva en
  `KNOWN_BUGS.md` (`docs(bugs): <where>`, trailer `Known-bug: <date> <where>`); después copia ese
  commit (como `cherry-pick -x`, con plumbing: no se activa ninguna rama) a todas las demás ramas
  del alcance y sube cada una con un push normal. Una rama activa en otro árbol de trabajo, con
  commits divergentes o sin subir, o con un conflicto se salta y se informa (nunca se fuerza).
  Imprime una línea por rama (ok / conflict / skipped) y el `git subir` que aún necesita cada
  final. `-n` solo muestra el plan. `main` y `RELEASE`, las ramas archivadas, TESTING y las
  especiales quedan fuera del alcance.
- **Úsalo cuando:** es el primer paso del arreglo de un bug encontrado en una versión publicada.
- **Who:** lead.

## 9. Git normal que está bien, y lo que no hay que hacer nunca

- Bien: `git status`, `git diff`, `git log`, `git add`, `git commit`, `git switch`,
  `git stash`, `git push` de tu propia rama.
- Nunca: `git push --force` en un `ORIGINAL`, `develop` o `main` (`git subir` usa
  `--force-with-lease` solo en ramas finales y en `<v>/RELEASE`); `git merge` en una rama final;
  `git rebase` de un `ORIGINAL` a mano (lo hace `git integra`, solo con el flujo squash); una rama
  llamada solo `<version>`; una rama con un segmento `original` o `release` en cualquier combinación
  de mayúsculas, o `testing` con el flujo squash; fusionar una rama TESTING; editar a mano
  `VERSION`, la versión de `pom.xml` o la insignia del README (los escriben los comandos);
  `--no-verify` para saltarse el gate.

Detalles: [GIT-WORKFLOW.md](GIT-WORKFLOW.md) (modelo, versiones, releases),
[QUALITY-RULES.md](QUALITY-RULES.md) (reglas, codificación), [REPO-FILES.md](REPO-FILES.md).
