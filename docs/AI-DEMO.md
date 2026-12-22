# Demo gratuita: todo el equipo de agentes con claves de API gratuitas

> Trabajo en curso: el desarrollo con agentes de IA solo está probado y configurado con Claude Code.
> OpenCode y otros modelos, el gateway de modelos y la base de datos ai-stack todavía no funcionan.

Prueba la capa de IA sin pagar nada: cada rol del gateway funciona con niveles gratuitos, y los agentes
se ejecutan en **OpenCode** (código abierto, gratuito) o en **Claude Code** si tu plan de Claude es Pro, Max o
Team (está incluido en esos planes: inicias sesión, sin clave de API). Cuando la demo te convenza, cambia
los roles a la configuración de pago (última sección).

```text
OpenCode (free)  ──or──  Claude Code (Pro/Max/Team login)
   │ primary agent + subagents systems-analyst, developer, qa, reviewer, docs-writer, intern...
   │ (.opencode/agents is generated from .claude/agents: one definition for both)
   ▼
LiteLLM gateway, LITELLM_CONFIG=demo.yaml  http://localhost:4000
   role-lead / role-review / role-dev / role-intern / role-long   (all on free tiers)
   ▼
Groq · Cerebras · Gemini · NVIDIA NIM · SambaNova · OpenRouter · Mistral · Codestral · GitHub Models · Cohere ...
```

> **Solo código público o inventado.** Los niveles gratuitos pueden registrar los prompts o entrenar con ellos.
> Nunca ejecutes la demo con código regulado: eso va a `role-local` o a la configuración de pago.

## 1. Consigue las claves

No descargas claves: creas una cuenta gratuita en cada proveedor y generas tu propia clave en
su consola. Nunca uses claves publicadas por otra persona (las claves filtradas incumplen las condiciones de los proveedores).
Una cuenta por proveedor; más claves = más proveedores en la cadena de respaldo, no más cuentas.

| Proveedor | Dónde | Nombre en `.env` | Cuota gratuita (orientativa) | Notas |
| --- | --- | --- | --- | --- |
| Groq | console.groq.com/keys | `GROQ_API_KEY` | ~1.000 peticiones/día por modelo | muy rápido |
| Cerebras | cloud.cerebras.ai | `CEREBRAS_API_KEY` | 1M tokens/día, contexto de 65k | modelo de código rápido |
| Google AI Studio | aistudio.google.com/app/apikey | `GEMINI_API_KEY` | varía por modelo; cuota por proyecto | contexto de 1M |
| OpenRouter | openrouter.ai/keys | `OPENROUTER_API_KEY` | 50 peticiones/día (1.000 con una recarga de 10 $) | el router gratuito elige un modelo |
| NVIDIA NIM | build.nvidia.com | `NVIDIA_NIM_API_KEY` | 40 peticiones/minuto | verificación por teléfono |
| SambaNova | cloud.sambanova.ai | `SAMBANOVA_API_KEY` | créditos de prueba | |
| Mistral | console.mistral.ai | `MISTRAL_API_KEY` | por modelo | teléfono; el nivel gratuito entrena con los prompts |
| Codestral | console.mistral.ai (Codestral) | `CODESTRAL_API_KEY` | 2.000 peticiones/día | modelo de código, clave propia |
| GitHub Models | github.com/settings/tokens (fine-grained, "Models: read") | `GITHUB_API_KEY` | ~150 peticiones/día (modelos pequeños) | |
| Cohere | dashboard.cohere.com | `COHERE_API_KEY` | 1.000 llamadas/mes | clave de prueba |
| Hugging Face | huggingface.co/settings/tokens | `HUGGINGFACE_API_KEY` | 0,10 $/mes | solo nombres `huggingface/<model>` |
| Cloudflare Workers AI | dash.cloudflare.com | `CLOUDFLARE_API_KEY` + `CLOUDFLARE_ACCOUNT_ID` | 10.000 neuronas/día | solo nombres `cloudflare/<model>` |
| DeepSeek | platform.deepseek.com | `DEEPSEEK_API_KEY` | ninguna: necesita saldo | servidores en China |

La lista mantenida de APIs gratuitas de LLM, con los límites actuales, está en
[cheahjs/free-llm-api-resources](https://github.com/cheahjs/free-llm-api-resources). Los límites cambian
a menudo; el gateway pasa al siguiente proveedor cuando uno se agota.

## 2. Gateway en modo demo

```bash
cd /c/dev/code-quality-suite/ai-stack
cp .env.example .env                 # then paste your keys; leave the others empty
# in .env:  LITELLM_CONFIG=demo.yaml   and the three secrets (see docs/AI-SETUP.md, section 3)
docker compose up -d
bash ../scripts/ai-keys.sh           # which keys work, and which model answers each role
```

`ai-keys.sh` envía una petición mínima a cada modelo y a cada rol e imprime, por modelo, `OK`,
`no key`, `key rejected`, `quota or rate limit`, `model not found: renamed?`... Después crea una clave para los
agentes (`docs/AI-SETUP.md`, sección 3) y define `QS_GATEWAY_KEY`.

Cualquier modelo de un proveedor también puede llamarse por su propio id, sin editar nada:
`bash ../scripts/ai-ask.sh nvidia_nim/meta/llama-3.3-70b-instruct "hola"`.

## 3. El proyecto y sus agentes

```bash
mkdir -p /c/dev/demo && cd /c/dev/demo
git iniciar                                             # develop, quality hooks, AGENTS.md, skills, agents, opencode.json
```

**OpenCode** (necesita Node.js): `npm install -g opencode-ai`, después `opencode` en el proyecto. Lee
`AGENTS.md` y las skills por sí mismo; `opencode.json` lo apunta al gateway, así que su agente principal
usa `role-lead` y los subagentes su propio rol (`developer` -> `role-dev`, `reviewer` ->
`role-review` con las ediciones denegadas...). Llama a un subagente con `@developer ...`, o deja que el agente principal
delegue. Comprueba qué cargó: `opencode agent list`.

**Claude Code** (inicio de sesión con Pro/Max/Team): `claude` en el mismo proyecto. Sus subagentes usan los
modelos Claude de tu plan; los roles del gateway los usa solo `external-worker` (`ai-ask.sh`).

## 4. Skills de la comunidad

```bash
bash /c/dev/code-quality-suite/scripts/ai-skills.sh list anthropics/skills
bash /c/dev/code-quality-suite/scripts/ai-skills.sh add anthropics/skills skill-creator webapp-testing
bash /c/dev/code-quality-suite/scripts/ai-skills.sh add obra/superpowers writing-plans systematic-debugging test-driven-development
bash /c/dev/code-quality-suite/scripts/ai-skills.sh installed
```

Se copian en `.agents/skills/` (OpenCode, Codex) y `.claude/skills/` (Claude Code),
fijadas al commit del que vienen (`.source`). Una skill puede hacer que el agente ejecute sus scripts: léela
antes de hacer commit. Para probar primero merecen la pena: `skill-creator` (para convertir tus recetas en skills),
`writing-plans`, `systematic-debugging`, `test-driven-development`, `webapp-testing`.

## 5. La demo

```bash
git es <<'END'
1.0.0
  100001
    login
    styles
END
git checkout 1.0.0/100001/ORIGINAL
opencode
```

Prompts, uno a uno (apruebas entre ellos):

1. *"@systems-analyst write the spec of OT 100001: a login page `login.html` with `login.css`
   and client-side validation in `login.js`, plus a `README.md`. Stop for my approval."*
2. *"Delegate to @developer: the page on branch 1.0.0/100001/login, the styles on
   1.0.0/100001/styles (git switch to each). Then @qa and @reviewer on each branch."* El bucle
   completo (hallazgos de qa en una rama `bugfix`, integración de abajo arriba) es la skill `team-flow`.
3. Tú integras y cierras: `git checkout 1.0.0/100001/login && git integra`, lo mismo para
   `styles`, después `git checkout 1.0.0/100001/ORIGINAL && git integra`,
   `git changelog` (vista previa), `git release` (rama RELEASE con CHANGELOG.md, revísalo),
   `git publicar`.

Qué vigilar: cada commit pasa la puerta de calidad (formato, linters, mensajes ASCII, codificación),
las ramas siguen el modelo, y el changelog lista lo que aportó cada rama.

## 6. Cuando te convenza

- **Claude Code** con tu plan de Claude: no hay nada que configurar en el gateway.
- **Roles de pago para todos los agentes**: `ANTHROPIC_API_KEY` en `.env`, `LITELLM_CONFIG=config.yaml`,
  `docker compose up -d --force-recreate litellm`. Lead, dev y review van a Claude (se permiten datos
  internos); intern y long se quedan en los niveles gratuitos.

De la demo gratuita espera respuestas más lentas en horas punta, cambios de proveedor como respaldo, y un uso
de herramientas más débil que Claude en tareas largas. `bash ../scripts/ai-keys.sh --roles` muestra qué modelo
responde a cada rol en cada momento.
