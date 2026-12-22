# Flujo de git: modelo de ramas y comandos

Flujo del lado del cliente, apoyado en la puerta de calidad: ramas jerárquicas con el nombre de la
versión y de la orden de trabajo (OT), ramas finales rebasadas sobre su padre, cada nivel
aplastado (squash) en el nivel superior, y dos publicaciones revisadas: una por OT
(`<v>/<ot>/RELEASE`) y una por versión (`<v>/RELEASE`), que se publican en `develop` como UN
solo commit. La publicación escribe `CHANGELOG.md`, la insignia de versión del README y la
versión en `VERSION` / `pom.xml`.
Todo son alias simples de git. La aplicación es del lado del cliente (hooks) y, desde la 8.0.0,
también en el servidor (comprobaciones de flujo de CI, ver
[Control en el servidor y entrega](#control-en-el-servidor-y-entrega));
`examples/ci/azure-pipelines-quality.yml` repite la comprobación de nombres en el servidor.

La versión 5.0.0 cambió el flujo de integración y de publicación (`branches.flow = squash`). El flujo
4.x (`merge`) sigue funcionando para los árboles iniciados con 4.x: ver [Migración desde 4.x](#migración-desde-4x).

## Modelo de ramas

```text
develop
├─ 6.22.6/ORIGINAL                         versión (siempre es un padre; Semantic Versioning)
│  └─ 6.22.6/188858/ORIGINAL               OT 188858
│     └─ 6.22.6/188858/RF001/ORIGINAL      requisito RF001
│        ├─ 6.22.6/188858/RF001/login      rama final
│        └─ 6.22.6/188858/RF001/bank/ORIGINAL
│           ├─ 6.22.6/188858/RF001/bank/bugfix
│           └─ 6.22.6/188858/RF001/bank/payments
└─ 6.22.6-SNAPSHOT/ORIGINAL                otro árbol de versión junto a él (git nueva-version)
   └─ 6.22.6-SNAPSHOT/188858/ORIGINAL ...
```

- Segmentos: `<version>/<ot>/<detalle>/...`, separados por `/`. Una rama nunca es solo
  `<version>`.
- **La versión es una versión de [Semantic Versioning](https://semver.org)** sin la `v`:
  `6.22.6`, `7.0.0`, `6.22.6-SNAPSHOT`, `6.22.6-rc.1`. `6.22` o `6.22.6.1` se rechazan. Una
  corrección después de `6.22.6` es `6.22.7`; una preversión suya es `6.22.7-rc.1` (se ordena antes de `6.22.7`).
- **Las ramas padre terminan en `ORIGINAL`.** por qué: git guarda las referencias como ficheros y
  carpetas, así que una rama no puede tener el mismo nombre que una carpeta de ramas (`6.22.6/188858` y
  `6.22.6/188858/login` no pueden coexistir: `cannot lock ref ... exists`). El padre vive
  dentro de su propia carpeta como `ORIGINAL`.
- **Hojas reservadas** (`ORIGINAL`, `RELEASE` y `TESTING` con `flow = squash`) se rechazan como
  segmentos normales, sin distinguir mayúsculas. por qué: en Windows las referencias son ficheros
  que no distinguen mayúsculas, así que una carpeta `release/` y una rama `RELEASE` no pueden coexistir.
- Cualquier otra rama es **final** (sin hijos). Para convertirla en padre usa
  `git convertir-padre`.
- Los **hermanos** comparten carpeta (`bank/ORIGINAL`, `bank/bugfix`, `bank/payments`). El
  **padre** de `<F>/<x>` es `<F>/ORIGINAL`; el padre de `<F>/ORIGINAL` es el
  `ORIGINAL` de un nivel superior, y `develop` en la cima. Se deduce del nombre, así que es el
  mismo para todos y no necesita metadatos guardados.
- Pueden convivir varios árboles de versión (`6.22.6`, `6.22.6-SNAPSHOT`, `6.22.7`). Cada
  uno llega a `develop` por su propia rama `RELEASE`, uno a uno, o varios se unen antes
  con `git combinar`.

## Reglas

| Rama | Recibe los cambios del padre por | Sube por |
| --- | --- | --- |
| final (`.../bugfix`) | **rebase** sobre su `ORIGINAL` (`git subir`) | `git integra`: rebase y después **squash** en su `ORIGINAL` (un commit) |
| padre (`.../ORIGINAL`) bajo una OT | **merge** de su padre (`git subir`); nunca se rebasa a mano: otros construyen sobre ella | `git integra`, cuando todos sus hijos están dentro: rebase sobre el `ORIGINAL` padre y después squash en él |
| `ORIGINAL` de OT (`<v>/<ot>/ORIGINAL`) | merge de `<v>/ORIGINAL` | `git release` -> `<v>/<ot>/RELEASE` (publicación de OT) |
| `<v>/ORIGINAL` | merge de `develop` | `git release` -> `<v>/RELEASE` (publicación de versión, cuando cada OT está publicada) |
| `<v>/RELEASE` | `git subir` la rebasa sobre `develop` | `git publicar`: UN commit en `develop` |

`git integra` rechaza un `ORIGINAL` de OT y un `<v>/ORIGINAL`: esos suben solo mediante
`git release`.

## Comandos (alias de git)

El manual completo, con sintaxis, cuándo usar cada comando y quién lo ejecuta:
[GIT-COMMANDS.md](GIT-COMMANDS.md) (`git ayuda`, y la skill `git-commands` de los agentes).

| Comando | Hace |
| --- | --- |
| `git np <name>` (`git nueva-padre`) | nueva rama padre: desde `develop` -> `<version>/ORIGINAL` con su commit de versión (abajo); desde `<F>/ORIGINAL` -> `<F>/<name>/ORIGINAL` |
| `git np patch` / `minor` / `major` | desde `develop`: la versión siguiente a la etiqueta más alta, al árbol de versión o a `VERSION` (`6.22.6` -> `6.22.7` / `6.23.0` / `7.0.0`) |
| `git nr <name>` (`git nueva-final`) | nueva rama final: desde `<F>/ORIGINAL` -> `<F>/<name>`. `--from <F>/ORIGINAL` (también para `np`) funciona desde cualquier rama, por ejemplo el worktree de un agente |
| `git nueva-version <v> [--from <branch>]` (`git nv`) | un árbol de versión nuevo desde cualquier rama, junto a los demás (abajo) |
| `git convertir-padre` | `<F>/<x>` -> `<F>/<x>/ORIGINAL` (renombrado local; una rama publicada se renombra en origin con un único push atómico bajo un lease sobre su punta anterior) |
| `git subir` | final: rebase sobre su `ORIGINAL`, push `--force-with-lease`. Padre: merge de su remoto y de su padre si va por detrás, y push. `<v>/RELEASE`: rebase sobre `develop`, push `--force-with-lease` |
| `git integra` | aplasta (squash) la rama actual en su padre (reglas de arriba), con un mensaje de Conventional Commits generado; `-m "<subject>" [-m "<body>"]` omite el editor |
| `git arbol [prefix] [--limpiar [--yes]]` | el árbol con los padres (`+`), las finales (`-`), los commits pendientes y la rama actual; `--limpiar` (flujo squash) borra las ramas integradas, en local y en origin, solo cuando cada copia está integrada en su padre por el mismo lado (un push atómico con lease; las ramas divergentes o con squash sin subir se conservan e informan) |
| `git estructura [file]` (`git es`) | lee un árbol completo de la entrada estándar (o de ficheros) y crea cada rama que falte desde su padre; las ramas existentes solo se comprueban (abajo) |
| `git changelog [tag]` | vista previa de la publicación que ejecutaría `git release` (OT o versión): la entrada y el plan; no cambia nada |
| `git release [tag]` | publicación de OT (dentro de `<v>/<ot>/...`) o de versión (en `<v>/ORIGINAL`, `develop` o con `--version <v>`) |
| `git publicar [tag]` | `<version>/RELEASE` rebasada sobre `develop`, UN commit en `develop`, etiquetada, subida y borrada |
| `git combinar` | varios `<v>/RELEASE` unidas en una (abajo) |
| `git testing crear / estado / repartir` | el sandbox TESTING: probar varias ramas juntas, y después devolver los commits (abajo) |
| `git limpiar-unmerged [-n] [--yes]` | borra las ramas archivadas `unmerged/...` que ya están en `develop` (abajo) |
| `git amend` | `git commit --amend` que mantiene bien el bloque `Files:` (abajo) |
| `git encoding [--fix] [file...]` | comprobación de codificación de los ficheros cambiados (UTF-8, texto dañado por un guardado con otra codificación); `--fix` lo repara |
| `git repo-files [NAME...]` | los ficheros estándar del repositorio que faltan ([REPO-FILES.md](REPO-FILES.md)) |

Opciones: `--yes` omite las confirmaciones, `--force` integra un padre con hijos pendientes.

## Ejemplo

```bash
git checkout develop
git np patch             # 6.22.6/ORIGINAL (6.22.5 fue la última); VERSION y pom.xml dicen 6.22.6
git np 188858            # 6.22.6/188858/ORIGINAL
git np RF001             # 6.22.6/188858/RF001/ORIGINAL
git nr login             # 6.22.6/188858/RF001/login         ... commits ...
git subir                # rebase sobre RF001/ORIGINAL + push
git integra -m "feat(login): add certificate login"
                         # login -> RF001/ORIGINAL: un commit squash; login se borra
# una rama final que necesita hijos:
git checkout 6.22.6/188858/RF001/bank
git convertir-padre      # -> 6.22.6/188858/RF001/bank/ORIGINAL
git nr bugfix && git nr payments ...
# hacia arriba en el árbol, cuando están los hijos (cada uno es un commit squash):
git integra              # bank/ORIGINAL -> RF001/ORIGINAL
git integra              # RF001/ORIGINAL -> 188858/ORIGINAL
# la OT se cierra con su publicación de OT, desde cualquier rama de la OT:
git checkout 6.22.6/188858/ORIGINAL
git changelog            # vista previa de la publicación de la OT
git release              # 6.22.6/188858/RELEASE + etiqueta ot/6.22.6/188858
# cuando todas las OT de la versión están publicadas:
git checkout 6.22.6/ORIGINAL
git changelog            # vista previa de la publicación de la versión
git release              # 6.22.6/RELEASE + CHANGELOG.md + insignia del README + etiqueta local 6.22.6
git publicar             # RELEASE rebasada sobre develop, un commit, etiqueta, push
```

## La versión: `VERSION`, `pom.xml`, `package.json`

Cuando se crea un árbol de versión (`git np <version>` o `git np patch` desde `develop`,
`git estructura`, `git nueva-version`), su `ORIGINAL` recibe un primer commit,
`chore(version): <version>`, que escribe la versión en:

- `VERSION` (una línea; `branches.version_file`),
- cada `pom.xml` que comparte la versión del proyecto raíz: el `<version>` raíz, los elementos
  `<version>` de los módulos y el `<parent><version>` de los módulos del repositorio (un módulo con su
  propia versión, un padre externo como Spring Boot o una propiedad `${revision}` no se tocan;
  `${revision}` en las `<properties>` raíz sí se actualiza),
- el `"version"` de primer nivel de `package.json`.

El commit se hace sin extraer nada, así que cada rama creada después empieza con la versión
escrita. `branches.pom_version` decide qué pasa con `pom.xml`:

| Valor | Al crear el árbol | En `git release` |
| --- | --- | --- |
| `update` (por defecto) | `<version>6.22.6</version>` | sigue `6.22.6` |
| `snapshot` | `<version>6.22.6-SNAPSHOT</version>` | pasa a `6.22.6` |
| `check` | sin tocar; la puerta informa de la discrepancia con el comando para corregirla | sin tocar |
| `off` | sin tocar, sin comprobar | sin tocar |

Equivalente manual: `mvn versions:set -DnewVersion=6.22.6 -DgenerateBackupPoms=false`.

**Fusiones.** Cada árbol escribe su versión en las mismas líneas, así que traer `develop` a un
árbol tras otra publicación chocaría en ellas en cada `git subir`. Un controlador de fusión instalado
por la suite (`.git/info/attributes`: `/VERSION`, `pom.xml`, `package.json` -> `qs-version`) conserva
la versión propia de la rama (en `develop`, la versión que se publica en él) y fusiona
normalmente cualquier otro cambio del fichero (una dependencia nueva en `pom.xml`).

**Comprobaciones.** La puerta bloquea un commit cuando `VERSION` no es semver, no coincide con la
versión de la rama (`6.22.6/...` debe decir `6.22.6`), es más antiguo que la última publicación de
`CHANGELOG.md`, o `pom.xml` dice otra cosa (salvo `<version>-SNAPSHOT`).

## Una estructura completa de una vez: `git estructura`

Describe las ramas que quieres, una por línea, y envíalas por tubería. La sangría significa "hijo de la
línea de arriba"; las rutas con `/` también funcionan, y ambas formas pueden mezclarse:

```bash
git es <<'END'
6.22.6
  188858
    RF001
      login
      bank
        bugfix
        payments
END
# lo mismo como rutas:  printf '6.22.6/188858/RF001/login\n6.22.6/188858/RF001/bank/bugfix\n' | git es
```

- Un nodo con hijos (o escrito con una `/` final o `/ORIGINAL`) se convierte en padre
  (`<node>/ORIGINAL`); una versión es siempre un padre; cualquier otro nodo es una rama final. Los
  ancestros que falten también se crean. Una versión nueva recibe su commit de versión.
- Las ramas existentes nunca se recrean: se listan como `=`, con `N behind <parent>` cuando
  necesitan `git subir`. Los hermanos nuevos se crean desde la punta de su padre (`+`).
- Todo se valida primero; si un nombre no es válido o una rama final necesitaría hijos, no se crea
  nada. `--convertir` convierte esa rama final en padre (como `git convertir-padre`).
- La rama actual no cambia. `-n` muestra solo el plan; `--push` publica las ramas de la
  estructura que aún no están en origin. La entrada puede ser un fichero (`git es plan.txt`), un árbol
  dibujado (`├──`, `└──`), o la salida de `git arbol` (para replicar una estructura en otro sitio).

## Un árbol de versión desde cualquier rama: `git nueva-version`

```bash
git nv 6.22.6-SNAPSHOT --from 6.22.6/188858/ORIGINAL     # -n primero para ver el plan
```

- `6.22.6-SNAPSHOT/ORIGINAL` parte de la rama elegida, más su commit de versión
  (`VERSION` y `pom.xml`: `6.22.6-SNAPSHOT`).
- Las ramas por debajo de la elegida se copian bajo la versión nueva **manteniendo su ruta
  por debajo de la versión**: `6.22.6/188858/login` -> `6.22.6-SNAPSHOT/188858/login`; los padres
  intermedios se crean. Cada copia conserva su trabajo y recibe un merge de su padre nuevo (hecho sin
  árbol de trabajo); una que entra en conflicto se deja como estaba, con un aviso (`git subir` sobre ella).
- `--arbol-completo` copia en su lugar cada rama del árbol de versión de origen.
- El árbol original no se toca; ambos conviven y se publican por separado.
- `git nv patch|minor|major` toma la versión siguiente como `git np`.

## Integración: `git integra` (flow = squash)

Cada nivel sube por **rebase sobre su propio ORIGINAL, y después squash en el ORIGINAL de arriba**.
Cada squash es un commit de un solo padre en el ORIGINAL, así que la historia de una OT se lee como
una línea por cambio.

1. **Rama final** `<F>/x`: rebasada sobre `<F>/ORIGINAL`, y después `merge --squash` en ella: un
   commit. La rama se borra después, en local y en origin (confirmación; `--yes` la omite).
   Una rama aplastada no puede borrarse con `git branch -d`, así que el comando lo hace.
2. **`<F>/ORIGINAL`** cuando todos los hijos están contenidos: rebasado sobre su `ORIGINAL` padre (sus merges
   de sincronización se descartan: su contenido está en la nueva base), y después aplastado en él.
   Se rechaza mientras un hijo esté pendiente (`--force` como antes) o mientras la rama esté extraída
   en otro worktree.
3. Repite hasta `<v>/<ot>/ORIGINAL`. Ese sube solo mediante `git release` (publicación de OT).

El mensaje del commit squash:

```text
feat(login): add certificate login               <- asunto (Conventional Commits, <= 50, ASCII)

Cuerpo escrito con -m "<body>", si lo hay.

Commits:                                          <- lo que se aplastó, anidado para squashes de squashes
- 1a2b3c4 feat(login): add certificate login
  - 9f8e7d6 fix(login): keep the link text
Files:
M engine/changelog.py
A tests/unit/test_changelog5.py
R docs/old.md -> docs/new.md

Norms: JDA-SEG-010                                <- los trailers siguen siendo el último párrafo
Refs: 6.22.6/188858/RF001/login -> 6.22.6/188858/RF001/ORIGINAL
Squashed: 6.22.6/188858/RF001/login 0123456789abcdef...
```

- `Files:` lista **cada** fichero que cambia el commit, como `<status> <path>` (`M` modificado, `A`
  añadido, `D` borrado, `R old -> new` renombrado). Los nombres no ASCII se escapan. `(none)` para un commit vacío.
- `Squashed:` (sha completo) permite que la comprobación de publicación reconozca las ramas integradas por squash.
- `Refs:` se mantiene para los lectores del historial 4.x.

### Ejecutar integra desde un worktree

`.quality-rules.json` puede estar ignorado por git, así que un worktree recibe el valor generado por
defecto (`flow: merge`) y `git integra` allí haría commits de merge (dos padres) en el ORIGINAL.
Ejecútalo solo desde la copia principal, o copia antes el fichero real al worktree. Antes de
hacer push, comprueba que `git log -1 --format=%P <ORIGINAL>` imprime un solo padre. Una integración
incorrecta que ya está subida nunca se reescribe: se informa.

### Guardas del flujo de commits

Tres guardas detienen ese error antes de que llegue a origin. Cada rechazo imprime la recuperación
segura: `git fetch origin`; si el ORIGINAL local tiene un commit incorrecto que no está en origin, reinícialo
desde otra rama (`git branch -f <ORIGINAL> origin/<ORIGINAL>`); integra de nuevo desde la
copia principal. Nunca hagas force-push de un ORIGINAL.

- **Fichero de reglas generado.** Cuando el motor crea un `.quality-rules.json` por defecto registra el
  sha256 en `<git-dir>/quality-suite/rules.generated` (el directorio git de ese worktree). En un
  worktree enlazado `git integra` se rechaza si el fichero falta o aún tiene ese hash. La copia
  principal puede conservar un fichero generado.
- **Discrepancia de flujo.** `git integra` compara `branches.flow` con la historia del ORIGINAL de
  destino: el último commit con una línea `Refs: <x> -> <target>` es squash con un padre y
  merge con dos (sin ninguno, decide el ORIGINAL padre; los commits sin `Refs:` no son prueba). Una
  diferencia se rechaza antes de cambiar nada. No hay forma de saltarlo: corrige el fichero de reglas.
- **Merge en un ORIGINAL.** Con `flow: squash`, el pre-push rechaza un ORIGINAL cuyos commits nuevos
  (primer padre) contienen un merge que trae un hijo. Un merge del ORIGINAL padre (`git subir`) está
  bien, y los commits que ya están en origin nunca se vuelven a comprobar.

## Cerrar una OT: `git release` (publicación de OT)

Ejecútalo dentro de `<v>/<ot>/...` (o con `--ot <v>/<ot>`) cuando todas las ramas de la OT estén integradas.

1. **Comprobaciones.** Cada rama bajo `<v>/<ot>/` está integrada (consciente del squash, mediante `Squashed:`);
   una rama que nunca llegó a su ORIGINAL se aparta como `unmerged/<name>`, como antes. El ORIGINAL de la OT
   tiene al menos un commit propio, y no diverge de su remoto.
2. **`<v>/<ot>/RELEASE`** se crea en la punta del ORIGINAL de la OT, con un commit
   `docs(changelog): <v> <ot>` que añade las líneas de la OT a la sección `## <v>` de `CHANGELOG.md`:
   una línea por cada commit del primer padre del ORIGINAL de la OT desde `<v>/ORIGINAL`, todas con la OT
   `<ot>`.
3. **Referencia oculta `refs/ot/<v>/<ot>`** (`branches.ot_ref`, nunca una etiqueta: las etiquetas son solo
   números de versión) en la punta del ORIGINAL de la OT. RELEASE y la referencia se suben, y el subárbol
   de la OT se borra. Los hashes citados en `CHANGELOG.md` siguen alcanzables mediante la referencia; `git tag -l` nunca
   la muestra y un clon normal no la descarga (`git fetch origin 'refs/ot/*:refs/ot/*'` sí).
4. Sin cambios en `VERSION` ni en la insignia del README. Se puede reanudar: ejecuta `git release` otra vez tras un fallo.

Una OT no se puede reabrir después de su publicación: usa una OT nueva.

## Cerrar una versión: `git release` (publicación de versión) y `git publicar`

```bash
git changelog                 # 1. vista previa: no cambia nada
git release                   # 2. <v>/RELEASE: las publicaciones de OT, la versión, CHANGELOG.md, insignia del README
                              #    ... revisa CHANGELOG.md en <v>/RELEASE, edita, haz commit ...
git publicar                  # 3. rebase sobre develop, UN commit, etiqueta, push, borra RELEASE
```

`--version <v>` puede omitirse desde cualquier rama de ese árbol de versión (o cuando solo hay uno).
La etiqueta por defecto es `branches.tag` (`{version}`: `6.22.6`); indica otra como primer argumento.

**`git release` (versión)** se rechaza, sin cambiar nada, mientras una OT de la versión no tenga
`<v>/<ot>/RELEASE` o aún tenga otras ramas: el rechazo las lista. Si no, en este orden:

1. `<v>/RELEASE` en la punta de `<v>/ORIGINAL`.
2. Cada publicación de OT, la más antigua primero (fecha de autor de su commit propio más antiguo, y después
   el nombre), se rebasa sobre `<v>/RELEASE` y se descarta su commit `docs(changelog)`. **Ante un conflicto**
   el comando se detiene con los pasos: resuelve, `git rebase --continue` y después `git release` otra vez; continúa
   con la siguiente OT (progreso en `git config qs.release.<v>.ots`).
3. `chore(version): <v>` cuando `VERSION` / `pom.xml` lo necesitan; `docs(changelog): <v>` = la unión de
   las secciones de las OT tal como se revisaron en cada publicación de OT (se conserva una edición manual
   hecha allí); `docs(readme): version <v>` para la insignia.
4. Una etiqueta anotada `<tag>` en la punta de RELEASE, con el mensaje = la entrada de `CHANGELOG.md`. Se queda
   **en local** hasta `git publicar`.
5. Se sube `<v>/RELEASE`; se borran las publicaciones de OT y `<v>/ORIGINAL` (en local y en origin). Las
   etiquetas `ot/...` conservan la historia.

`git release --reset --version <v> [--yes]` olvida el estado de reanudación de una publicación de versión
que se abandonó. Se rechaza mientras exista `<v>/RELEASE`.

**`git publicar`** (`--version <v>` cuando hay varias ramas RELEASE):

1. Si `develop` no está dentro de `<v>/RELEASE`, se rebasa sobre `develop`. Un conflicto se resuelve
   automáticamente solo cuando el commit que se repite es un commit de publicación (`chore(version)`,
   `chore(release)`, `docs(changelog)`, `docs(readme)`) y cada fichero en conflicto es un fichero de publicación,
   y solo en las líneas que son de la publicación:
   - la entrada de `CHANGELOG.md` de la versión (se conservan ambos lados, en orden semver);
   - `VERSION` (el lado de RELEASE);
   - la insignia del README entre los marcadores `<!-- qs:version -->`;
   - el `<version>` propio del proyecto en `pom.xml` y el `"version"` de primer nivel de `package.json`;
   - `version:` y `date-released:` en `CITATION.cff`.

   Las ediciones de `develop` junto a esas líneas se conservan. **Cualquier otra línea en conflicto se detiene**
   (también un lado que borró el fichero): el comando lista los ficheros y los pasos. Resuélvelo,
   `git rebase --continue`, ejecuta `git publicar` otra vez (se reanuda). Nada se escribe hasta que cada
   fichero del paso esté resuelto. RELEASE se sube con `--force-with-lease`.
2. Si RELEASE se movió y la etiqueta no está en origin, la etiqueta se vuelve a crear en la nueva punta.
3. `develop` recibe **un** commit `chore(release): <tag>`, con el árbol de la punta de RELEASE, y
   el cuerpo: `Commits:` (los commits de RELEASE, anidados), `Files:`, `Refs:`, `Squashed:` y
   `Squashes:` cuando se combinaron varias versiones.
4. Si alguna etiqueta de release no es alcanzable desde `develop` (versiones combinadas), un commit
   más, sin cambios de ficheros, la enlaza (`chore(history): link tagged versions into develop`). La
   etiqueta nueva y `main` se quedan en el commit de release, justo debajo. Se omiten las etiquetas
   que no están en origin o que retiene una versión aún abierta.
5. Un push atómico de `develop` y la etiqueta; `<v>/RELEASE` se borra (en local y en origin).

`git publicar --reset --version <v> [--yes]` olvida el estado de publicación guardado mientras RELEASE
se rebasa. Se rechaza mientras una rebase está detenida; un estado que dejó `git rebase --abort` también lo
olvida el siguiente `git publicar`.

### La línea de `CHANGELOG.md`

Cada cambio es una línea:

```md
- Tighten generated-file matching (421994d; git)
```

`- <Subject> (<commit>; <OT>)`. El commit es el hash corto del commit del ORIGINAL de la OT (un enlace
cuando el origen es GitHub, GitLab, Azure DevOps o Bitbucket, o cuando se define `branches.commit_url`).
Los autores no se escriben y los ids de norma no aparecen en la línea; se quedan en los trailers del commit.
Un cambio sin OT (un commit directo en `<v>/ORIGINAL`, historia heredada) se escribe como
`- <Subject> (<commit>)` con un aviso en consola `change without OT: <hash> <subject>`; nunca bloquea la publicación.

La entrada sigue el formato de [Common Changelog](https://common-changelog.org), agrupada por
tipo de Conventional Commits: `feat` -> Added, `fix` -> Fixed, `perf` / `refactor` / `build` /
`revert` -> Changed, una descripción que empieza por remove / drop / delete -> Removed; `docs`,
`test`, `ci`, `chore`, `style` se omiten (la consola los lista). `!` o un pie `BREAKING CHANGE:`
-> `**Breaking:**`, el primero de su grupo. Encabezado `## [6.22.6] - YYYY-MM-DD`, publicaciones ordenadas
por semver, la más reciente primero.

La puerta valida `CHANGELOG.md` en cada commit que lo toca. Las líneas 4.x con autor
(`; Ana Perez`) siguen siendo válidas.

### La insignia del README

`git release` mantiene una insignia con la última versión publicada debajo del título de `README.md`:

```md
<!-- qs:version -->[![version 6.22.6](https://img.shields.io/badge/version-6.22.6-blue)](CHANGELOG.md)<!-- /qs:version -->
```

El texto entre los marcadores se reemplaza. La puerta comprueba que coincida con la última publicación de
`CHANGELOG.md`.

## Varios árboles de versión: `git combinar`

**Regla:** toda versión creada (combinada o nunca publicada) conserva su etiqueta anotada y su
sección en CHANGELOG. `git release --version` se niega si falta `## <v>`; `git combinar` conserva las
etiquetas de las versiones absorbidas y recrea la que falte desde `refs/archive/<v>/RELEASE` o la
punta de la RELEASE (se niega si no existe ninguna de las dos).

Con varios árboles en la raíz (`6.22.6`, `6.22.6-SNAPSHOT`, `6.22.7`...), cada uno primero se convierte
en su propia `RELEASE`. Después `git combinar` pregunta sí/no por cada `<v>/RELEASE` y por la versión del
resultado, y une los elegidos **en orden de creación**:

```bash
git combinar                                              # preguntas
git combinar --incluir 6.22.6,6.22.6-SNAPSHOT --version 6.22.7 --yes
```

- `develop` se fusiona en una RELEASE que no lo contiene como **commit temporal** (no se mueve ninguna
  rama). Los conflictos en los ficheros de publicación se resuelven a favor de `develop`; cualquier otro
  conflicto se detiene con "nothing was changed" y los pasos.
- El resultado parte de `develop` y recibe un squash `chore(combine): <v> changes` por cada RELEASE,
  con solo sus cambios propios; en el cuerpo, los asuntos aplastados y `Squashes: <v>/RELEASE <sha>`.
- La entrada de `CHANGELOG.md` es la **unión** de las secciones revisadas de las ramas RELEASE combinadas,
  y debajo cada versión combinada conserva su propia sección y su enlace, la más reciente primero.
  Después, los commits de versión, changelog e insignia de la nueva versión.
- Las ramas unidas se conservan como `unmerged/<v>/RELEASE` (en local y en origin); bórralas a mano.
- Todo o nada: primero los commits se hacen en un worktree temporal, después las ramas locales se mueven
  en una transacción, y después un único push atómico a origin. Cualquier fallo no cambia nada.

Después, `git publicar --version <version>` lleva la versión combinada a `develop` como **un** commit,
listando las versiones combinadas en `Squashes:`.

## Probar varias ramas juntas: `git testing`

`<F>/TESTING` es una rama desechable, una por nivel, junto a `<F>/ORIGINAL`
(p. ej. `5.0.0-RC1/git/TESTING`). Parte de `<F>/ORIGINAL` y recibe un merge de cada rama fuente
que nombres, para poder construirlas y probarlas juntas.

```bash
git testing crear 5.0.0-RC1/git/a 5.0.0-RC1/git/b      # nivel = el de la rama actual
git testing estado                                     # fuentes, y los commits hechos en TESTING
git testing crear --recrear                            # recrear desde las nuevas puntas de las fuentes
git testing repartir --map <commit>=<F>/a              # devolver los commits de TESTING a sus ramas
```

- La creación fusiona cada fuente (`--no-ff`) en el orden dado, y después hace un commit marcador vacío
  `chore(testing): create` cuyo cuerpo lista `Sources:` con el sha completo de cada fuente, y el
  trailer `Testing-Create:`. El marcador es la fuente de verdad de las fuentes; una caché de configuración
  de git (`qs.testing.<F>.sources`) se reconstruye desde él cuando falta. Un conflicto aborta y borra
  la rama a medio hacer.
- Las fuentes pueden ser **cualquier** rama, no solo hijos o hermanos.
- Los cambios nuevos de una fuente se recogen **recreando** TESTING (`--recrear`), nunca actualizándolo.
  `--recrear` se rechaza mientras TESTING tenga commits aún no repartidos, salvo con `--force`.
- `repartir` mueve cada commit hecho en TESTING a una rama que elijas (primero las fuentes, o cualquier
  otra rama), con `cherry-pick -x` en un worktree temporal. Un commit cuyo cambio ya está en el destino
  se omite por defecto (`--on-applied apply` lo intenta igualmente). Un cherry-pick con conflicto se
  aborta y sigue el siguiente commit. Nada se sube.

**Por qué TESTING nunca puede fusionarse ni rebasarse.** Contiene copias de commits que también están en
sus ramas fuente; fusionarlo o rebasarlo con cualquier cosa duplicaría o reescribiría esos commits. Se rechaza,
con "TESTING is a sandbox: it cannot be merged, rebased or integrated. Move its new commits to
their source branches with `git testing repartir`.":

- `git merge` hacia o desde TESTING, y `git merge` de cualquier rama estando en TESTING;
- `git rebase` de TESTING, o sobre él;
- `git integra` y `git subir` en TESTING;
- subir sus commits a una referencia `ORIGINAL` o `RELEASE`.

Subir TESTING a su propio nombre está permitido (`--force-with-lease` tras una recreación).

## Limpiar ramas archivadas: `git limpiar-unmerged`

`git release` y `git combinar` apartan ramas como `unmerged/<name>`, y nada las borraba.
`git limpiar-unmerged -n` lista cada rama `unmerged/...` (en local y en origin) como
**integrada**, **sustituida por <ref>** o **pendiente**, y `git limpiar-unmerged` borra solo las dos
primeras, tras confirmación (`--yes` la responde).

- **Integrada** significa que los cambios están en `develop`, comprobado con una fusión simulada: las únicas
  diferencias son ficheros de publicación (`VERSION`, `CHANGELOG.md`, `CITATION.cff`, la insignia del README,
  las líneas de versión de `pom.xml` y `package.json`). Ser ancestro no basta: las publicaciones se aplastan.
  También lo está si un squash publicado apunta el sha de su punta (`Commits:`, `Squashed:`, `Squashes:`),
  aunque la fusión simulada tenga conflicto; que coincida el asunto no vale.
- **Sustituida**: la rama es un ancestro de, o tiene el mismo contenido que, una rama archivada integrada
  o una etiqueta de publicación (p. ej. `4.0.2` dentro de `4.0.3`).
- **Pendiente**: cualquier otra cosa, incluida una rama con conflicto o sin base de fusión. Las ramas
  pendientes nunca se borran; la salida lista los ficheros que todavía añadirían.
- Las referencias borradas se imprimen como `deleted <branch> (was <sha>)`: `git branch <branch> <sha>` restaura
  una. Un push rechazado por una rama movida (`--force-with-lease`) no cambia nada en origin y
  sale con 1.
- Ejecútalo en local con `-n` primero. Borrar en origin es una decisión humana.

## Enmendar: `git amend`

`git amend` es `git commit --amend` con `QS_AMEND=1`, así que los hooks saben que es un amend. El
bloque `Files:` del commit enmendado se recalcula frente a `HEAD^`. Un hook `post-commit` avisa
cuando el bloque del nuevo commit no coincide con sus ficheros (nunca reescribe nada, y
`commit.files = off` lo desactiva). Corrígelo con `git amend --no-edit`.

## Hooks

| Hook | Función |
| --- | --- |
| prepare-commit-msg | escribe el bloque `Files:` de cada commit (editor, `-m`, merge, squash, amend) |
| commit-msg | el bloque está en el mensaje final; lo restaura si se borró en el editor |
| post-commit | avisa cuando el bloque no coincide con los ficheros del commit |
| pre-push | los nombres de rama siguen el modelo y las hojas reservadas; una rama final contiene su `ORIGINAL` (si no, `git subir`); `<v>/<ot>/RELEASE` y `<v>/RELEASE` pueden hacer force-push con lease; las ramas compartidas (`ORIGINAL`, `develop`, `main`) nunca reciben force-push; después la puerta de calidad; reglas de TESTING |
| pre-rebase | las ramas finales se rebasan sobre su padre; `<F>/ORIGINAL` sobre su padre cuando todos los hijos están dentro; `<v>/RELEASE` solo sobre `develop` (`git subir`, `git publicar`; el rebase de cada publicación de OT sobre `<v>/RELEASE` lo hace `git release` por sí mismo); las ramas compartidas solo sobre su propio remoto; TESTING se rechaza |
| pre-merge-commit | rechaza merges hijo -> ORIGINAL (usa `git integra`) y merges RELEASE/ORIGINAL -> `develop` (usa `git publicar`); los merges de sincronización padre -> hijo están permitidos; TESTING se rechaza |
| reference-transaction | tras actualizar una referencia: una rama que no es `TESTING` y que ahora contiene commits de `TESTING` (p. ej. `git merge --ff-only <F>/TESTING`) se informa con el comando para deshacerlo; `pre-push` se niega a subirla |
| post-checkout | refresca la configuración del repositorio y los alias; avisa de nombres fuera del modelo |

## Control en el servidor y entrega

Desde la 8.0.0 las reglas del flujo se comprueban dos veces. El hook pre-push ejecuta la variante
local de cada comprobación (`fc_<check>_local`) para cada referencia que se sube, y un hallazgo
rechaza el push (`QS_BR_ENFORCE=block`). En el servidor las repite CI: el workflow reutilizable
`.github/workflows/flow.yml`, llamado desde `.github/workflows/ci.yml`, ejecuta
`scripts/ci-flow-check.sh <check> --ref REF [--before SHA] [--after SHA] [--remote NAME]`.
Códigos de salida: `0` sin hallazgos, `1` con hallazgos, `2` error de uso. Con
`QS_CI_FORMAT=github` los hallazgos salen como anotaciones `::error` y `::notice`.

Otros workflows: `quality.yml` (puerta de calidad), `selftest.yml` (pruebas de la propia suite),
`image.yml` (imagen de contenedor en GHCR, solo con etiquetas de release) y `notify.yml` (una
incidencia por ejecución en rojo). Las reglas del servidor se versionan en
`.github/quality-rules.json`; `tools/ci-rules-drift.py` (G8) rechaza un valor más débil que el de
por defecto si su clave no lleva una entrada `why` (o `<clave>_why`).

### Comprobaciones

| Comprobación | Se rechaza | Solo se avisa |
| --- | --- | --- |
| `names` | nombre de rama no válido; rama final por detrás de su padre (para saltarlo en local: `QUALITY_SKIP_PARENT_CHECK=1`); una rama CHECKPOINT en origin | - |
| `messages` | reglas del mensaje de commit y bloque `Files:`; coautor de IA o línea "Generated with" (G4); commits `fixup!`, `squash!` o `amend!` en ORIGINAL, develop o main (G5) | commits de PR de forks y bots (salvo G4); commits hechos desde la web de GitHub (G6) |
| `history` | un merge dentro de un ORIGINAL; reescribir historial compartido; commits de TESTING que llegan a un ORIGINAL o una RELEASE | - |
| `tags` (partes `immutable`, `trace`, `refs`, `main`) | ver [Etiquetas y referencias ocultas](#etiquetas-y-referencias-ocultas) y [Trazabilidad](#trazabilidad-de-las-versiones-combinadas) | G7: borrar un ORIGINAL que aún tiene hijos |
| `develop` (parte `pr`) | G1: un commit de develop que no es ni `chore(release)` con `Refs: <v>/RELEASE` ni una fila de errores conocidos ni un enlace de etiquetas (mismo árbol que su primer padre; los demás padres, con etiqueta de release); con entrega `pr`, un commit de develop sin PR fusionada (también las filas de errores) | un `chore(release)` cuya etiqueta aún no ha llegado (la ejecución semanal lo da como error) |
| `specials` | HC5: un fichero fuera de las rutas (`paths`) de su tipo especial en `branches.special`; CHANGELOG.md o la insignia del README cambiados fuera de DOCS; una rama FORMAT que no pasa el formateador de la imagen | - |

Los avisos no cuentan como hallazgos. La creación de `develop` es el punto de partida: su historial
no se comprueba. En el servidor, `QS_FC_WEEKLY=1` marca la ejecución semanal: `ci.yml` lanza
`flow.yml` de forma programada con `weekly: true` para `branches.mainline` y `branches.main`, y
descarga también las etiquetas y `refs/ot/*`. `tools/flow-baseline.py` convierte en avisos los
hallazgos anotados en `.github/history-baseline.json` (`generated_from` y `findings` con `sha` y
`check`).

Las pull requests de forks y bots deben apuntar a `develop`.

### Modos de entrega

`branches.delivery` decide cómo llega una versión a `develop`: `auto` (por defecto), `pr` o `push`.
La variable de entorno `QS_BR_DELIVERY` hace lo mismo. Este repositorio usa `push` hasta publicar la
8.1.0, y después `pr`.

- `auto`: `pr` cuando el remoto tiene proveedor de forja y `gh` tiene la sesión iniciada; si no,
  `push`. El modo usado se imprime una vez.
- `push`: `git publicar --version <v>` sube `develop` y la etiqueta en un solo push atómico.
- `pr`: el paso 1 de `git publicar --version <v>` escribe el commit de release en `<v>/RELEASE`, crea
  la etiqueta anotada en local, sube `<v>/RELEASE` con lease, abre la pull request `<v>/RELEASE` ->
  `develop` y la guarda en `git config qs.publish.<v>.pr "<number> <url>"`. Imprime el siguiente
  comando.
- `git publicar --version <v> --completar` (solo el humano) se niega con una pull request cerrada, una
  punta que no coincide o comprobaciones pendientes o en rojo. Después avanza `develop` hasta la
  punta y sube la etiqueta; o verifica que el squash del proveedor tiene el mismo árbol y pone la
  etiqueta en el commit de fusión; o, si la pull request ya estaba fusionada, limpia. Un fallo
  conserva `<v>/RELEASE`, la etiqueta y el estado. La etiqueta se sube por primera vez en este paso,
  así que nunca se mueve una que ya esté en origin (TC4). El enlace de etiquetas sueltas va
  después, en otro push; si el servidor lo rechaza, solo avisa.
- `git publicar --main [<tag>] [--completar]` (solo el humano) avanza `main` hasta el commit de la
  etiqueta en `develop`, con lease. En modo `pr` abre la pull request `develop` -> `main` solo cuando
  la punta de `develop` es el commit etiquetado (o un enlace encima de él); `--completar` solo
  avanza.
- Si el servidor rechaza un push directo (GH013), se sugiere usar la entrega `pr`.
- Con entrega `pr`, `git bug-conocido` lleva su fila a develop con una rama corta
  `<version>/bug/<slug>-<sha7>` y una pull request.
- `git configurar-github` (solo el humano) aplica los ajustes del repositorio; la alternativa manual
  está en [GITHUB.md](GITHUB.md).

### Etiquetas y referencias ocultas

- Las etiquetas son anotadas, se llaman según `branches.tag` (por defecto `{version}`), y los
  ficheros de release (`VERSION`, `CHANGELOG.md`, insignia del README) deben coincidir (TC1).
- Una etiqueta en origin es inmutable: no se mueve ni se borra (TC4).
- Las etiquetas son solo números de versión. Una release de OT no es una etiqueta: escribe la
  referencia oculta `refs/ot/<v>/<ot>` (`branches.ot_ref`) en la punta del ORIGINAL de la OT. No puede
  haber etiquetas bajo `refs/tags/ot/*` (TC3, TC6), y una `refs/ot/*` nunca se mueve ni se borra
  (TC6). Se descargan con `git fetch origin 'refs/ot/*:refs/ot/*'`; `git tag -l` no las muestra.
- `develop` y `main` no se borran nunca (TC6).
- `main` solo avanza a un commit de `develop` con etiqueta de release y de la línea del primer padre
  (TC5, G2). Un repositorio sin `develop` se omite.

### Trazabilidad de las versiones combinadas

Al combinar versiones con `git combinar` se conservan las etiquetas de todas ellas y sus secciones
`## <version>` en `CHANGELOG.md` (TC2). La entrada de la release combinada es la unión de esas
secciones, y el trailer `Squashes:` del commit de `develop` enumera las versiones combinadas. Las
ramas unidas quedan como `unmerged/<v>/RELEASE` hasta que se borren a mano.

## La línea nightly: experimentos en paralelo a develop

`nightly/ORIGINAL` es una rama base de larga vida (creada a mano desde `develop` y subida una vez),
paralela a `main` y `develop`. Los experimentos para más adelante viven en árboles SIN versión:
`nightly/<ot>/ORIGINAL`, `nightly/<ot>/<final>` y sub-ORIGINAL. Las reglas son las de un árbol de
versión: `git np <ot>` / `git nr` desde `nightly/ORIGINAL`, `git es` (una línea raíz `nightly`),
`git subir`, `git integra` de una final en su ORIGINAL (flujo squash, un commit) y las mismas
comprobaciones. Diferencias:

- `nightly/ORIGINAL` está protegida como `develop`: no se borra, ni push forzado, ni commits.
- El ORIGINAL de una OT NO se integra en `nightly/ORIGINAL` (`git integra` remite a
  `git promover`), y `git release` / `git publicar` se niegan en la línea nightly.
- Para llegar a `develop`, `git promover <ot> --version <v>` mueve el árbol a `<v>/<ot>/...`,
  rebasado sobre `<v>/ORIGINAL` (ver GIT-COMMANDS). El nombre `nightly` es la clave de política
  `branches.nightly` y sustituye a la versión solo como primer segmento.

## Configuración (`.quality-rules.json` -> `branches`)

| Clave | Por defecto | Significado |
| --- | --- | --- |
| `flow` | `squash` | `squash` (5.x) o `merge` (comportamiento 4.x, para árboles iniciados con 4.x; obsoleto, eliminado en 6.0) |
| `model` | `5` | marcador de la migración única del fichero de reglas; no lo cambies |
| `enforce` | `block` | `block`, `warn` u `off` |
| `parent_leaf` | `ORIGINAL` | último segmento de las ramas padre |
| `mainline` | `develop` | donde se fusionan las versiones |
| `main` | `main` | rama de producción de `git publicar --main` (`QS_BR_MAIN`) |
| `delivery` | `auto` | `auto`, `pr` o `push`: cómo llega una versión a `develop` ([Modos de entrega](#modos-de-entrega); `QS_BR_DELIVERY`) |
| `nightly` | `nightly` | primer segmento de la línea de experimentos `nightly/ORIGINAL`, `nightly/<ot>/...` (sin versión; base protegida) |
| `protected` | `main`, `master`, `develop` | ramas fuera del modelo |
| `levels` | semver (sin metadatos de compilación), `^[A-Za-z0-9]+$` | regex por segmento: versión, OT (letras y dígitos ASCII), ... |
| `segment` | `^[A-Za-z0-9][A-Za-z0-9_-]*$` | regex para los segmentos más profundos (solo ASCII) |
| `allow` | `[]` | regex adicionales de nombres de rama (p. ej. `^release/`) |
| `leaf_merge` | `merge` | solo con `flow = merge`: final -> ORIGINAL con `merge` (`--no-ff`) o `squash` |
| `require_children_merged` | `true` | un padre sube solo cuando todos sus hijos están dentro |
| `publish_on_create` | `true` | cada rama que crea un comando de la suite se sube a origin con `-u`; `false` (o `QS_PUBLISH=0` para un comando) lo deja a `git subir` |
| `tag` / `tag_level` | `{version}` / `1` | etiqueta de publicación (`{version}`, `{ot}`, `{date}`); `tag_level` solo con `flow = merge` (`0` = nunca) |
| `ot_ref` | `refs/ot/{version}/{ot}` | referencia oculta en la punta del ORIGINAL de la OT en la publicación de la OT (`''` = ninguna); nunca una etiqueta, así que los nombres `ot/` no chocan con las etiquetas de versión |
| `release_leaf` | `RELEASE` | `<version>/ORIGINAL` pasa a `<version>/RELEASE` en `git release` |
| `testing_leaf` | `TESTING` | hoja reservada del sandbox TESTING; debe ser distinta de `parent_leaf` y `release_leaf` |
| `archive_prefix` | `unmerged` | las ramas nunca integradas se apartan como `unmerged/<name>` |
| `version_file` | `VERSION` | el fichero de versión (`''` = ninguno) |
| `changelog_file` | `CHANGELOG.md` | notas de publicación (`''` = ninguna) |
| `readme_file` | `README.md` | insignia de versión (`''` = ninguna) |
| `pom_version` | `update` | `update`, `snapshot`, `check`, `off` (tabla de arriba) |
| `tag_url` / `commit_url` | `''` | enlaces del changelog: `''` = desde origin, `-` = ninguno, o una URL con `{tag}` / `{commit}` |

Clave de primer nivel `commit.files`: `block` (por defecto), `warn` u `off`: el bloque `Files:` de cada commit.

Los hooks leen estos valores de `.git/quality-suite/policy.env`, que escribe el motor en
cada commit (y se regenera cuando el fichero de reglas es más nuevo).

Configuración de git local al repositorio aplicada al instalar y al cambiar de rama: `pull.rebase=true`,
`rebase.autoStash=true`, `branch.autoSetupRebase=always`, `push.default=current`,
`merge.ff=false`, `rerere.enabled=true` (+autoupdate), `fetch.prune=true`, el controlador de fusión
`qs-version`.

## Migración desde 4.x

El motor migra los ficheros de reglas en el siguiente commit, `git instalar` o
`git actualizar-suite` (ver [UPDATING.md](UPDATING.md)):

- un fichero de reglas 4.x conserva `branches.flow = merge`: el comportamiento 4.x (`git integra` fusiona, publicación
  de un nivel, `git publicar` fusiona) se mantiene hasta que lo cambies a mano;
- un repositorio nuevo (`git iniciar`, primer commit) empieza con `flow = squash`.

Para cambiar un repositorio al flujo squash, primero termina o publica los árboles de versión iniciados con
4.x (mezclar los dos flujos en un árbol no está soportado). Después define, en `.quality-rules.json`:

```json
"branches": { "flow": "squash" }
```

Las líneas antiguas de CHANGELOG (con autores, o con `(hash, OT 100, NORM; Author)`) siguen siendo válidas. El
flujo `merge` está obsoleto y se elimina en la 6.0.

## Migración desde el modelo 2.0 (`feature/<HU>.<TR>`)

Las ramas antiguas están fuera del modelo: intégralas o renómbralas (`git branch -m`), o permítelas durante
un tiempo con `"branches": {"allow": ["^feature/"]}`. Los árboles de versión cuyo nombre no es semver
(`6.22`) siguen funcionando solo con la regla antigua: `"levels": ["^[0-9]+(\\.[0-9]+)*$", "^[0-9]+$"]` (solo OT numéricas).
