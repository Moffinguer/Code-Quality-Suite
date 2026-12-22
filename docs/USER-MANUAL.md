# Manual de usuario

Este manual explica cómo instalar code-quality-suite y cómo trabajar a diario con su modelo de
ramas de git. Es la guía: cada paso indica qué ejecutar y quién lo ejecuta. Los detalles viven
en las referencias:

- [GIT-COMMANDS.md](GIT-COMMANDS.md): cada comando, su sintaxis y quién lo ejecuta (`git ayuda <comando>`
  muestra uno de ellos en la terminal);
- [GIT-WORKFLOW.md](GIT-WORKFLOW.md): el modelo de ramas, las versiones, las publicaciones y los hooks;
- [QUALITY-RULES.md](QUALITY-RULES.md): el fichero de reglas `.quality-rules.json`;
- [../API.md](../API.md): las interfaces (comandos del motor, variables de entorno, alias);
- [../INSTALL.md](../INSTALL.md): detalles de la instalación, proxies y desinstalación.

## Convenciones

- `<version>` es una versión de Semantic Versioning sin la `v` (`7.1.1`). `<ot>` es una orden de
  trabajo (letras y dígitos, `188858`). `<F>` es cualquier rama final. `<name>` es el nombre que elijas.
- Los nombres de rama son `<version>/<ot>/<tarea>`; una rama con hijos termina en `ORIGINAL`.
- Los mensajes de commit son Conventional Commits en ASCII, con un asunto de como máximo 50 caracteres:
  `feat(login): add certificate login`.
- Cada commit y cada push pasa por la puerta de calidad. Un hallazgo bloquea el commit o el push:
  corrígelo. Nunca uses `--no-verify`.
- La puerta de calidad se ejecuta dentro de una imagen de contenedor que construye la suite, así
  que Docker debe estar en marcha.

## 1. Instalación limpia

Úsala en una máquina nueva (o en un proyecto nuevo en una máquina que ya tiene la suite).

### 1.1 Puesta a punto de la máquina, una vez por equipo

Descomprime la suite y ejecuta su configuración global desde Git Bash:

```bash
bash /c/dev/code-quality-suite/git-integration/setup-global.sh
```

El script define los alias globales (funcionan en cualquier carpeta) y la variable `QS_SUITE`.
Vuelve a ejecutarlo si mueves la carpeta de la suite. Detalles: [GIT-COMMANDS.md sección 1](GIT-COMMANDS.md#1-once-per-machine-the-only-script-you-run-by-hand).

### 1.2 Arrancar el proyecto

```bash
mkdir pokemon_test && cd pokemon_test
git iniciar
```

`git iniciar` ejecuta `git init`, crea las ramas `main` y `develop`, instala los hooks de calidad
y los alias del repositorio, crea los ficheros estándar del repositorio (README, CHANGELOG,
VERSION...), añade los ficheros de los agentes de IA (`git ia`) y escribe el bloque de `.gitignore`.
Opciones: `--sin-ia` omite los ficheros de IA, `--remoto <url>` añade `origin`. No hace commit.

El repositorio empieza en `main`.

### 1.3 Primer commit

```bash
git add -A && git commit -m "chore: initial project skeleton"
```

El primer commit completa `.quality-rules.json` con los valores por defecto de la suite e instala
las herramientas de los lenguajes que encuentra. Si no se puede detectar la versión de un lenguaje,
`git instalar` la pide una vez. Las reglas se describen en [QUALITY-RULES.md](QUALITY-RULES.md#cómo-configurar).

### 1.4 Compartirlo (opcional)

Si usaste `--remoto`, publica las dos ramas principales:

```bash
git push -u origin main
git push -u origin develop
```

### 1.5 Primera versión

Las versiones empiezan desde `develop`, así que súbela primero a `main` (un fast-forward, porque
el repositorio es nuevo) y crea el árbol de versión:

```bash
git checkout develop
git merge --ff-only main
git np patch            # o: git np minor, git np major, o una versión explícita como git np 1.0.0
git arbol               # muestra 1.0.0/ORIGINAL (o la versión que elegiste) y dónde estás
```

Al crear una versión se escribe su primer commit `chore(version): <version>`, que fija
`VERSION` y `pom.xml` (ver [GIT-WORKFLOW.md](GIT-WORKFLOW.md#la-versión-version-pomxml-packagejson)).
La sección 3 cubre los flujos de ramas.

## 2. Instalación existente (actualizar)

Úsala cuando el proyecto, el clon o la suite se instalaron antes.

### 2.1 Un clon que todavía no tienes

```bash
git clonar <url> [folder]
```

Clona y hace todo lo que hace `git instalar` (hooks, alias, las herramientas de los lenguajes
del proyecto y los ficheros estándar que falten).

### 2.2 Un clon que ya está en disco

```bash
cd <repo>
git instalar
```

`git instalar` es idempotente: ejecútalo de nuevo ante la duda. Úsalo cuando un clon no tiene
hooks ni alias, o cuando `git actualizar-suite` no pudo reapuntarlo.

### 2.2.1 Copia fijada de la suite

Cuando la carpeta de la suite es un checkout de git, `install.sh` no apunta tus repositorios a ella.
Extrae la etiqueta de release que dice `VERSION` en `$QS_HOME/suite/<version>/` (una vez por versión;
`QS_HOME` es por defecto `~/.config/code-quality-suite`) y escribe esa carpeta como
`QUALITY_SUITE_DIR` en `.git/hooks/quality-suite.env` de cada repositorio. Así, cambiar de rama en el
checkout de la suite nunca cambia los hooks de tus proyectos. Con cambios sin commitear instala la
etiqueta igualmente y avisa; si no hay etiqueta para `VERSION`, fija `HEAD` (carpeta
`<version>-<sha>`) y se niega si hay cambios sin commitear. `git actualizar-suite` lleva todos los
repositorios a la copia fijada de la versión nueva. Para trabajar en la propia suite, apunta un
repositorio al checkout: `./install.sh --dev <repo>` (o `QS_DEV_SUITE=1`).

### 2.2.2 Carpeta compartida de IA

`install.sh` crea una carpeta por máquina, `~/.code-quality-suite/shared`, con los skills, los
subagentes de Claude Code y los agentes de OpenCode. Cada repositorio enlaza con ella, elemento a
elemento, en lugar de guardar sus propias copias. Una instalación nueva reemplaza los ficheros
compartidos para todos los repositorios enlazados. `git ia --estado` muestra cada elemento como
`link`, `copy`, `override`, `broken` o `missing`; `git ia --actualizar --reenlazar` los repara. Tus
propios ficheros nunca se sobrescriben. `QS_SHARED=0` la desactiva. Detalles:
[GIT-COMMANDS.md, git ia](GIT-COMMANDS.md#git-ia) y
[UPDATING.md](UPDATING.md#carpeta-compartida-de-ia-720).

### 2.2.3 Instaladores

Todos ejecutan `bootstrap.sh`, que clona el repositorio si le das una URL, instala los hooks y
configura el proyecto:

| Sistema | Instalador | Notas |
| --- | --- | --- |
| Linux, macOS, Git Bash | `./bootstrap.sh <git-url\|repo> [dest]` | la implementación común |
| Windows, PowerShell | `.\bootstrap.ps1 <git-url\|repo> [dest]` | busca Git Bash e ignora el `bash` de WSL |
| Windows, cmd | `bootstrap.bat <git-url\|repo> [dest]` | igual que el anterior |
| macOS, doble clic | `bootstrap.command` | sin argumentos pregunta la URL o la carpeta (se puede arrastrar a la ventana) |

### 2.2.4 Sistemas compatibles

| Sistema | Shell | Enlaces a la carpeta compartida | Notas |
| --- | --- | --- | --- |
| Linux | bash (del sistema) | enlaces simbólicos | la plataforma de referencia |
| Windows | Git Bash (Git for Windows) | enlace simbólico; si no, junction en carpetas; si no, copia | los hooks siempre usan Git Bash; PowerShell y cmd solo sirven para lanzar el instalador |
| macOS | bash 5 (`brew install bash`), el primero en PATH | enlaces simbólicos | el bash 3.2 que trae macOS no es compatible |

La puerta ejecuta sus comprobaciones en Docker en los tres sistemas: tiene que haber un motor de
Docker en marcha.

### 2.3 Actualizar la suite en esta máquina

Descomprime la nueva versión de la suite y luego:

```bash
git actualizar-suite --status     # solo informa de lo que cambiaría
git actualizar-suite              # reconstruye las imágenes, reapunta cada repositorio y vuelve a ejecutar la configuración
```

`git actualizar-suite` también acepta `--langs "java python"`, `--lazy` y `--yes`. El primer commit
de cada repositorio reinstala sus herramientas. Ejecuta `git ia --actualizar` por ti: los ficheros
propios de la suite (skills, subagentes, este manual) se reescriben, y tu `AGENTS.md`, `CLAUDE.md`,
`knowledge/` y `dev_documents/` nunca se tocan. Detalles: [GIT-COMMANDS.md sección 4](GIT-COMMANDS.md#4-global-commands-any-folder).

### 2.4 Después de una actualización

```bash
git repo-files -n                 # lista los ficheros estándar que faltan (no escribe nada)
git arbol                         # el árbol de ramas y lo que está atrasado
```

Un repositorio creado antes del modelo 7.x puede seguir empezando en `master`. La suite trata
`master`, `main` y `develop` como nombres protegidos, fuera del modelo, y no renombra nada. Conserva
el nombre, o decide el cambio de nombre con la persona humana que es dueña del repositorio.

Las ramas del modelo 2.0 antiguo (`feature/<HU>.<TR>`) están fuera del modelo: ver la sección de
migración de [GIT-WORKFLOW.md](GIT-WORKFLOW.md#migración-desde-el-modelo-20-featurehutr).

## 3. Flujos de ramas

Cada flujo de abajo es una secuencia de alias de git. Cada paso indica quién lo ejecuta: cualquiera,
el líder (la sesión principal del agente o una persona) o el humano.

### 3.1 El árbol

```text
develop
└─ 7.1.1/ORIGINAL                    versión (siempre es un padre)
   └─ 7.1.1/188858/ORIGINAL          orden de trabajo (OT)
      ├─ 7.1.1/188858/login          rama final: una tarea
      └─ 7.1.1/188858/bank/ORIGINAL  una rama con hijos
         └─ 7.1.1/188858/bank/bugfix
```

Una rama con hijos termina en `ORIGINAL`; cualquier otra rama es final. Las ramas finales se
rebasan sobre su `ORIGINAL`; las ramas `ORIGINAL` fusionan su padre y nunca se rebasan, porque
otros construyen sobre ellas. El modelo está en [GIT-WORKFLOW.md](GIT-WORKFLOW.md#modelo-de-ramas).

### 3.2 Árbol de versión (humano)

Una versión nueva se crea desde `develop` con su número de versión, o con `patch`, `minor` o
`major` (la siguiente después de la etiqueta más alta, del árbol de versión o de `VERSION`):

```bash
git checkout develop
git np 7.1.1            # 7.1.1/ORIGINAL, con el commit chore(version): 7.1.1
```

### 3.3 Orden de trabajo, OT (líder)

Una OT se crea desde el `ORIGINAL` de su versión. Su nombre son solo letras y dígitos:

```bash
git checkout 7.1.1/ORIGINAL
git np 188858           # 7.1.1/188858/ORIGINAL
```

Un requisito bajo una OT es un nivel de padre más, creado de la misma forma:

```bash
git checkout 7.1.1/188858/ORIGINAL
git np RF001            # 7.1.1/188858/RF001/ORIGINAL
```

Para planificar un árbol entero de una vez, descríbelo por la entrada estándar. La sangría significa
"hijo de la línea de arriba". `-n` solo muestra el plan, y no se crea nada:

```bash
printf '7.1.1\n  188858\n    login\n    bank/\n      bugfix\n' | git es -n
printf '7.1.1\n  188858\n    login\n    bank/\n      bugfix\n' | git es
```

Las ramas existentes solo se comprueban, nunca se recrean. Sintaxis completa: [GIT-COMMANDS.md sección 5](GIT-COMMANDS.md#git-estructura--git-es).

### 3.4 Rama final: una tarea (desarrollador)

El desarrollador trabaja en su propia rama final, creada desde el `ORIGINAL` de su OT o requisito.
En un worktree de agente el `ORIGINAL` está extraído en otro sitio, así que hace falta `--from`:

```bash
git nr login --from 7.1.1/188858/RF001/ORIGINAL   # 7.1.1/188858/RF001/login
# editar, y después:
git add -A && git commit -m "feat(login): add certificate login"
git subir                                         # rebase sobre el ORIGINAL y push
```

`git subir` rebasa una rama final sobre su `ORIGINAL` y la envía con
`--force-with-lease`. Úsalo en lugar de `git pull`, y siempre que un push diga que la rama va por
detrás de su padre. Reglas de commit: [GIT-WORKFLOW.md](GIT-WORKFLOW.md#comandos-alias-de-git).

### 3.5 Bucle de corrección (desarrollador)

El trabajo continúa en la misma rama final hasta que el revisor y la puerta de calidad lo aceptan:

```bash
git arbol                        # dónde estoy, y qué está atrasado
git encoding --fix               # solo cuando un commit se paró con ENCODING; luego revisa git diff
git commit -m "fix(login): accept expired certificates"
git subir                        # después de que el padre se haya movido
```

Cuando una tarea resulta necesitar subtareas, la rama final pasa primero a ser padre. Sus propios
commits se conservan, y las subtareas se crean bajo el `ORIGINAL` nuevo:

```bash
git checkout 7.1.1/188858/RF001/bank
git convertir-padre              # 7.1.1/188858/RF001/bank/ORIGINAL
git nr bugfix                    # 7.1.1/188858/RF001/bank/bugfix
git nr payments
```

`git convertir-padre` renombra una rama compartida, así que en origin borra y vuelve a subir; pide
confirmación antes. Es decisión del humano: ver [GIT-COMMANDS.md](GIT-COMMANDS.md#git-convertir-padre).

### 3.6 Integrar (líder)

`git integra` sube una rama terminada un nivel. Una rama final entra en su `ORIGINAL`; un
`ORIGINAL` entra en su padre cuando todos sus hijos están dentro:

```bash
git checkout 7.1.1/188858/RF001/login
git subir
git integra -m "feat(login): add certificate login" -m "Why: certificate login for the OT."
git checkout 7.1.1/188858/RF001/ORIGINAL   # el requisito sube cuando están sus hijos
git integra -m "feat(login): requirement RF001 login" -m "Why: all tasks of RF001 are in."
```

Antes de integrar, comprueba el flujo de la copia de trabajo frente al destino: la línea `"flow"` en
`.quality-rules.json` debe ser igual al flujo del `ORIGINAL` de destino. Después de integrar, con el
flujo `squash`, el commit debe tener un solo padre y el cuerpo debe mostrar `Commits:`, `Files:` y
`Refs:`:

```bash
grep '"flow"' .quality-rules.json
git log -1 --format='%P' 7.1.1/188858/RF001/ORIGINAL     # un hash
git log -1 --format=%B 7.1.1/188858/RF001/ORIGINAL       # Commits:, Files:, Refs:
```

Si una comprobación falla, no hagas push: informa a la persona humana. El asunto se convierte en una
línea de `CHANGELOG.md`, así que escríbelo para el lector. `--force` omite la comprobación de hijos y
es solo para el humano. Reglas completas: [GIT-COMMANDS.md sección 6](GIT-COMMANDS.md#6-sync-and-integrate) y
la skill `branch-workflow`.

### 3.7 Copia de prueba de una versión (líder)

Para probar una copia de una versión (un SNAPSHOT o un candidato a release) que vive aparte del
árbol principal, usa `git nv`. Previsualiza primero con `-n`:

```bash
git nv 7.1.1-SNAPSHOT --from 7.1.1/188858/ORIGINAL -n
git nv 7.1.1-SNAPSHOT --from 7.1.1/188858/ORIGINAL
```

El árbol nuevo conserva las ramas por debajo de la elegida, bajo la versión nueva. El árbol original
no se toca, y cada árbol se publica por separado. Detalles: [GIT-COMMANDS.md sección 5](GIT-COMMANDS.md#git-nueva-version--git-nv).

### 3.8 Sandbox TESTING (cualquiera)

Para probar varias ramas juntas antes de integrar cualquiera de ellas, construye un sandbox. Se
hace desde el `ORIGINAL` con las ramas que nombres fusionadas, y un commit marcador registra cuáles son:

```bash
git testing crear 7.1.1/188858/login 7.1.1/188858/menu
git testing estado               # las fuentes, y los commits hechos en TESTING
git testing repartir --map 3f2a1c9=7.1.1/188858/login   # envía un commit a la rama a la que pertenece
```

Haces commit en `TESTING` como siempre. `repartir` va commit a commit (o responde con `--map`) y hace
`cherry-pick` de cada uno sobre la rama que elijas. Nada se envía. Para recoger cambios nuevos de las
fuentes, ejecuta `git testing crear <las mismas ramas> --recrear`; se rechaza mientras haya commits
sin repartir, salvo que se dé `--force`.

`TESTING` nunca puede fusionarse, rebasarse, integrarse ni enviarse a una rama `ORIGINAL` o `RELEASE`:
esos comandos se rechazan. Al publicar la versión se borra, o se aparta como `unmerged/...` cuando
quedan commits sin repartir. Detalles: [GIT-COMMANDS.md sección 6](GIT-COMMANDS.md#git-testing).

### 3.9 Publicación de una OT (líder)

Una OT se publica cuando cada una de sus tareas está integrada en el `ORIGINAL` de la OT y el
`ORIGINAL` de la OT está integrado en su versión (sección 3.6). La punta de la OT se guarda bajo la
referencia de git `refs/ot/<version>/<ot>`. Las etiquetas están reservadas para números de versión,
así que una OT nunca recibe una etiqueta propia.

### 3.10 Publicación de una versión (humano)

Una versión se publica cuando todas sus OT están integradas en `<version>/ORIGINAL`. Se publica desde
un HEAD separado en la punta de la versión: los alias ejecutan los scripts de la rama que está
extraída, así que la publicación no debe ejecutarse desde una rama propia.

```bash
git arbol                                   # ¿todas las OT integradas?
git switch --detach 7.1.1/ORIGINAL          # la punta de la versión, separada
git changelog                               # vista previa: cambios, consejo semver, comprobaciones; no cambia nada
git release --version 7.1.1                 # 7.1.1/RELEASE: VERSION, CHANGELOG.md, insignia del README; subida
```

`git release` aparta las ramas que nunca se integraron como `unmerged/<name>`, escribe los commits de
versión en `7.1.1/RELEASE`, lo sube y borra el resto del árbol. Si un paso falla, corrígelo y ejecuta
el mismo comando otra vez: continúa donde se quedó.

Revisa la publicación antes de hacerla pública. Es una rama, así que la revisión es un commit:

```bash
git switch 7.1.1/RELEASE
git show --stat HEAD~2..HEAD                # los commits de la publicación
# edita CHANGELOG.md (redacción, orden, líneas relacionadas), y después:
git commit -am "docs(changelog): review"
```

Publicar es el paso del humano:

```bash
git publicar --version 7.1.1                # fusiona en develop, etiqueta 7.1.1, sube, borra RELEASE
git limpiar-unmerged -n                     # después: vista previa de la limpieza del archivo
```

`git publicar` fusiona `7.1.1/RELEASE` en `develop`, la etiqueta con el número de versión, sube
`develop` y la etiqueta, y borra la rama de publicación. Si `develop` se movió desde que se preparó
la publicación, lo indica: fusiona `develop` en la publicación, revisa y publica de nuevo. La entrada
de `CHANGELOG.md` se construye con los asuntos integrados, así que escríbelos para el lector. Detalles:
[GIT-WORKFLOW.md, sección de publicaciones](GIT-WORKFLOW.md#cerrar-una-versión-git-release-publicación-de-versión-y-git-publicar).

Cuando `branches.delivery` es `pr` (el valor por defecto `auto` lo elige si el remoto tiene proveedor
de forja y `gh` tiene la sesión iniciada), `git publicar --version 7.1.1` no toca `develop`: abre una
pull request de `7.1.1/RELEASE` a `develop` e imprime el siguiente comando. Cuando la pull request
está fusionada, o sus comprobaciones en verde, el humano la completa:

```bash
git publicar --version 7.1.1 --completar    # deja la versión en develop tras la pull request
git publicar --main                         # más tarde: lleva main a la última versión publicada
```

`--main` solo mueve `main` a una etiqueta de versión que esté en `develop`. Los dos pasos son del
humano. Detalles: [GIT-COMMANDS.md, sección 7](GIT-COMMANDS.md#git-publicar).

### 3.11 Varias versiones: git combinar (humano)

Cada árbol de versión se publica primero por separado (`git release --version <v>`). Con dos o más
ramas `RELEASE`, `git publicar` necesita `--version` y publica una a una. Para publicar varias como
una sola, únelas antes:

```bash
git combinar --incluir 7.1.1,7.1.2-rc.1 --version 7.1.2 --yes
git publicar --version 7.1.2
```

`git combinar` pregunta sí o no por cada publicación, fusiona `develop` en las publicaciones como un
commit temporal, y construye el resultado desde `develop`, un commit squash por publicación con solo
sus cambios. Las ramas unidas se conservan como `unmerged/<v>/RELEASE`. El plan lista cada cambio de
nombre, también en origin, antes de preguntar. Todo se hace antes en un worktree temporal y las ramas
locales se mueven juntas; origin recibe un único push atómico. Un conflicto lo detiene sin cambiar nada.
Detalles: [GIT-COMMANDS.md sección 7](GIT-COMMANDS.md#git-combinar).

### 3.12 Ordenar el archivo (líder)

Las ramas archivadas (`unmerged/...`) se acumulan tras las publicaciones. `git limpiar-unmerged` las
clasifica y borra solo las ya integradas o sustituidas; lo pendiente nunca se borra:

```bash
git limpiar-unmerged -n          # vista previa: integradas, sustituidas o pendientes; no cambia nada
git limpiar-unmerged             # borra las integradas y las sustituidas, en local y en origin
```

Una rama borrada imprime su último commit, así que `git branch <branch> <sha>` la restaura. Detalles:
[GIT-COMMANDS.md sección 7](GIT-COMMANDS.md#git-limpiar-unmerged).

### 3.13 Ramas especiales (6.0.0)

Algunas ramas tienen nombres reservados: `MIGRATION` bajo una versión, `ATTEMPT-<n>` bajo una tarea,
`REVIEW-<task>`, `QUARANTINE-<task>` y `CHECKPOINT-<task>` junto a una tarea, y `SPIKE` bajo un
nodo. `git np`, `git nr` y `git es` rechazan estos nombres y señalan el comando que los crea. Un tipo
puesto a `false` en `branches.special` de [QUALITY-RULES.md](QUALITY-RULES.md) libera su nombre. La
referencia de cada comando está en [GIT-COMMANDS.md sección 5](GIT-COMMANDS.md#5-branches).

- **MIGRATION (humano).** `git migracion` crea `<version>/MIGRATION`, lo mismo que
  `git np <version> --migracion`. Mientras una versión tenga un `MIGRATION` abierto, local o solo en
  origin, no se puede crear nada más en ella. `git arbol` lo advierte.

- **ATTEMPT (líder).** Varios intentos de la misma tarea, cada uno en su propio worktree:

  ```bash
  git intentos login 3           # tres ramas ATTEMPT de la tarea
  git elegir login               # ordena los intentos; el humano confirma la elección
  ```

- **REVIEW (revisor, autor).** Una rama de revisión de una tarea, para aplicar o descartar los
  cambios del revisor:

  ```bash
  git revision login                  # REVIEW-login, junto a la tarea
  git revision login --aplicar        # aplica la revisión; --aplicar <c...> toma los commits elegidos
  git revision login --descartar      # la descarta
  ```

- **QUARANTINE (trabajador externo; líder o humano).** El trabajo de un modelo externo, a través del
  gateway, va a una rama de cuarentena y nunca directamente a la tarea. El código y los datos
  regulados nunca van a modelos externos: solo a modelos locales o a endpoints de pago que no
  entrenan con los prompts.

  ```bash
  git cuarentena login                # QUARANTINE-login: el trabajo externo, para revisar
  git aceptar 3f2a1c9 --a 7.1.1/188858/login   # cherry-pick de un commit revisado, con Reviewed-by:
  git cuarentena login --borrar       # borra la cuarentena cuando ya no hace falta
  ```

- **CHECKPOINT (cualquier agente).** Puntos de guardado locales mientras trabajas. Nunca se suben:

  ```bash
  git checkpoint "before the refactor"
  git checkpoint --lista              # los puntos de guardado
  git checkpoint --volver 2           # vuelve al segundo
  ```

- **SPIKE (cualquiera).** Una exploración desechable bajo un nodo. Los commits pueden llevarse de un
  SPIKE a una tarea con `--llevar`:

  ```bash
  git spike                           # <node>/SPIKE
  git spike --llevar 7.1.1/188858/SPIKE 7.1.1/188858/login
  ```

Los comandos de arriba los describe la referencia de la API de la suite ([../API.md](../API.md)
sección 4), que lista los alias y su versión. Compruébalos con `git ayuda <command>` antes de
depender de ellos en un script.

- **FORMAT (humano).** Una limpieza de base: las puertas de su commit y su push juzgan ficheros
  enteros (`QS_GATE_SCOPE=full`), no solo las líneas cambiadas, así que el formateador puede tocar
  cualquier línea. Los demás tipos conservan el alcance por defecto (los fragmentos cambiados).

#### Alcance de la puerta: fragmentos cambiados o ficheros enteros

Por defecto la puerta formatea y juzga solo las líneas cambiadas desde `HEAD`, así que los hallazgos
antiguos de un fichero que tocas no te bloquean. Usa el alcance de fichero entero cuando haya que
dejarlo limpio de una vez, por ejemplo en una limpieza de base o una rama FORMAT:

```bash
bash scripts/qs-run.sh --full src/app.sh     # igual que QS_GATE_SCOPE=full bash scripts/qs-run.sh src/app.sh
```

Ese alcance es más lento e informa de todos los hallazgos antiguos del fichero; resérvalo para
limpiezas, no para un commit normal.

### 3.14 El flujo de merge (obsoleto)

Los repositorios creados antes del flujo squash pueden tener `"flow": "merge"` en `branches` de
`.quality-rules.json`. Ese flujo está obsoleto: el flujo squash es el predeterminado y el que describe
este manual. Comprueba el flujo antes de integrar (sección 3.6). La migración de ramas antiguas y la
diferencia entre los dos flujos están en [GIT-WORKFLOW.md](GIT-WORKFLOW.md#configuración-quality-rulesjson---branches).
