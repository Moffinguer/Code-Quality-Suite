# Code Quality Suite

<!-- qs:version --><a href="CHANGELOG.md"><img alt="version 8.0.0" src="https://img.shields.io/badge/version-8.0.0-blue"></a><!-- /qs:version -->

Puerta de calidad determinista para tus repositorios: en cada **commit** y **push** comprueba la
codificación, da formato y analiza el código, y **bloquea** la operación cuando no cumple las
reglas. No importa quién escriba el código (tú, tu equipo o un agente de IA): no entra en el
repositorio si no pasa. Todo se ejecuta en Docker, sin conexión, en Linux, Windows (Git Bash +
Docker Desktop) y macOS. Encima de la puerta: un modelo de ramas con versiones liberadas (alias de
git), los ficheros estándar del repositorio y una capa para agentes de IA.

> Trabajo en curso: el desarrollo con agentes de IA solo está probado y configurado con Claude Code.
> OpenCode y otros modelos, la pasarela de modelos y la base de datos de ai-stack todavía no
> funcionan.

## Requisitos

- **Git** 2.38 o posterior (Git Bash en Windows) y **Docker** en ejecución.
- Nada más en el repositorio de destino: cada formateador y linter vive en la imagen.
- Red solo la primera vez que se instala un lenguaje (construcción de la imagen).

## Inicio rápido

```bash
# once per machine (the only script you run by hand): unzip the suite somewhere stable, then
bash /c/dev/code-quality-suite/git-integration/setup-global.sh     # git aliases + QS_SUITE

# then everything is git
git iniciar                                  # a new project in this folder (develop, hooks, files, AI files)
git clonar https://git.example/team/app.git  # or: clone a project and set it up
git instalar                                 # or: set up a clone you already have
git add -A && git commit -m "chore: initial project skeleton"   # installs the tools (minutes, once)
git ayuda                                    # the manual of every git command
```

Paso a paso, actualizaciones y desinstalación: [INSTALL.md](INSTALL.md). Todos los comandos:
[docs/GIT-COMMANDS.md](docs/GIT-COMMANDS.md).

## Qué ocurre

```text
git commit
  └─ pre-commit hook
       ├─ encoding of every staged file: UTF-8, no mojibake  ── stops here on a problem
       ├─ detect languages of the staged files (engine, offline)
       ├─ missing tools? → add an image layer (network, once per language)
       └─ docker run --network none --read-only … engine run <files>
            ├─ rules: .quality-rules.json (+ native configs generated from it)
            ├─ per language, in parallel: syntax → mark → format → lint → deep
            ├─ repository checks: secrets, conflict markers, VERSION / CHANGELOG / README badge
            └─ formatted files are re-staged into the same commit; log: .git/quality-suite/
```

`git push` ejecuta el mismo proceso en modo **comprobación** sobre los commits enviados, después
los tests del proyecto y un comando pesado opcional (`QUALITY_HEAVY_CMD="mvn -B verify"`). La CI
ejecuta `scripts/ci-check.sh`.

## Uso diario

| Comando | Hace |
| --- | --- |
| `git ayuda [comando]` | el manual de cada comando git (también se entrega a los agentes de IA como skill) |
| `git commit` / `git push` | la puerta (arriba); saltarla una vez con `--no-verify`, la CI sigue comprobando |
| `git encoding [--fix]` | codificación de los ficheros cambiados; `--fix` repara un guardado con codificación incorrecta |
| `git np patch` | árbol de la siguiente versión desde develop (`6.22.7/ORIGINAL`, VERSION y pom.xml escritos) |
| `git np <ot>` / `git nr <name>` | una rama padre / final bajo el ORIGINAL actual |
| `git subir` / `git integra` | traer el padre / integrar en el padre |
| `git arbol` / `git es` | mostrar el árbol de ramas / crearlo desde stdin |
| `git changelog` → `git release` → `git publicar` | vista previa, preparar `<version>/RELEASE` (CHANGELOG.md, insignia), fusionar en develop |
| `git nv <version> --from <branch>` / `git combinar` | árbol de versión desde cualquier rama / unir varios RELEASE |
| `git repo-files` | crear los ficheros estándar del repositorio que falten |
| `git ia [--actualizar]` | ficheros de agentes de IA (AGENTS.md, skills, subagentes), fuera del repositorio |
| `git actualizar-suite` | actualizar la suite en esta máquina |

Modelo de ramas y releases: [docs/GIT-WORKFLOW.md](docs/GIT-WORKFLOW.md). Fichero de reglas:
[docs/QUALITY-RULES.md](docs/QUALITY-RULES.md).

## Lenguajes principales (extracto de 184)

| Lenguaje | Sintaxis | Formato | Lint (estándar) | Profundo (estricto) |
| --- | --- | --- | --- | --- |
| Java | tree-sitter | google-java-format | Checkstyle, PMD (`--use-version`) | — |
| JSP | integrada `<% %>` | integrado seguro | PMD (reglas JSP) | — |
| PL/SQL | ZPA | integrado seguro | ZPA | — |
| Python | `ast` (versión objetivo) | Ruff format (+imports) | Ruff | mypy |
| JS / TS | parser de TypeScript | Prettier | ESLint | `tsc --noEmit` |
| HTML / CSS / SCSS | — | Prettier | html-validate, Stylelint | — |
| SQL (dialecto) | integrada | SQLFluff | SQLFluff | — |
| XML / JRXML | xmllint | xmllint `--format` | XSD (opt-in) | — |
| Shell | `bash -n` y similares | shfmt | ShellCheck | — |
| YAML | análisis | yamlfmt | yamllint + herramientas del subtipo | — |
| Markdown | — | markdownlint `--fix` | markdownlint | — |

Matriz completa y herramientas opcionales: [docs/LANGUAGES.md](docs/LANGUAGES.md). Versiones
fijadas: [docs/VERSIONS.md](docs/VERSIONS.md).

## Documentación

| Leer | Para |
| --- | --- |
| [INSTALL.md](INSTALL.md) | instalar, actualizar, desinstalar; qué va dónde |
| [docs/GIT-COMMANDS.md](docs/GIT-COMMANDS.md) | el manual de cada comando git: sintaxis, cuándo, quién (`git ayuda`) |
| [DEVELOPMENT.md](DEVELOPMENT.md) | trabajar en la propia suite: tests, catálogo, imagen |
| [ARCHITECTURE.md](ARCHITECTURE.md) | componentes, flujos y decisiones |
| [API.md](API.md) | comandos del motor, variables de los hooks, esquema de reglas, roles de la pasarela |
| [FAQ.md](FAQ.md) · [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | preguntas y soluciones |
| [docs/GIT-WORKFLOW.md](docs/GIT-WORKFLOW.md) | modelo de ramas, versiones, releases |
| [docs/QUALITY-RULES.md](docs/QUALITY-RULES.md) | `.quality-rules.json`, codificación, mensajes de commit |
| [docs/REPO-FILES.md](docs/REPO-FILES.md) | ficheros estándar del repositorio y sus comprobaciones |
| [docs/AI-SETUP.md](docs/AI-SETUP.md) · [docs/AI-DEMO.md](docs/AI-DEMO.md) | agentes de IA sobre la puerta; demo gratuita |
| [docs/SKILLS.md](docs/SKILLS.md) · [docs/KNOWLEDGE-FLYWHEEL.md](docs/KNOWLEDGE-FLYWHEEL.md) | skills y mapa de normas; diseño de la capa de agentes |
| [docs/LOGGING.md](docs/LOGGING.md) · [docs/TESTING.md](docs/TESTING.md) · [docs/CODE_STYLE.md](docs/CODE_STYLE.md) | logs, tests del proyecto, estilo de código |
| [docs/GATEWAY-TOOLS.md](docs/GATEWAY-TOOLS.md) · [docs/PROVIDERS.md](docs/PROVIDERS.md) · [docs/MODELS.md](docs/MODELS.md) | herramientas relacionadas, proveedores de modelos |
| [CHANGELOG.md](CHANGELOG.md) · [ROADMAP.md](ROADMAP.md) | qué ha cambiado, qué viene después |
| [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [SUPPORT.md](SUPPORT.md) | contribuir, seguridad, soporte |

## Limitaciones

- JSP recibe las reglas JSP de PMD y PL/SQL recibe ZPA, pero no existe formateador para ninguno de
  los dos (el formateador integrado seguro solo corrige espacios). 17 lenguajes de nicho solo
  mantienen las comprobaciones integradas.
- Los analizadores de proyecto completo (Clippy, golangci-lint, tsc, PHPStan, clang-tidy) necesitan
  las dependencias del proyecto dentro del contenedor; sin conexión se omiten con un aviso en lugar
  de fallar.
- La preparación parcial funciona: los cambios no preparados se apartan durante la comprobación y
  se restauran; si el formateador toca líneas justo al lado, el commit se detiene y no cambia nada.
- Las descargas de herramientas están fijadas por versión; los checksums se pueden fijar en
  `registry/src` (`sha256=`).

## Licencia

<!-- qs:fill: the license of the suite (see LICENSE) -->
Ver [LICENSE](LICENSE).
