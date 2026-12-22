# Inventario de modelos por categoría (ago 2026)

> En desarrollo: el desarrollo con agentes de IA solo está probado y configurado con Claude Code.
> OpenCode y otros modelos, la pasarela de modelos y la base de datos de ai-stack aún no son
> funcionales.

Clasificados según lo pedido: **solo gratuitos**, **gratuitos y de pago (freemium)**, **solo de
pago** y **locales**. Las cifras son orientativas: cambian casi cada mes.

> IMPORTANTE: "modelos" != "agentes". No hay 185 modelos buenos distintos. Hay un POOL
> seleccionado (abajo) y muchos AGENTES que lo reutilizan. La proporción es la composición del
> pool de cada nivel, no 185 modelos únicos.

## 1. SOLO GRATUITOS (pesos abiertos en niveles gratuitos; sin versión de pago propia)

| Modelo | Proveedor(es) gratuito(s) | Notas |
| ------- | ------------------ | ------- |
| GPT-OSS 120B / 20B | Groq, Cerebras, GitHub | pesos abiertos de OpenAI, rápido |
| Llama 3.3 70B / 4 Scout | Groq, OpenRouter | ~320 tok/s en Groq |
| Qwen3 32B / Qwen3-Coder | Groq, OpenRouter :free | programación |
| Qwen3 235B | Cerebras | grande y rápido en el nivel gratuito |
| GLM-4.7-Flash | Z.ai | sin límite publicado |
| Gemma 3 27B, DeepSeek-R1 | OpenRouter :free | rotar |
| gpt-4o-mini | GitHub Models | nivel gratuito de GitHub |

Fuentes gratuitas: Groq, Cerebras, OpenRouter (~24 `:free`), GitHub Models, Cloudflare,
NVIDIA NIM, Z.ai, Pollinations, Kilo, LLM7.

## 2. GRATUITOS Y DE PAGO (freemium: nivel gratuito + API de pago del mismo proveedor)

| Familia | Gratuito | De pago | Prefijo de LiteLLM |
| -------- | ------ | ------ | ---------------- |
| **Gemini** | Flash / Flash-Lite | Pro ($2/$12), Flash de pago | `gemini/` |
| **Mistral** | Experiment (Codestral, Devstral, Large) | API de pago | `mistral/` |
| **DeepSeek** | subvención ~5M tokens | V4 Flash $0.14/$0.28 (el más barato) | `deepseek/` |
| **Groq / Cerebras** | nivel gratuito | nivel de desarrollo/de pago | `groq/` `cerebras/` |

## 3. SOLO DE PAGO (frontera propietaria; sin API gratuita)

| Modelo | Precio entrada/salida por MTok | Prefijo |
| ------- | ----------------------- | -------- |
| Claude Opus 5 / 4.8 | $5 / $25 | `anthropic/` |
| Claude Sonnet 5 | $2-3 / $15 | `anthropic/` |
| Claude Haiku 4.5 | $1 / $5 | `anthropic/` |
| GPT-5.5 / 5.6 | ~$5 / $30 | `openai/` |
| GPT-5 mini / nano | $0.25/$2 · $0.05/$0.40 | `openai/` |
| Gemini 3.1 Pro | $2 / $12 | `gemini/` |
| Grok 4.x | $0.20 / $0.50 - $3/$15 | `xai/` |
| DeepSeek V4 Flash | $0.14 / $0.28 (el más barato) | `deepseek/` |
| GLM-5.2 · Kimi K3 · MiniMax M3 | bajo, pesos abiertos | varios |

## 4. LOCALES (Ollama) - sin coste ni límite de API; el límite es tu hardware

**Consumo doméstico (una GPU / Mac):**

| Modelo | VRAM (Q4) | Uso |
| ------- | ----------- | ----- |
| Qwen3-Coder 30B | ~19 GB (GPU de 24 GB) | el mejor programador local (256K de contexto) |
| Qwen3.6 27B | ~17 GB | el mejor denso general y de programación |
| Devstral 24B | ~14 GB | **Agéntico** (46.8% en SWE-Bench) |
| GPT-OSS 20B | 16 GB | buen todoterreno |
| Codestral 22B | ~14 GB | autocompletado (FIM) |
| DeepSeek-Coder-V2 16B | 16 GB | económico |
| Qwen3 8B / Llama 3.1 8B | ~5-6 GB | 8 GB de RAM |

**Clase servidor (pesos abiertos, pero 80 GB+ / varias GPU):** DeepSeek V4-Pro, GLM-5.2,
Kimi K2.6/K3, Qwen3-Coder 480B. Frontera abierta, pero de facto solo por API salvo que tengas
hardware de centro de datos.

## Correspondencia con tus 5 niveles (proporción 1 de pago : 2 gratuitos : 1 freemium : 1 local)

| Nivel | Agentes | De pago | Gratuitos | Freemium | Local |
| ------- | -------: | -----: | -----: | ---------: | ------: |
| Orquestador | 5 | 1 | 2 | 1 | 1 |
| Analistas | 10 | 2 | 4 | 2 | 2 |
| QA / Pruebas | 50 | 10 | 20 | 10 | 10 |
| Desarrolladores | 40 | 8 | 16 | 8 | 8 |
| Becarios | 80 | 16 | 32 | 16 | 16 |

> Recuerda: son **agentes** que reutilizan el pool, no modelos únicos.

## Nota: la proporción uniforme NO es óptima en coste

Poner **16 becarios de pago** en código repetitivo contradice el criterio de "primero gratuito"
que construimos: gastas dinero en lo trivial. La jugada racional en coste es concentrar el pago
en la CIMA (donde decide la calidad) y dejar la base casi toda gratuita y local:

| Nivel | De pago | Freemium | Gratuito | Local |
| ------- | -----: | ---------: | -----: | ------: |
| Orquestador | 40% | 20% | 20% | 20% |
| Analistas | 20% | 30% | 30% | 20% |
| QA / Pruebas | 5% | 25% | 40% | 30% |
| Desarrolladores | 10% | 20% | 40% | 30% |
| Becarios | 0-5% | 15% | 40% | 40% |

Es decisión tuya; la base de datos admite ambas (solo hacen falta `quality_tier` + el coste por
modelo y `min_quality_tier` por rol).

## Fuentes vivas

freellm.net · models.dev · cheahjs/free-llm-api-resources · morphllm.com/best-ollama-models
