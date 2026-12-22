# Instalación

<!-- Convention: GNU Coding Standards (https://www.gnu.org/prep/standards/), install section. -->

Todo lo de aquí es copiar y pegar en Git Bash (Windows) o en cualquier bash. La carpeta de la
suite se llama `/c/dev/code-quality-suite` abajo; usa la tuya.

## 1. Requisitos

| Herramienta | Versión | Comprobar |
| --- | --- | --- |
| Git | 2.38 o posterior (Git for Windows en Windows) | `git --version` |
| Docker | Docker Desktop (Windows, macOS) o Docker Engine (Linux), en ejecución | `docker info` |
| Disco | unos 2 GB para la imagen base, más las herramientas de cada lenguaje | |

Opcional: Modo de desarrollador en Windows (Configuración > Sistema > Para programadores), para que
los hooks puedan ser enlaces simbólicos; sin el, cada repositorio recibe stubs de una línea que
funcionan igual.

No hace falta nada en los repositorios: ni JDK para los linters, ni Node, ni Python. La red se usa
solo cuando un lenguaje se instala por primera vez.

## 2. Una vez por máquina: el único script que se ejecuta a mano

```bash
mkdir -p /c/dev && cd /c/dev
unzip ~/Downloads/code-quality-suite.zip            # creates /c/dev/code-quality-suite
bash /c/dev/code-quality-suite/git-integration/setup-global.sh
```

A partir de ahí todo es un comando git, en cualquier carpeta:

| Alias | Hace |
| --- | --- |
| `git iniciar [carpeta]` | un proyecto nuevo: `git init` (rama `develop`), hooks, ficheros estándar, ficheros de agentes de IA |
| `git clonar <url> [carpeta]` | clonar un proyecto y prepararlo |
| `git instalar [repo]` | preparar un clon que ya tienes |
| `git ia [--actualizar]` | ficheros de agentes de IA, fuera del repositorio |
| `git ayuda [comando]` | el manual de cada comando git ([docs/GIT-COMMANDS.md](docs/GIT-COMMANDS.md)) |
| `git actualizar-suite` | actualización limpia tras descomprimir una versión nueva (sección 6) |

También define `QS_SUITE` con la carpeta de la suite (en `~/.bashrc`, y en Windows para PowerShell
y cmd: abre una terminal nueva), y una plantilla de clonado: los repositorios clonados a partir de
ahora instalan los hooks por si solos en su primer commit (`setup-global.sh --on-clone` hace que un
`git clone` normal lo ofrezca de inmediato). Vuelve a ejecutarlo si mueves la carpeta de la suite.

## 3. Cada repositorio

| Situación | Comando |
| --- | --- |
| un proyecto nuevo (carpeta vacía) | `git iniciar` (`--sin-ia` sin los ficheros de IA, `--remoto <url>` añade origin) |
| clonar uno nuevo | `git clonar https://git.example/team/app.git` |
| un clon que ya tienes | `cd /path/to/repo && git instalar` |
| ficheros de agentes de IA (Claude Code, OpenCode...) | `git ia` |
| solo los hooks, nada preinstalado | `bash "$QS_SUITE/install.sh" /path/to/repo` |
| cmd / PowerShell de Windows | `bootstrap.bat <git-url\|path> [dest]` / `.\bootstrap.ps1 ...` |

Cada una de estas acciones termina construyendo la imagen de esta versión de la suite y borrando
después las imágenes y los contenedores parados de las versiones **anteriores** (vuelve el espacio
en disco; la sección 6 tiene los detalles). `QS_KEEP_OLD_IMAGES=1` lo evita.

`bootstrap` gestiona el bloque de `.gitattributes` (finales de línea LF), instala los hooks y
preinstala las herramientas de los lenguajes que ya están en el repositorio, preguntando una vez
por las versiones que el proyecto no revela. `install.sh` instala los hooks y deja las herramientas
para el primer commit. Ambos son idempotentes: ejecútalos de nuevo cuando quieras.

Los dos también crean los **ficheros estándar del repositorio que falten** (README, CHANGELOG,
VERSION, CONTRIBUTING, ... DEVELOPMENT), rellenados desde el historial de git y `pom.xml`, y nunca
sobrescriben uno existente. Revísalos y haz commit:

```bash
git status --short                      # the new files
git add -A && git commit -m "docs: repository files"
```

`QS_REPO_FILES=0 bash "$QS_SUITE/install.sh" <repo>` los omite; `git repo-files` los crea más tarde
([docs/REPO-FILES.md](docs/REPO-FILES.md)).

**Los ficheros de agentes de IA quedan fuera del repositorio.** `git ia` (ejecutado por `git iniciar`)
escribe un bloque en `.gitignore` para `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `opencode.json`,
`.agents/`, `.claude/`, `.gemini/`, `.opencode/`, `knowledge/` y `.quality-rules.json`: son
herramientas personales, y contienen la ruta de la suite en tu máquina. Si alguno ya se había
commiteado, `git ia` lo saca del índice (se queda en disco); haz commit de ese cambio. Cada clon
que use agentes ejecuta `git ia` una vez; `git actualizar-suite` los refresca (`git ia --actualizar`).

Comprueba que ha funcionado:

```bash
git encoding                            # "encoding OK" (or the files to fix)
git commit --allow-empty -m "chore: check the hooks"   # the hooks run; nothing to analyse
git actualizar-suite --status           # image, languages installed, repositories
```

## 4. Qué se instala y dónde

```text
~/.config/code-quality-suite/              (Windows: %USERPROFILE%\.config\code-quality-suite)
├── hooks/        the 7 hooks, ONE copy for the whole machine
├── repos.list    repositories that use them (for updates)
├── image.lock    machine-wide lock while the image changes
└── install.log   the last tools installation

<repo>/.git/hooks/pre-commit  ->  ~/.config/code-quality-suite/hooks/pre-commit   (symbolic link, x7)
<repo>/.git/hooks/quality-suite.env   this repository's settings (suite folder, versions)
<repo>/.git/info/attributes           merge driver for VERSION / pom.xml / package.json
<repo>/.git/quality-suite/            log, generated configs, policy, release notes
<repo>/.quality-rules.json            the rules; created on the first commit, git-ignored
<repo>/AGENTS.md, .claude/, .agents/  AI agent files (git ia), git-ignored

Docker image code-quality-suite:<version>   ONE for every repository; tools added per language
```

Los hooks comunes solo localizan la carpeta de la suite y ejecutan sus hooks, así la lógica vive en
un único sitio. `QS_HOOK_LINKS=0` fuerza la forma de stub (por ejemplo, repositorios en una unidad
de red).

## 5. Los primeros commits

Cada comprobación se ejecuta en un contenedor desechable (`--rm`, sin red, de solo lectura) a partir
de la imagen compartida.

| Cuando | Que ocurre |
| --- | --- |
| primer commit de la máquina (repo A: Java + CSS) | construye la imagen base, añade una capa con las herramientas de Java y CSS (red, una vez) |
| primer commit en el repo B (Python + C) | misma imagen: añade una capa solo con Python y C |
| el repo A añade después un fichero Python | nada que instalar: Python ya está en la imagen |
| dos repositorios se instalan a la vez | uno espera al otro (cerrojo de la máquina), y luego instala solo lo que aún falta |

El primer commit con un lenguaje nuevo tarda unos minutos; después, un commit tarda segundos.

## 6. Actualizar la suite

```bash
rm -rf /c/dev/code-quality-suite
unzip ~/Downloads/code-quality-suite.zip -d /c/dev      # the new version, same place
git actualizar-suite                                    # = bash /c/dev/code-quality-suite/scripts/qs-update.sh
```

`git actualizar-suite` pregunta una vez y después elimina los contenedores parados de la suite y las
imágenes de **todas las demás** versiones (con sus herramientas), construye la nueva imagen base sin
cache y vuelve a apuntar cada repositorio de `repos.list` y la configuración global de git a la
carpeta. El primer commit de cada repositorio reinstala entonces las herramientas de sus lenguajes,
como una primera instalación.

| Opción | Hace |
| --- | --- |
| `--status` | qué está instalado, a dónde apunta cada repositorio, qué eliminaría o conservaría una limpieza |
| `--keep-old` | no elimina ninguna imagen ni contenedor (igual que `QS_KEEP_OLD_IMAGES=1`) |
| `--langs "java css python"` | instala esos lenguajes ahora en lugar de en el siguiente commit |
| `--lazy` | no construye la base ahora; la construye el primer commit |
| `--yes` | sin preguntas |

También vale una carpeta distinta: `bash <new folder>/scripts/qs-update.sh`. Si cambiaste de carpeta
y hiciste commit sin actualizar, nada se rompe: la nueva versión construye su propia imagen bajo
demanda, y los hooks te recuerdan que las imágenes antiguas ocupan disco.

Lo que conserva una actualización: el `.quality-rules.json` de cada repositorio (se añaden claves
nuevas, las tuyas nunca se sobrescriben), `quality-suite.env`, las ramas y los alias (se refrescan),
`repos.list`. Se elimina: las imágenes de las otras versiones y las herramientas que contienen. Se
conserva: los contenedores en ejecución (con su imagen, y con un aviso), las etiquetas que no son
versiones, como `wt-textot` (la salida muestra el comando para eliminarlas) y toda imagen que no sea
de la suite. Nada de los árboles de trabajo cambia.

`install.sh` (también mediante `git instalar`, `git clonar` y los scripts de bootstrap) elimina
también las versiones **anteriores**, pero solo después de que la imagen de esta versión se haya
construido, y conserva una versión más nueva o una que otro repositorio registrado siga usando. Los
hooks nunca limpian. Para conservar todas las imágenes antiguas, define `QS_KEEP_OLD_IMAGES=1` en el
comando.

Lo mismo a mano:

```bash
docker ps -aq --filter label=org.opencontainers.image.title=code-quality-suite --filter status=exited | xargs -r docker rm
docker image ls code-quality-suite --format '{{.Repository}}:{{.Tag}}' | xargs -r docker image rm
bash /c/dev/code-quality-suite/install.sh /path/to/repo     # only if the folder changed
```

## 7. Detras de un proxy

Las descargas de herramientas ocurren en `docker build`. Configura el proxy una vez en Docker
Desktop (Settings > Resources > Proxies) o en `~/.docker/config.json` (`"proxies"`); Docker lo pasa
a las construcciones. Las comprobaciones nunca usan la red.

## 8. Configuración

| Donde | Que |
| --- | --- |
| `<repo>/.quality-rules.json` | reglas, niveles, versiones de lenguajes, codificación, política de commits y ramas ([docs/QUALITY-RULES.md](docs/QUALITY-RULES.md)) |
| `<repo>/.git/hooks/quality-suite.env` | `QUALITY_HEAVY_CMD="mvn -B verify"` (push), respuestas a las preguntas de versión |
| entorno | `QUALITY_LEVEL`, `QUALITY_LOG_LEVEL=DEBUG`, `QS_HOOK_LINKS=0`, `QS_REPO_FILES=0` |

## 9. Desinstalar

Desde un repositorio:

```bash
cd /path/to/repo
for h in pre-commit pre-push prepare-commit-msg commit-msg pre-rebase pre-merge-commit post-checkout post-commit reference-transaction; do rm -f .git/hooks/$h; done
rm -f .git/hooks/quality-suite.env
sed -i '/merge=qs-version/d' .git/info/attributes
sed -i "\|^$(pwd)\$|d" ~/.config/code-quality-suite/repos.list
```

Desde la máquina (después de cada repositorio): elimina las imágenes (sección 6, a mano),
`~/.config/code-quality-suite/` y la carpeta de la suite, la línea `QS_SUITE` de `~/.bashrc`, y los
alias globales:

```bash
for a in clonar iniciar instalar ia ayuda actualizar-suite; do git config --global --unset alias.$a; done
```

## 10. Problemas

| Mensaje | Solución |
| --- | --- |
| `the suite is not at '...' (moved or deleted)` | `git actualizar-suite` desde la carpeta nueva, o `bash <suite>/install.sh <repo>` |
| `Another repository is changing the image; waiting...` | otro commit está instalando herramientas; continúa solo |
| `Images of other suite versions are still on disk` | `git actualizar-suite` las libera (o `bash <suite>/install.sh <repo>` para las antiguas) |
| `WARN: kept code-quality-suite:<v>: container <id> is running` | una comprobación sigue en marcha; ejecuta `git actualizar-suite` de nuevo cuando termine |
| una herramienta no se pudo instalar | `QS_RETRY_FAILED=1 git commit ...` (mientras tanto se ejecutan las comprobaciones integradas) |
| `could not be added to the image` | fallo de la construcción (red, proxy): `~/.config/code-quality-suite/install.log`; el siguiente commit lo reintenta |
| `ENCODING: ... file(s) with encoding problems` | `git encoding --fix <file>`, y luego commit de nuevo ([FAQ.md](FAQ.md)) |

Más: [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).
