# Guía de instalación, configuración y uso

Un sistema completo de desarrollo asistido por IA con control de calidad, construido en capas que
aportan valor cada una por si sola. Orden recomendado: 1 -> CI -> 2 -> 3 -> 4.

## Herramientas utilizadas

| Area | Herramientas |
| ------ | ------- |
| Puerta de calidad | 184 lenguajes; matriz completa en `docs/LANGUAGES.md` (se instalan bajo demanda) |
| Reglas | un fichero editable, `.quality-rules.json` (`docs/QUALITY-RULES.md`) |
| Contenedor base | Docker, Ubuntu 24.04 + Python 3 (solo motor e instalador) |
| Pasarela de modelos | LiteLLM (roles, respaldos, claves, presupuestos) + FreeLLMAPI (pool gratuito) + Ollama (local), `ai-stack/` |
| Agentes de IA | Claude Code (subagentes por rol), Codex CLI, Gemini CLI; Goose como alternativa |

## Capa 1 - Puerta de calidad

Instalación multiplataforma (ver README). Cada lenguaje recibe una comprobación de sintaxis, un
formateador y sus linters, con el nivel de calidad definido en `.quality-rules.json`. La imagen
arranca solo con el motor; las herramientas de cada lenguaje las instala el primer commit que lo
contiene, y las versiones que el proyecto no revela se preguntan una vez.

## Capa 2 - Hooks de Git locales

`pre-commit` formatea y analiza los ficheros preparados y bloquea si falla. `pre-push` verifica el
rango enviado en modo comprobación (solo lectura) más una etapa pesada opcional. `commit-msg` exige
Conventional Commits. `prepare-commit-msg` precarga una plantilla con el manifiesto de ficheros
cambiados. Para un flujo de clonar y listo, usa `git-integration/` (init.templateDir). Los hooks
viven una vez por máquina (`~/.config/code-quality-suite/hooks`, enlazados desde cada repositorio) y
las herramientas en una imagen Docker por versión de la suite, compartida por todos los
repositorios. Instalación en cinco minutos: `docs/QUICKSTART-HOOKS.md`; actualizaciones:
`docs/UPDATING.md`.

## Capa 3 - CI/CD

Integra en cualquier plataforma con `scripts/ci-check.sh`, que analiza solo los ficheros cambiados
del rango de la PR/rama actual, manteniendo rápidos los pipelines. Los hooks locales se pueden
saltar con `--no-verify`; la CI no.

## Capa 4 - Desarrollo asistido por IA

La suite actua como árbitro imparcial: todo código generado por IA debe pasar la misma puerta local
antes de entrar en el repositorio. `scripts/ai-init.sh <repo>` añade los ficheros de agentes
(`AGENTS.md`, skills compartidas, subagentes de Claude Code por rol, el hook de la puerta, el mapa de
normas) y `ai-stack/` ejecuta la pasarela de modelos local. Paso a paso, desde una máquina vacía
hasta una primera OT: `docs/AI-SETUP.md`. Skills y mapa de normas: `docs/SKILLS.md`.

Inventario de modelos para conectar: `docs/PROVIDERS.md` y `docs/MODELS.md`.
