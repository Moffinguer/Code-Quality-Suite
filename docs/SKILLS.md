# Skills, libro de recetas y mapa de normas

> Trabajo en curso: el desarrollo con agentes de IA solo está probado y configurado con Claude Code.
> OpenCode y otros modelos, el gateway de modelos y la base de datos ai-stack todavía no funcionan.

La capa de IA de un repositorio son tres carpetas que lee cada agente (Claude Code, OpenCode, Codex).
`scripts/ai-init.sh <repo>` las crea desde `ai-template/`; los ficheros existentes se conservan.

| Carpeta | Qué es | La leen |
| --- | --- | --- |
| `AGENTS.md` (+ `CLAUDE.md`, `GEMINI.md` que lo importan) | reglas que siempre se aplican, roles, dónde está cada cosa | todos los agentes |
| `.agents/skills/<name>/SKILL.md` | skills: procedimientos que se cargan a demanda según su `description` | OpenCode, Codex; Claude Code a través de la copia en `.claude/skills/` (`scripts/ai-sync.sh`) |
| `.claude/agents/*.md` | roles como subagentes (modelo por rol): `systems-analyst` (antes `analyst`), `developer`, `qa`, `reviewer`, `docs-writer`, `intern`, `external-worker` | Claude Code; OpenCode a través de `.opencode/agents/`, generado por `ai-sync.sh` con los roles del gateway |
| `knowledge/` | la memoria del proyecto: normas, activos de las recetas, lecciones, decisiones | todos los agentes (y Obsidian / Basic Memory) |

## Skills incluidas en la plantilla

| Skill | Uso |
| --- | --- |
| `norms` | antes de diseñar, programar o revisar: qué normas se aplican y qué exigen |
| `norms-ingest` | llega un documento de normas nuevo: lo divide en notas de norma, actualiza el mapa, propone reglas de la puerta |
| `quality-gate` | ejecuta `scripts/qs-run.sh` sobre los ficheros editados y corrige los hallazgos |
| `branch-workflow` | el modelo de ramas en resumen: árbol, ORIGINAL / final / hermanos, rebase o merge, `git es`, versiones, la publicación en dos pasos, hooks; remite a `git-commands` y a `docs/GIT-WORKFLOW.md` |
| `git-commands` | el manual de cada comando de git; no está en `ai-template/`: `scripts/ai-init.sh` lo genera desde `docs/en/GIT-COMMANDS.md` |
| `team-flow` | el equipo orquestado: analista de negocio (sesión principal) -> `systems-analyst` -> desarrolladores en worktrees -> puerta -> bucle de corrección de `qa` (`<req>/bugfix`) -> `git integra` de abajo arriba con aprobación humana |
| `dev-documents` | leer o escribir los cuatro ficheros de `dev_documents/` (ids RF, RNF, CU, CP): formato, reglas de ids, quién escribe qué |
| `norms-review` | revisar un diff frente a las normas, la puerta y la especificación |
| `lessons-learned` | registrar lo que salió mal para que el siguiente agente no lo repita |
| `minimal-change` | editar solo lo que pide la tarea: sin refactors ni renombrados de paso, anotar lo que queda fuera, revisar el diff antes del commit |
| `concise-output` | cada respuesta e informe de un agente: corto, sin narración, primero el dato, y el resumen fijo de pros y contras cuando un cambio genera dudas o termina |
| `visual-report` | al final de una oleada o versión, o cuando el humano pide el estado: un visual compacto con los tests preparados, las funciones definidas (por prefijo) y la estrategia general, con datos de git |
| `lean-resources` | cada sesión y cada agente: desconectar conectores y MCP que no hacen falta, mantener un resumen vivo en la memoria del proyecto, usar los mínimos recursos externos (red, imágenes docker, el modelo más barato que sirva), leer solo lo necesario, filtrar la salida |
| `shared-base` | cuando un trabajo espera a otra rama: crear un commit esqueleto estable y llevarlo con cherry-pick a cada rama que lo necesite |
| `never-idle` | al esperar a la puerta, a un comando largo o a otro agente: lanzarlo en segundo plano, seguir con lo que no depende de ello, revisar al recibir el aviso y anotar lo que está en marcha |
| `micro-tasks` | al planificar trabajo para agentes baratos: tareas atómicas (un fichero o función, menos de 30 minutos, un test concreto), una rama final por tarea, una batería de tests por lote, encargos cortos que remiten a un fichero común de reglas, reintentos al mismo agente, y lo mayor a un agente de más nivel |
| `live-output` | al lanzar un script o comando largo: el humano ve su salida en directo (log seguido en una pestaña de terminal, o ejecutado en ella), reutilizada, cerrada al final, sin sondeos |
| `recipe-template` | cópiala para crear tu propia receta (no se carga automáticamente) |
| `recipe-technical-doc` | receta de ejemplo: documento técnico de una OT en el formato del equipo |

## Cómo funciona el mapa de normas

```text
Norm document (PDF, DOCX, e-mail)
   -> knowledge/norms/inbox/                     you drop it there
   -> "ingest the inbox" (skill norms-ingest)    agent extracts atomic rules
   -> knowledge/norms/norms/<area>-<name>.md     one note per rule: id, quoted text, status,
                                                 applies_to, source, date, supersedes, check
   -> knowledge/norms/INDEX.md                   topic -> norms -> enforced by
   -> knowledge/norms/proposals/<date>.md        rule changes for .quality-rules.json (you approve)
   -> every later task: skill norms              checklist of applicable norms, cited in commits
```

El campo `check` cierra el ciclo: una norma que una herramienta puede verificar se convierte en una regla de
`.quality-rules.json` (Checkstyle, PMD, codificación, política de ramas...), así que se aplica en cada
commit en lugar de depender de que un agente la recuerde. Las normas que requieren juicio
(`check: manual: ...`) son las que verifica el rol `reviewer`.

## Tu libro de recetas

Una receta es una skill: copia `.agents/skills/recipe-template/` a `.agents/skills/recipe-<name>/`,
escribe los pasos (comandos exactos, plantillas en `knowledge/recipes/`), las comprobaciones antes de
terminar, y una `description` precisa (los agentes eligen las skills por ella). Después
`bash <suite>/scripts/ai-sync.sh`. Ejemplos que conviene escribir primero: "crear el documento de diseño
de una OT", "preparar una entrega (scripts, notas de la versión, etiqueta)", "validar un paquete PL/SQL
antes de la entrega", "comprobación de accesibilidad de una página JSP".

## Skills de la comunidad que merece la pena añadir

Instálalas por repositorio (o por usuario) y quédate solo con las que uses; cada skill cuesta contexto
cuando se lista su descripción.

| Fuente | Qué es | Notas |
| --- | --- | --- |
| [anthropics/skills](https://github.com/anthropics/skills) | oficiales: docx, pdf, xlsx, pptx, skill-creator... | `skill-creator` ayuda a escribir y probar tus propias recetas |
| [obra/superpowers](https://github.com/obra/superpowers) | TDD, depuración sistemática, lluvia de ideas, plan/ejecución | un método de trabajo completo; adopta piezas, es muy opinionado |
| [EveryInc/compound-engineering-plugin](https://github.com/EveryInc/compound-engineering-plugin) | plan -> trabajo -> revisión -> compound (lecciones) | el mismo bucle que `lessons-learned`, más completo |
| [skills.sh / Vercel skills CLI](https://skills.sh/docs/cli) | `npx skills add <repo>` instala skills para varios agentes a la vez | útil para instalar skills de la comunidad en `.agents/skills` |

Con la suite: `bash <suite>/scripts/ai-skills.sh list anthropics/skills`, después
`ai-skills.sh add anthropics/skills skill-creator` (se copia en `.agents/skills` y
`.claude/skills`, fijada al commit en un fichero `.source`); `ai-skills.sh installed` las lista.

Revisa una skill de la comunidad antes de instalarla: una skill puede ejecutar comandos. Es preferible fijar
un commit o una etiqueta al copiarla al repositorio.
