# Desarrollo

<!-- Convention: contributing.md guides (https://contributing.md/). -->

Cómo trabajar en la propia suite. Usar la suite en un proyecto: [INSTALL.md](INSTALL.md).

## 1. Entorno

- bash, git 2.38+, Python 3.12+ (el motor es Python 3 puro, biblioteca estándar + PyYAML).
- Docker, solo para construir y probar la imagen real; las pruebas usan un `docker` falso.
- Ajustes de VS Code para este repositorio (UTF-8, LF):

```json
{ "files.encoding": "utf8", "files.autoGuessEncoding": false, "files.eol": "\n" }
```

## 2. Estructura

```text
code-quality-suite/
├── VERSION · CHANGELOG.md · Dockerfile (base: engine + installer)
├── bootstrap.sh/.bat/.ps1/.command · install.sh
├── engine/      qs.py (CLI) · policy (encoding, mojibake, commit/branch policy) · registry · runner
│                rules · writers · builtin checks · semver · maven (versions in pom.xml)
│                changelog (Common Changelog) · repofiles (standard files: checks + generator)
├── registry/    src/*.py (catalog: languages, tools, installs) -> registry.json (generated)
├── schema/      quality-rules.schema.json (generated)
├── install/     qs-install (apt / pip / npm / releases / scripts, at image build time)
├── config/      base rules per tool (checkstyle, pmd, clang, sql, web, ...)
├── hooks/       pre-commit · pre-push · commit-msg · prepare-commit-msg · branch guards
├── scripts/     git-rama (branch, version and release aliases) · git-flow-lib · merge-version
│                qs-docker-lib · ensure-langs · build-image · qs-update · qs-run · ci-check · ai-*
├── git-integration/  setup-global (git clonar, git actualizar-suite, clone template)
├── ai-template/ AGENTS.md · skills · Claude Code / OpenCode agents · knowledge/
├── ai-stack/    docker compose: LiteLLM + Postgres, FreeLLMAPI, Ollama
├── tools/       gen.py (registry, schema, LANGUAGES.md) · check-versions.py
├── tests/       unit/ · hooks/ (end to end, fake docker) · noclash/ (fix and check agree)
└── docs/        reference guides (see README.md)
```

## 3. Pruebas

```bash
python3 tests/unit/test_engine.py           # engine: policy, encoding, mojibake, rules, writers (seconds)
bash tests/hooks/run.sh                     # install + every hook and git alias, fake docker (~5 min)
python3 tools/gen.py --check                # the generated files match the catalog
python3 tests/noclash/run.py                # formatters and linters agree (needs the tools: real image)
HOOK_JOBS=4 bash tests/hooks/run.sh         # the same, four cases at once
HOOK_PART=2/3 bash tests/hooks/run.sh       # only one part, to split the cases between machines
QS_TEST_DEBUG=1 bash tests/hooks/run.sh     # the same with set -x
```

`tests/hooks/fake-docker` implementa los comandos de docker que usa la suite y ejecuta el motor en
el anfitrión con las rutas del contenedor reasignadas (`/workspace`, `/qs-state`, `/qs-git`). Las
pruebas de hooks necesitan `ruff`, `sqlfluff`, `shellcheck` y `shfmt` en el anfitrión:

```bash
pip install ruff sqlfluff shellcheck-py shfmt-py
```

Todo cambio mantiene todas las pruebas en verde; un comportamiento nuevo recibe su comprobación en
`tests/hooks/run.sh` (las líneas `ok`/`fail`) o en `tests/unit/test_engine.py`.

## 4. La imagen real

```bash
bash scripts/build-image.sh "$PWD" code-quality-suite:dev            # base only
bash scripts/build-image.sh "$PWD" code-quality-suite:dev java xml   # + a layer of languages
QS_REBUILD=1 bash scripts/build-image.sh "$PWD" code-quality-suite:dev   # after editing the engine or Dockerfile
QUALITY_SUITE_IMAGE=code-quality-suite:dev git commit ...            # use it in a repository
```

`install.sh` elimina las imágenes de versiones anteriores después de construir la actual. Si
cambias entre ramas con ficheros `VERSION` distintos y ejecutas `install.sh` en cada una, define
`QS_KEEP_OLD_IMAGES=1` para que no se borre la imagen de la otra rama (los hooks nunca limpian, y
una versión más nueva nunca se elimina automáticamente). Las construcciones con una etiqueta
propia, como las de arriba, no limpian nada.

## 5. Añadir un lenguaje o una herramienta

1. Descríbela en `registry/src/*.py` (`lang(...)`, `tool(...)`, fuente de instalación fijada a una
   versión, `sha256=` cuando se conozca).
2. `python3 tools/gen.py` regenera `registry/registry.json`, el esquema y `docs/LANGUAGES.md`, y
   valida las referencias cruzadas.
3. Añade un fixture `ok` y otro `bad` en `tests/noclash/` y ejecútalo con la imagen real.
4. `python3 tools/check-versions.py` compara cada versión fijada con la última estable.

## 6. Convenciones

- Código, identificadores y comentarios en inglés; la documentación en español. Comentarios
  mínimos, `why:` para las decisiones no obvias ([docs/CODE_STYLE.md](docs/CODE_STYLE.md)).
- Shell: `set -euo pipefail`, todo entrecomillado, compatible con Git Bash (sin opciones solo de
  GNU sin alternativa), rutas mediante `qs_hostpath` antes de docker.
- El contenedor de análisis se mantiene `--network none --read-only --cap-drop ALL
  --security-opt no-new-privileges`; todo lo que necesite red ocurre al construir la imagen.
- Mensajes de commit: Conventional Commits, ASCII, asunto de hasta 50 caracteres.

## 7. Publicar la suite

```bash
echo 2.6.0 > VERSION
$EDITOR CHANGELOG.md            # new entry on top (Common Changelog), and the README badge
python3 tests/unit/test_engine.py && bash tests/hooks/run.sh && python3 tools/gen.py --check
cd .. && zip -qr code-quality-suite.zip code-quality-suite -x '*/__pycache__/*'
```

Los usuarios actualizan con `git actualizar-suite` ([INSTALL.md](INSTALL.md), sección 6).
