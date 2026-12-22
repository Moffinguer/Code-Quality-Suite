# Sistema de desarrollo con IA: diseño (volante de conocimiento)

Solo diseño, salvo la capa 0 (code-quality-suite), que está construida. Última revisión
2026-10-06. Los datos sobre herramientas y condiciones de terceros tienen fecha: vuelve a comprobarlos antes de construir.

## Visión

- **Cercar el campo.** La salida de la IA no siempre será correcta, pero puede acotarse. Los
  hooks de la suite son la cerca: modelo de ramas, reglas de código, niveles de calidad. Nada de lo que produce
  un agente entra en el repositorio sin pasarlas.
- **Los agentes hacen el volumen, la persona decide lo esencial.** Un equipo de agentes es más rápido
  que un equipo humano; lo que da la experiencia a una persona se sustituye por contexto guardado,
  información y lecciones aprendidas.
- **Equipo jerárquico, trabajo descompuesto.** El trabajo se delega solo después de que la persona lo haya
  analizado y aprobado. El orquestador jefe de proyecto, y los leads en ciertos niveles, pueden plantear
  problemas a la persona.
- **Orquestador ajustable.** Guarda información, lanza subagentes, usa plugins específicos por rol y gasta lo mínimo.
- **Mayordomo como extra diario.** Un agente personal (Hermes, OpenClaw…) es la puerta de entrada: la persona
  solo atiende los detalles importantes, y el trabajo pesado se delega.

## Principios

- **Un solo cerebro de orquestación: LangGraph.** Ofrece estado compartido explícito, checkpoints
  y delegación acotada (límite de profundidad de unos 2–3 saltos). Nunca ejecutes un segundo orquestador completo
  junto a él. Los agentes trabajadores pueden tener sus propios subagentes dentro de su sandbox.
- **Los agentes piden roles, no modelos.** Cada llamada nombra un alias de rol (`role-pm`,
  `role-dev`, …). Una base de datos decide qué modelos lo sirven, y en qué orden. Los modelos cambian
  cada mes; los agentes y las recetas no.
- **Un solo contexto para todos los agentes.** El vault y `AGENTS.md` son compartidos, las recetas usan un
  formato, y la memoria se alcanza mediante un único protocolo (MCP). Que un trabajador sea Claude,
  Codex, Gemini o un modelo local no cambia el contexto que recibe.
- **Cada capa es útil por sí misma.** Si el bucle nunca se cierra del todo, cada pieza sigue dando frutos.

## Arquitectura

```text
            human ── approves: spec · plan · merge ── receives: escalations, reports
              │                                                      ▲
   butler (Hermes/OpenClaw: chat, cron, personal tasks) ─────────────┤
              │ hands development work over                          │
              ▼                                                      │
   L2 orchestrator (LangGraph PM) ── risk + data label ── roles ── escalation
              │ delegates decomposed tasks (git worktree each)
              ▼
   L3 workforce:  subscription CLIs   │  API models (gateway)   │  local models
                  Claude Code, Codex, │  paid + free tiers       │  Ollama/LM Studio/vLLM
                  Gemini CLI          │                          │  (homelab)
              │            ▲                      ▲
              │            └──── L4 model catalog (LiteLLM + Postgres): roles → ordered models
              ▼
   L0 fence: code-quality-suite (hooks, .quality-rules.json, levels) ── pass / fail back
              │ pass
              ▼
   git flow (feature/<HU>.<TR>, squash, develop) ── L5 knowledge: vault + lessons learned
```

## L0 — La cerca (construida)

La code-quality-suite tiene cinco piezas:

- un fichero de reglas;
- niveles de calidad;
- el modelo de ramas;
- herramientas bajo demanda;
- registros con un resultado SUCCESS o ERROR por fichero y herramienta.

Quedan por construir dos puentes hacia los agentes:

1. **Retroalimentación inmediata.** Un hook `PostToolUse` de Claude Code, y su equivalente en Codex, ejecutan
   el motor en modo `check` sobre los ficheros que el agente acaba de editar. Así el agente corrige
   los problemas de lint y formato antes de pedir revisión, en lugar de descubrirlos en el momento del commit.
2. **Registro de fallos como entrada de aprendizaje.** Los errores que se repiten en
   `.git/quality-suite/quality-suite.log`, para la misma herramienta, regla o lenguaje, se promueven a una skill, una
   regla de `AGENTS.md` o un cambio en `.quality-rules.json` (ver L5).

## L1 — Puntos de control humanos

| Puerta | Decide la persona | Delegado |
| --- | --- | --- |
| Especificación | alcance, criterios de aceptación, riesgo y etiqueta de datos | redactar la especificación a partir de los documentos de requisitos |
| Plan | descomposición en tareas (ramas HU/TR), roles, presupuesto | análisis, estimaciones, mapa de dependencias |
| Fusión en develop | revisión final del incremento aplastado | implementación, tests, correcciones, rondas de revisión |

La escalada va en sentido contrario. El orquestador PM, y los leads en ciertos niveles, registran
"problemas a considerar" en una bandeja de entrada del vault, y el mayordomo los reenvía al canal de la
persona. Los agentes nunca escalan cambiando ellos mismos el alcance.

## L2 — Orquestador (LangGraph)

- **Roles:**
  - PM: es dueño del plan y escala;
  - Analista/Arquitecto;
  - Lead dev: integrador;
  - Desarrolladores;
  - QA/Pruebas;
  - Revisor;
  - Documentación;
  - Becarios: volumen, bajo riesgo.
- **Dos etiquetas por tarea**, fijadas en el triaje y aprobadas en la puerta del Plan:
  - riesgo (muy bajo … muy alto) elige el nivel del rol;
  - clase de datos (`public`, `internal`, `regulated`) restringe qué grupos pueden ver el código.
- **Subagentes:** un nodo puede lanzar trabajadores hasta el límite de profundidad. Un trabajador que es en sí
  un agente CLI puede usar sus propios subagentes dentro de su sandbox, donde no cuentan para el límite del orquestador.
- **Presupuestos:** una clave virtual del gateway por rol, con un límite de gasto (ver L4). El PM ve el gasto
  por tarea.

## L3 — Grupos de trabajadores

**Agentes CLI por suscripción.** Cuota fija, los modelos más potentes. Se ejecutan sin interfaz:
`claude -p`, `codex exec`, `gemini -p`, o mediante Agent Client Protocol (ACP) con
`acpx`, que mantiene sesiones persistentes y emite NDJSON para la automatización. Cada tarea se ejecuta en
su propio worktree de git. Vibe Kanban es una interfaz ya hecha para este patrón (Claude Code, Codex,
Gemini CLI, Amp).

| Agente | Extensibilidad | Condiciones que respetar (revisadas 2026-10) |
| --- | --- | --- |
| Claude Code | CLAUDE.md, skills, subagentes (`model` por agente), equipos de agentes, hooks, MCP, plugins y marketplaces | OAuth de suscripción solo dentro de las aplicaciones de Claude Code / Anthropic sin modificar. Los arneses de terceros (OpenClaw, OpenCode…) deben usar una clave de API. Los límites de Pro/Max suponen un uso individual habitual. Anthropic no admite enrutar Claude Code a modelos que no son de Claude mediante gateways. |
| Codex CLI | AGENTS.md, skills, subagentes (`.codex/agents/*.toml`), MCP, plugins (Agent Plugins 1.0) | El inicio de sesión de ChatGPT está respaldado públicamente en arneses de terceros (Pi, OpenCode), pero de forma informal: sin garantía contractual. |
| Gemini CLI | GEMINI.md, extensiones (p. ej. Conductor), MCP | Inicio de sesión con cuenta de Google: 1.000 peticiones/día; clave de API gratuita: 250/día, solo Flash. Los prompts gratuitos de AI Studio pueden usarse para entrenar. |
| Qwen Code, OpenCode, Goose, Crush… | varios | El nivel gratuito OAuth de Qwen terminó el 2026-04-15. |

**Modelos de API a través del gateway.** Modelos de pago para los niveles altos, y niveles gratuitos para
el trabajo de volumen sobre código `public`:

| Nivel gratuito | Límite | Entrenamiento con los prompts |
| --- | --- | --- |
| modelos gratuitos de OpenRouter | 50/día (1.000/día tras una recarga de 10 $) | depende del proveedor de origen |
| Groq | nivel gratuito | sin entrenamiento por defecto |
| Cloudflare Workers AI | nivel gratuito | sin entrenamiento |
| Google AI Studio | nivel gratuito | entrena con los prompts gratuitos |
| GitHub Models, NVIDIA NIM, Mistral, Cerebras | niveles gratuitos | varía |

**Modelos locales.** Ollama, LM Studio, llama.cpp o vLLM en el homelab: becarios,
embeddings y todo lo que sea `regulated`.

**Regla:** el código `regulated` (por ejemplo, trabajo para la administración pública) nunca va a niveles gratuitos ni a
proveedores que entrenan con los prompts. Va solo a modelos locales o a endpoints de pago con
condiciones de no entrenamiento.

## L4 — Catálogo de modelos en una base de datos

Requisitos: los modelos se definen una vez y persisten, pueden eliminarse y reordenarse;
los agentes no cambian cuando cambian los modelos.

- **Proxy LiteLLM + Postgres** con `STORE_MODEL_IN_DB=True`:
  - los modelos se añaden, editan y eliminan desde la interfaz de administración o la API (`/model/new`,
    `/model/delete`) sin reiniciar, y persisten;
  - las credenciales de los proveedores se guardan una vez y se reutilizan;
  - los respaldos son una lista ordenada por modelo, que se cambia en tiempo de ejecución (`POST/GET/DELETE
    /fallback`), y persiste. **Reordenar = editar esa lista.**
  - las claves virtuales llevan un presupuesto por rol o agente, y el gasto se registra;
  - expone endpoints en formato OpenAI y Anthropic.
- **Alias de rol:** un grupo de modelos por rol (`role-pm`, `role-dev`, `role-review`,
  `role-intern`, `role-local`). Su lista de respaldo es la preferencia ordenada: lo más potente
  primero para PM y revisión, lo más barato o gratuito primero para becarios, y local solo para
  `role-local`.
- **Explorador de modelos gratuitos:** `free-coding-models` (MIT) sondea unos 220 modelos gratuitos de 20
  proveedores y los ordena por latencia y estabilidad. Solo se usa para *proponer* nuevas
  entradas del catálogo. Su propio router en `:19280` no se usa: debe haber un solo
  gateway, no dos.
- **Seguridad:**
  - LiteLLM en PyPI quedó comprometido el 2026-03-24 (1.82.7 y 1.82.8 robaron credenciales).
    Usa la imagen oficial de Docker fijada por digest, y la versión 1.82.9 o posterior.
  - Guarda las claves de los proveedores solo en el gateway.
  - No expongas el gateway fuera de la red del homelab.
- **Alternativas:**
  - Portkey (MIT);
  - new-api: prioridad y peso por canal, SQLite/MySQL/Postgres. Se declara "para aprendizaje personal" y no
    indica licencia, así que no sirve para uso profesional.

## L5 — Contexto compartido y lecciones aprendidas

- **Vault (Obsidian, Markdown)** es la fuente de verdad del conocimiento del proyecto, las decisiones y
  las lecciones. **Basic Memory** lo expone por MCP a Claude Code, Codex, Gemini CLI, Cursor,
  Hermes y OpenClaw (Markdown local, compatible con Obsidian, varios proyectos).
- **Constitución del proyecto:** `AGENTS.md` por repositorio, generado desde el vault. Contiene
  los comandos de compilación y de tests, las convenciones y un resumen de las reglas de la suite. `CLAUDE.md` y
  `GEMINI.md` solo apuntan a él.
- **Recetas:** las Agent Skills (`SKILL.md`, un formato abierto que leen más de 30 herramientas: Claude Code,
  Codex, Gemini CLI, Copilot, Cursor…) son el único formato de receta. Las recetas que necesitan un
  modelo distinto en cada paso usan subrecetas de Goose o nodos de LangGraph.
- **Especificaciones y planes en el repositorio:** Conductor (Gemini CLI) guarda producto, stack técnico,
  flujo de trabajo, y la especificación y el plan por pista como ficheros Markdown, así el trabajo puede
  retomarse en otra máquina o por otro agente.
- **Recuperación de código:** Serena (un servidor MCP basado en LSP) y los plugins de inteligencia de código de
  Claude Code responden "dónde se usa X" sin leer ficheros completos.
- **Bucle de lecciones aprendidas**, el paso "compound" del plugin compound-engineering de Every,
  se ejecuta tras cada incremento:
  1. Escribe una nota: qué se hizo, decisiones, errores, comentarios de revisión.
  2. Promueve lo que se repite. Una corrección vista dos veces se convierte en una regla de `AGENTS.md`. Un
     prompt pegado tres veces se convierte en una skill. Un fallo de lint que sigue volviendo
     se convierte en un cambio de `.quality-rules.json` o en una skill.
  3. claude-mem, o la memoria de Codex/Gemini, mantiene la continuidad por sesión. El vault guarda
     lo que debe sobrevivir a las sesiones.

## L6 — Plugins y skills por rol

| Rol | Plugins / skills / MCP |
| --- | --- |
| PM, Analista | Conductor (especificaciones y planes); superpowers (lluvia de ideas, escribir planes); feature-dev (Anthropic) |
| Desarrollador | superpowers (TDD, depuración sistemática); Serena; plugin de inteligencia de código por lenguaje |
| Revisor, QA | code-review y pr-review-toolkit (Anthropic, revisión multiagente con filtro de confianza); security-guidance; hook de retroalimentación de la suite (L0) |
| Multimodelo | PAL MCP: `clink` permite que un CLI pida a Gemini CLI, Codex o Claude en un subagente aislado, con contexto encadenado (segundas opiniones, delegación) |
| Memoria | Basic Memory (vault); claude-mem (compresión de sesiones) |
| Todos | el plugin `cqs`, nuestro (ver más abajo) |

**Empaquetado.** Los plugins de Claude Code agrupan skills, subagentes, hooks y servidores MCP, y se distribuyen
mediante marketplaces. Agent Plugins 1.0 (2026-08-06, publicado por OpenAI,
Microsoft, AWS, Cursor y Vercel) agrupa skills y MCP en un `plugin.json` portable para
Codex, Copilot, Cursor, VS Code y Kiro. Claude Code no figuraba entre sus clientes de lanzamiento. El mismo
directorio `skills/` sirve para ambos formatos.

**Nuestro plugin `cqs`** empaqueta:

- skills: `git integra`, `git subir`, lectura y edición de `.quality-rules.json`, el
  paso de lecciones aprendidas;
- el hook de retroalimentación de la suite;
- el MCP del vault;
- los subagentes por rol.

## L7 — Mayordomo

Hermes Agent, u OpenClaw, es la puerta de entrada: Telegram, cron en lenguaje natural,
tareas personales. Entrega el trabajo de desarrollo al orquestador y reenvía sus informes y
escaladas. Usa Basic Memory sobre el mismo vault. Cuando usa Claude, usa una clave de API:
el inicio de sesión por suscripción no está permitido en arneses de terceros. Se ejecuta en Docker en
el homelab, detrás de Tailscale, con una lista de IDs de Telegram permitidos.

## Gastar menos

- **Enrutar por nivel:**
  - suscripciones para la programación intensiva;
  - niveles gratuitos para el trabajo de volumen `public`;
  - modelos locales para becarios y código `regulated`;
  - API de pago solo para PM y revisión cuando se agota la cuota de la suscripción.
- **Disciplina de contexto:**
  - las skills se cargan a demanda;
  - los subagentes aíslan su contexto;
  - la búsqueda de herramientas de MCP difiere los esquemas de herramientas;
  - recuperación en lugar de leer ficheros completos;
  - `AGENTS.md` corto.
- **Presupuesto por rol** en el gateway, y gasto visible por tarea.

## Orden de construcción (cada paso debe funcionar antes del siguiente)

Estado en 2.5.0 (octubre de 2026): los pasos 1-3 están construidos; el paso 4 es el siguiente.

1. **Construido.** Hook de retroalimentación de la suite para Claude Code (`scripts/qs-run.sh --hook`, PostToolUse,
   salida 2 devuelve los hallazgos al agente); Codex y Gemini ejecutan el mismo script desde `AGENTS.md`.
2. **Construido.** `scripts/ai-init.sh` genera `AGENTS.md` (+ `CLAUDE.md`, `GEMINI.md`), las skills compartidas
   (`.agents/skills`, sincronizadas a `.claude/skills`), los subagentes por rol y el mapa `knowledge/`
   con las normas de la organización (ingesta desde una bandeja de entrada). Basic Memory sobre `knowledge/` es opcional.
3. **Construido.** `ai-stack/`: catálogo LiteLLM + Postgres con alias de rol, respaldos, claves virtuales
   y presupuestos; FreeLLMAPI como grupo gratuito; Ollama para código regulado. El explorador de modelos
   gratuitos que alimenta el catálogo automáticamente aún está por hacer (hoy manual, `docs/PROVIDERS.md`).
4. LangGraph: triaje, después un trabajador (un CLI sin interfaz en un worktree), después la puerta, después la
   nota de lecciones. Hasta entonces la sesión principal de Claude Code es el lead (`docs/AI-SETUP.md`).
5. Añadir roles, enrutado por riesgo y datos, worktrees en paralelo y escalada a la bandeja de entrada.
6. Mayordomo encima: puerta de entrada de Telegram, informes, aprobaciones.

## Puntos abiertos

- Las condiciones de las suscripciones y de los niveles gratuitos cambian deprisa. Vuelve a comprobarlas en cada
  paso de construcción y mantén los grupos intercambiables mediante el catálogo.
- Ejecutar muchos agentes CLI por suscripción en paralelo puede agotar las cuotas de cinco horas y semanales. El
  catálogo debe recurrir automáticamente a la API o a modelos locales.
- La recuperación de código para Java/JSP necesita un índice real (Serena/LSP cubre Java; JSP es débil).
- Mide antes de escalar: tokens, gasto y tasa de aprobación en la puerta, por rol.
