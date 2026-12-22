# FAQ

<!-- Convention: informal; questions grouped by topic. -->

Soluciones a los mensajes de error: [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Usar la puerta

### ¿Qué necesito en mi máquina?

Git y Docker. Los formateadores y linters viven en la imagen; los proyectos no necesitan nada.

### ¿Por qué el primer commit es lento?

Instala las herramientas de los lenguajes del repositorio en la imagen compartida (red, unos
minutos, una vez por máquina y lenguaje). Los commits siguientes tardan segundos. `git actualizar-suite
--status` muestra qué está instalado.

### ¿Hay que commitear AGENTS.md, CLAUDE.md o `.claude/`?

No. Son herramientas personales con la ruta de la suite en tu máquina; `git ia` los mantiene en
`.gitignore` y los saca del índice si se habían commiteado. Cada clon que use agentes ejecuta
`git ia` una vez.

### ¿Qué comandos git hay?

`git ayuda` muestra el manual; `git ayuda <comando>` muestra un comando
([docs/GIT-COMMANDS.md](docs/GIT-COMMANDS.md)).

### ¿Puedo saltarme las comprobaciones una vez?

`git commit --no-verify` / `git push --no-verify`. La CI (`scripts/ci-check.sh`) sigue comprobando.

### ¿Dónde veo lo que ha pasado?

`.git/quality-suite/quality-suite.log` en el repositorio (una línea por fichero y herramienta);
`QUALITY_LOG_LEVEL=DEBUG git commit ...` muestra todo. Instalaciones de herramientas:
`~/.config/code-quality-suite/install.log`.

### ¿Cómo cambio una regla o apago una herramienta?

Edita `.quality-rules.json` en la raíz del repositorio; el siguiente commit lo aplica y deja
constancia del cambio ([docs/QUALITY-RULES.md](docs/QUALITY-RULES.md)).

## Codificación

### El commit se detiene con `ENCODING`. ¿Qué ha pasado?

Un editor guardo un fichero con otra codificación (Windows-1252 / ANSI), o abrió un fichero UTF-8
como Windows-1252 y lo volvió a guardar (los acentos como `ó` se convierten en dos caracteres
raros). El mensaje lista cada fichero con la línea y el texto correcto. Repara y vuelve a hacer
commit:

```bash
git encoding --fix src/main/java/com/example/Login.java     # or: git encoding --fix   (every changed file)
git diff                                               # check the repair
git add -A && git commit
```

### ¿Cómo evito que VS Code lo haga?

Configuración (JSON): `"files.encoding": "utf8"` y `"files.autoGuessEncoding": false`. Para un
fichero ya dañado: la codificación de la barra de estado -> *Reopen with Encoding* -> la real ->
*Save with Encoding* -> UTF-8.

### Un fichero debe seguir en ISO-8859-1. ¿Puede?

Si: `"encoding": {"by_glob": {"legacy/**/*.properties": "iso-8859-1"}}`. Se comprueba contra esa
codificación y los formateadores nunca lo reescriben.

## Commits y ramas

### ¿Por qué se rechaza mi mensaje de commit?

Conventional Commits, solo ASCII, asunto de hasta 50 caracteres: `fix(login): check expired
certificate`. El hook muestra una versión ASCII de un mensaje con acentos.

### ¿En qué versión estoy trabajando?

`cat VERSION` en cualquier rama de un árbol de versión. La insignia del README muestra el último
release.

### ¿Cómo empiezo la siguiente versión?

`git checkout develop && git np patch` (o `minor`, `major`): el siguiente semver tras la etiqueta
más alta, el árbol de versiones o `VERSION`.

### ¿Cómo hago una copia de prueba de una versión (SNAPSHOT)?

`git nv 6.22.6-SNAPSHOT --from 6.22.6/188858/ORIGINAL`: un árbol nuevo junto al original, con
copias de las ramas por debajo de la elegida ([docs/GIT-WORKFLOW.md](docs/GIT-WORKFLOW.md)).

### ¿Cómo libero una versión?

`git changelog` (vista previa), `git release` (rama RELEASE con CHANGELOG.md y la insignia; revísala),
`git publicar` (en develop). Con varias ramas RELEASE: `git publicar --version <v>`, o `git combinar`
antes.

### ¿Por qué `git subir` da conflicto en `VERSION` o `pom.xml`?

El driver de fusión `qs-version` resuelve esas líneas (la rama conserva su versión). Si falta, vuelve
a ejecutar `git instalar` en el repositorio.

## Agentes de IA

### ¿Pueden los agentes de IA trabajar con código regulado?

Solo mediante modelos locales (`role-local`, Ollama) o endpoints de pago que no entrenan con los
prompts. Los niveles gratuitos son para código público o inventado (la demo). Ver [SECURITY.md](SECURITY.md).

### ¿Necesito Claude Code?

No. La puerta comprueba a cualquier autor. Claude Code (planes de pago), OpenCode (cualquier rol de
la pasarela), Codex o Gemini/Antigravity CLI pueden usar los ficheros de agentes
([docs/AI-SETUP.md](docs/AI-SETUP.md)).

## Actualizaciones

### ¿Cómo actualizo la suite?

Sustituye la carpeta y ejecuta `git actualizar-suite` ([INSTALL.md](INSTALL.md), sección 6).
