# Entorno de IA: de cero a un primer proyecto

> Trabajo en curso: el desarrollo con agentes de IA solo está probado y configurado con Claude Code.
> OpenCode y otros modelos, el gateway de modelos y la base de datos ai-stack todavía no funcionan.
>
> ¿Aún no tienes créditos de API? `docs/AI-DEMO.md` monta el mismo entorno con todos los roles en claves de API gratuitas.

Pasos mínimos para reproducir el entorno de trabajo con IA en **Windows 11 + Git Bash + Docker
Desktop** (Linux y macOS: los mismos comandos, sin las notas de Windows) y probarlo en un proyecto nuevo de
Java / JSP / HTML / CSS / JS / Markdown. Cada comando es para **Git Bash** salvo que indique
PowerShell. Sustituye `/c/dev` por donde guardes las cosas.

```text
you ──> Claude Code (your Claude subscription; official CLI)
          ├─ subagents by role (.claude/agents): systems-analyst, developer, qa, reviewer, docs-writer...
          ├─ after every edit: hook -> scripts/qs-run.sh -> quality gate (Docker, offline)
          └─ external-worker -> scripts/ai-ask.sh -> LiteLLM gateway  http://localhost:4000
                                                    ├─ Anthropic / OpenAI / Gemini API keys (paid)
                                                    ├─ FreeLLMAPI  :3001  free tiers, public data only
                                                    └─ Ollama      :11434 local, the only target for regulated code
OpenCode and Codex CLI read the same AGENTS.md and .agents/skills (OpenCode also gets the agents).
git commit / git push -> hooks -> the same gate + the branch model (docs/GIT-WORKFLOW.md)
```

## 1. Requisitos previos (una vez por máquina)

| Qué | Por qué | Notas |
| --- | --- | --- |
| Git para Windows (Git Bash) | hooks, scripts, shell de Claude Code | mantén "Git from the command line and also from 3rd-party software" |
| Docker Desktop (backend WSL 2) | la puerta de calidad y el gateway de modelos | en marcha antes de hacer commit |
| Python 3 | `ai-ask.sh` (JSON) | instalador de python.org, "Add python.exe to PATH" |
| Node.js LTS | solo para OpenCode / Codex CLI | la suite en sí no necesita Node en el host |
| Un plan de Claude Pro/Max/Team/Enterprise | Claude Code | las claves de API de otros modelos son opcionales |

Comprobación: `git --version && docker info --format '{{.ServerVersion}}' && python --version`.

## 2. La suite (una vez por máquina)

```bash
mkdir -p /c/dev && cd /c/dev
unzip code-quality-suite.zip                 # or clone your own copy of the suite
cd code-quality-suite
./git-integration/setup-global.sh            # git iniciar / clonar / instalar / ia / ayuda + QS_SUITE
```

La imagen base la construye el primer `bootstrap` (sección 5); las herramientas de cada lenguaje se añaden la
primera vez que un commit lo contiene (red una vez, después sin conexión). La imagen y los hooks se comparten
por todos los repositorios de la máquina; las actualizaciones: `git actualizar-suite` (`INSTALL.md`).

## 3. El gateway de modelos (ai-stack)

Tres ficheros, todos en `ai-stack/`: `.env` (secretos y claves de proveedores), `docker-compose.yml`
(servicios) y `litellm/config.yaml` (modelos, roles y respaldos).

```bash
cd /c/dev/code-quality-suite/ai-stack
cp .env.example .env
# missing secrets (Git Bash ships openssl); keep a LITELLM_MASTER_KEY you already have (sk-...)
sed -i -e "s/^POSTGRES_PASSWORD=change-me$/POSTGRES_PASSWORD=$(openssl rand -hex 16)/" \
       -e "s/^LITELLM_MASTER_KEY=sk-change-me$/LITELLM_MASTER_KEY=sk-$(openssl rand -hex 24)/" \
       -e "s/^LITELLM_SALT_KEY=sk-change-me$/LITELLM_SALT_KEY=sk-$(openssl rand -hex 24)/" .env
```

Pega las claves de tus proveedores en `.env` con exactamente estos nombres (LiteLLM las busca por nombre):
`ANTHROPIC_API_KEY`, `GROQ_API_KEY`, `CEREBRAS_API_KEY`, `GEMINI_API_KEY`, `OPENROUTER_API_KEY`,
`DEEPSEEK_API_KEY`. Deja vacías las que no tengas: sus modelos pasan al siguiente del
rol. Una **clave de API** de Anthropic se factura aparte de tu suscripción de Claude, que solo
funciona dentro de Claude Code. Después:

```bash
docker compose up -d                          # db + litellm
docker compose ps                             # "running"/"healthy" after ~1 minute
curl -s http://localhost:4000/health/liveliness
```

Lo que configura `litellm/config.yaml`:

| Rol (lo que llaman los agentes) | Primer modelo | Respaldos, en orden | Datos permitidos |
| --- | --- | --- | --- |
| `role-lead`, `role-review` | Claude Opus (API) | Claude Sonnet | internal |
| `role-dev` | Claude Sonnet (API) | Claude Haiku | internal |
| `role-intern` | Groq gpt-oss-120b | Cerebras gpt-oss-120b, Gemini Flash, OpenRouter free router, DeepSeek Flash, Claude Haiku | public |
| `role-long` | Gemini Flash (contexto de 1M) | Gemini Flash-Lite, DeepSeek Flash | public |
| `role-local` | Ollama qwen2.5-coder (perfil `local`) | ninguno | regulated |

Un nivel gratuito que responde 429 se aparta un minuto y responde la siguiente entrada. Cambia un modelo o
el orden en ese fichero (o en la interfaz) y reinicia: `docker compose restart litellm`.

**Una clave para tus agentes** (con presupuesto limitado; nunca les des la clave maestra):

```bash
set -a; . ./.env; set +a
curl -s http://localhost:4000/key/generate -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -H "Content-Type: application/json" \
  -d '{"key_alias":"me","max_budget":20,"models":["role-lead","role-dev","role-review","role-intern","role-long","role-local"]}'
# copy "key": "sk-..." from the answer
setx QS_GATEWAY_KEY "sk-..."                  # for every new terminal and for Claude Code
export QS_GATEWAY_KEY="sk-..."                # for this terminal
bash ../scripts/ai-ask.sh role-intern "Say hello in five words"
```

La interfaz de administración está en `http://localhost:4000/ui` (usuario `admin`, contraseña = `LITELLM_MASTER_KEY`):
modelos, roles, respaldos, claves, presupuestos y gasto por modelo.

**FreeLLMAPI (opcional)**: una reserva más de niveles gratuitos tras una sola clave, útil cuando añades
proveedores más allá de los de arriba. `FREELLMAPI_ENCRYPTION_KEY=$(openssl rand -hex 32)` en `.env`,
`docker compose --profile free up -d`, crea la cuenta del panel en `http://localhost:3001`,
añade claves en su página **Keys**, copia la clave unificada en `.env` como `FREELLMAPI_KEY`, descomenta
`free-pool` en `litellm/config.yaml`, añádelo a los respaldos de `role-intern` y
`docker compose up -d --force-recreate litellm`. Solo datos públicos.

**Modelos locales (opcional; el único destino para código regulado):**

```bash
docker compose --profile local up -d
docker compose exec ollama ollama pull qwen2.5-coder:7b     # ~5 GB; bigger models need more RAM/VRAM
bash ../scripts/ai-ask.sh role-local "Write a Java method that reverses a string"
```

Con una GPU NVIDIA, descomenta el bloque `deploy:` del servicio `ollama`. Un modelo de 7B es un auxiliar
(resúmenes, código repetitivo, tests), no un sustituto de los roles de lead/developer.

## 4. Los agentes

**Claude Code** (PowerShell, una vez):

```powershell
irm https://claude.ai/install.ps1 | iex      # or: winget install Anthropic.ClaudeCode
```

Abre una terminal nueva, ejecuta `claude`, inicia sesión con tu suscripción y comprueba con `claude doctor`.
Claude Code necesita una cuenta Pro, Max, Team, Enterprise o Console (API); el plan gratuito de claude.ai
no lo incluye. Con un plan inicias sesión: sin clave de API y sin nada más que pagar.
Datos: en los planes Free/Pro/Max, Anthropic entrena con tus sesiones solo si el ajuste de mejora de modelos está
activado; desactívalo en `https://claude.ai/settings/data-privacy-controls` antes de usar
Claude Code con código de clientes. Team/Enterprise y las claves de API se rigen por condiciones comerciales (sin entrenamiento por defecto).

**OpenCode** (código abierto; la forma gratuita de ejecutar todo el equipo con los roles del gateway):

```bash
npm install -g opencode-ai            # then, in the project: opencode
```

Lee `AGENTS.md` y las skills de `.agents/skills`; `ai-init.sh` añade `opencode.json` (el
gateway como proveedor, `role-lead` para el agente principal) y `ai-sync.sh` genera
`.opencode/agents/` a partir de los subagentes de Claude Code, cada uno con su rol (`developer` -> `role-dev`,
`reviewer` -> `role-review` con las ediciones denegadas...). Demo gratuita con todos los roles en niveles gratuitos:
`docs/AI-DEMO.md`.

**Codex CLI** (opcional, trabajador barato o segunda opinión):

```bash
npm install -g @openai/codex          # then: codex   (ChatGPT login or OPENAI_API_KEY)
```

Gemini CLI: desde el 2026-06-18 Google trasladó a sus usuarios sin pago y de Google One a Antigravity CLI
(geminicli.com, "Quotas and pricing"); `GEMINI.md` y `.gemini/settings.json` se mantienen para quien
siga usando Gemini CLI con una clave de pago.

Codex lee `AGENTS.md` y las skills de `.agents/skills`. Para que use los roles del gateway
en lugar de su propio inicio de sesión, añade a `~/.codex/config.toml`:

```toml
model = "role-dev"
model_provider = "qsgw"

[model_providers.qsgw]
name = "code-quality-suite gateway"
base_url = "http://localhost:4000/v1"
env_key = "QS_GATEWAY_KEY"
wire_api = "responses"
```

## 5. Un proyecto nuevo desde cero

```bash
mkdir -p /c/dev/demo && cd /c/dev/demo
git init --bare /c/dev/demo.git                          # optional remote to try push (any empty repo works)
git iniciar --remoto /c/dev/demo.git                     # git init (develop), hooks, files, AI files (git ia)
```

Los ficheros de IA (`AGENTS.md`, `CLAUDE.md`, `.claude/`, `.agents/`, `knowledge/`..., y las carpetas locales `docs/<version-or-ot>/` y `dev_documents/`) están ignorados por git:
se quedan en tu máquina. Los agentes reciben el manual de cada comando de git como la skill
`git-commands` (`git ayuda` te muestra lo mismo a ti).

`git ia` también crea `dev_documents/` con cuatro plantillas basadas en ids (`Requirements.md`,
`Functional_Design.md`, `Technical_Design.md`, `Tests.md`) solo cuando faltan;
`--actualizar` nunca las sobrescribe. En el repositorio de esta suite, ejecuta `bash scripts/ai-init.sh .` (o `git ia`) para crear la carpeta local `dev_documents/`, ignorada por git.

Edita la sección **Project** de `AGENTS.md` (nombre, clase de datos, stack, comando de compilación), después:

```bash
git add -A && git commit -m "chore: initial project skeleton"   # first run installs the tools
git push -u origin develop
```

`bootstrap` puede preguntar una vez por las versiones que el proyecto no revela (la versión de Java, por ejemplo).
`.quality-rules.json` aparece tras el primer commit: ahí viven todas las reglas y políticas
(`docs/QUALITY-RULES.md`).

## 6. Primera OT con los agentes

```bash
git np 1.0.0          # 1.0.0/ORIGINAL           (version)
git np 100001         # 1.0.0/100001/ORIGINAL    (OT: letters and digits, e.g. ABC123)
# or the whole planned tree at once:  printf '1.0.0\n  100001\n    login\n    styles\n' | git es
claude
```

Prompts para la sesión (uno a uno; apruebas en cada parada):

1. *"Use the systems-analyst subagent to write the spec of OT 100001: a login page `login.jsp` posting
   to a `LoginServlet` (Java 17), a `login.css`, client-side validation in `login.js`, and a
   `README.md`. Apply the norms that exist. Stop for my approval."*
2. *"Plan it as tasks with one final branch each under 1.0.0/100001/ORIGINAL and stop."*
3. *"Delegate each task to the developer subagent, then run qa and reviewer on each branch."*
   Cada desarrollador trabaja en su propio worktree, crea su rama con
   `git nr <task> --from 1.0.0/100001/ORIGINAL`, y la puerta se ejecuta tras cada edición.
4. *"Integrate the approved branches into 1.0.0/100001/ORIGINAL."* El lead ejecuta
   `git integra -m "<subject>"` por rama (Claude Code te pregunta antes de ejecutarlo).

El flujo completo (el lead como analista de negocio, `systems-analyst`, los desarrolladores, el bucle de corrección
de qa, la integración de abajo arriba) es la skill `team-flow`; el modelo de ramas es la skill `branch-workflow`.

Después cierras tú la OT y la versión:

```bash
git checkout 1.0.0/100001/ORIGINAL && git integra      # -> 1.0.0/ORIGINAL (editor opens)
git changelog                                          # preview of the release
git release                                            # 1.0.0/RELEASE: VERSION, CHANGELOG.md, README badge
git publicar                                           # after your review: develop, tag 1.0.0, push
git arbol                                              # what is merged / pending
```

Los mensajes de commit son Conventional Commits en ASCII (`feat(login): anadir validacion`), y cada
fichero es UTF-8 salvo que las reglas digan otra cosa; los hooks rechazan cualquier otra cosa.

## 7. Alimentar las normas

Deja cada documento de normas nuevo (PDF, DOCX, exportación de correo) en `knowledge/norms/inbox/` y pide:
*"Ingest the inbox"*. La skill `norms-ingest` lo divide en una nota por norma en
`knowledge/norms/norms/`, actualiza `knowledge/norms/INDEX.md`, y propone cambios de reglas para
`.quality-rules.json` en `knowledge/norms/proposals/` para que los apruebes. A partir de ahí, cada tarea
empieza con la lista de comprobación de `norms`. Tus propios procedimientos se convierten en recetas: copia
`.agents/skills/recipe-template/` (ver `docs/SKILLS.md`), y después `bash <suite>/scripts/ai-sync.sh`.

## 8. Reglas de datos y de coste

| Clase de datos (AGENTS.md) | Puede ir a | Nunca a |
| --- | --- | --- |
| public | cualquier rol, incluido el grupo gratuito | - |
| internal | Claude Code, roles de API de pago (`role-lead`, `role-dev`, `role-review`) | `role-intern`, `role-long` (niveles gratuitos, DeepSeek) |
| regulated | `role-local` (Ollama), y Claude Code solo si tu contrato lo permite | niveles gratuitos, cualquier endpoint que entrene con los prompts |

- Los niveles gratuitos (Groq, Cerebras, cuota gratuita de Gemini, modelos gratuitos de OpenRouter, FreeLLMAPI, Gemini CLI
  con cuenta personal) pueden registrar o entrenar con los prompts, y DeepSeek procesa los datos en China:
  solo datos públicos. FreeLLMAPI es "para experimentación personal, no producción".
- Los roles de pago nunca recurren al grupo gratuito (`litellm/config.yaml`), así que un respaldo no puede llevar
  un prompt a una clase de datos inferior.
- Si el código regulado puede salir de tu máquina lo decide el contrato, no esta configuración.
- Presupuestos: por clave en la interfaz de LiteLLM (`max_budget`), gasto por rol en **Usage**.

## 9. Cuando algo falla

| Síntoma | Solución |
| --- | --- |
| El hook de Claude Code dice `qs-run.sh: No such file` | `bash` resuelve al bash de WSL: pon `C:\Program Files\Git\bin` antes que `C:\Windows\System32` en el PATH, o escribe la ruta completa de `bash.exe` de Git en `.claude/settings.json` |
| `ai-ask.sh` 401 | `QS_GATEWAY_KEY` no está definida en esa terminal (`setx` se aplica a las terminales nuevas) o la clave no tiene ese rol |
| `ai-ask.sh role-intern` falla | ninguno de sus proveedores tiene clave en `.env`, o todos agotaron su cuota gratuita: `bash ../scripts/ai-keys.sh` indica cuál |
| `402 Insufficient Balance` de DeepSeek | la clave no tiene saldo; recárgala o deja `DEEPSEEK_API_KEY` vacía |
| un modelo "not found" / 404 | el proveedor lo renombró: busca el nuevo id en su lista de modelos y cambia esa línea de `litellm/config.yaml` |
| LiteLLM se reinicia en bucle | `docker compose logs litellm`; normalmente secretos de `.env` que siguen en `change-me` o un error de sintaxis YAML |
| `git nr` "is a final branch" dentro de un worktree de agente | usa `git nr <name> --from <ORIGINAL>` |
| Commit rechazado por acentos | el mensaje debe ser ASCII; el hook imprime el texto sugerido |

## Próximos pasos

Cuando el bucle manual funcione, la orquestación prevista (triaje de LangGraph -> trabajador -> puerta ->
revisión, con la bandeja de entrada y la escalada) está descrita en `docs/KNOWLEDGE-FLYWHEEL.md`.
