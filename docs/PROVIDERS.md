# Inventario de proveedores de modelos

> En desarrollo: el desarrollo con agentes de IA solo está probado y configurado con Claude Code.
> OpenCode y otros modelos, la pasarela de modelos y la base de datos de ai-stack aún no son
> funcionales.

Referencia para alimentar el enrutador y la base de datos. **Los límites cambian cada pocas
semanas**; las cifras son orientativas (verificadas ~ago 2026). Mantenla al día con los
agregadores del final.

Cuatro categorías: **gratuitos permanentes** (el sustrato), **créditos/prueba** (puntuales, para
evaluar), **de pago** (archivados para cuando haya ingresos) y **locales** (sin límite de API;
el límite es tu hardware).

## 1. Gratuitos permanentes (sin caducidad; el límite es la cuota)

| Proveedor | Ideal para | Límites gratuitos (orientativos) | Prefijo de LiteLLM | Tarjeta |
| ---------- | ---------- | -------------------------- | ---------------- | ------ |
| **Google Gemini** (AI Studio) | contexto grande, arquitectura | ~20 RPD/modelo, 1M de contexto; cuota **por proyecto, no por clave** | `gemini/` | No |
| **Groq** | velocidad (muchas llamadas cortas) | llama-3.3-70b: 30 RPM, 1,000 RPD, 100K TPD; llama-3.1-8b más generoso | `groq/` | No |
| **Cerebras** | generación de código muy rápida | ~1M de tokens/día (el más generoso en volumen); catálogo volátil | `cerebras/` | No |
| **NVIDIA NIM** (build.nvidia.com) | enorme variedad | 40 RPM; ~121 modelos gratuitos; algunos registran los prompts | `nvidia_nim/` | Verif. por teléfono |
| **GitHub Models** | prototipado, alternativa | 2,000 peticiones/día por usuario; bajo 15 RPM/150 RPD, alto 10 RPM/50 RPD; 8K de entrada/4K de salida | `github/` | No (PAT) |
| **Cloudflare Workers AI** | tareas auxiliares en el borde | 10,000 "neurons"/día; contexto pequeño; ~39 modelos | `cloudflare/` | No |
| **Mistral** | programación (Codestral, Devstral) | nivel Experiment siempre gratuito; **exige aceptar el entrenamiento** | `mistral/` | No |
| **Scaleway** (UE) | privacidad, UE (devstral, voxtral) | 100 RPM, 200K TPM, ~1M de tokens/cuenta | compatible con OpenAI (`api_base`) | No |
| **SambaNova** | modelos grandes (Llama 405B) | gratuito permanente 20 RPM / 20 RPD / 200K TPD por modelo (+$5 de crédito inicial) | `sambanova/` | No |
| **Cohere** | RAG, embeddings | clave de prueba ~100 peticiones/día (Command R+) | `cohere/` | No |
| **Z.ai / Zhipu** | experimentación | GLM-4.5/4.7-Flash realmente gratuitos, sin límite publicado | compatible con OpenAI | No |
| **OVHcloud AI** (UE) | alternativa en la UE | ~12 modelos gratuitos | compatible con OpenAI | No |
| **Hugging Face Inference** | más de 200 modelos abiertos | ~$0.10/mes de crédito gratuito | `huggingface/` | No |
| **OpenRouter** | UNA clave para muchos modelos | 20 RPM, **50 peticiones/día** gratuitas (1,000 si compras $10 de crédito) | `openrouter/` | No |
| **Pollinations** | texto+imagen+audio+vídeo | sin registro para lo básico; por hora e IP | compatible con OpenAI | No |

> Nota importante sobre Gemini: las cuotas son **por proyecto de Google, no por clave de API**;
> generar varias claves en el mismo proyecto NO multiplica la cuota.

## 2. Créditos / prueba (puntuales; para evaluar modelos de pago)

| Proveedor | Regalo inicial | Nota |
| ---------- | -------------- | ------ |
| **DeepSeek** | ~5M de tokens (~2,500 llamadas) | Después es muy barato; ideal como "primer paso de pago" |
| **SambaNova** | $5 (30 días) | Además del gratuito permanente |
| **AI21** | $10 (3 meses) | Familia Jamba |
| **Fireworks** | $1 al registrarse | -- |
| **NVIDIA NIM** | 1,000 créditos | Además del nivel gratuito por RPM |
| **Vercel AI Gateway** | $5/mes | Pasarela con crédito mensual |
| **Baseten** | $30 al desplegar | Para desplegar modelos |
| **Hyperbolic** | crédito | Acceso anticipado (DeepSeek-V3.1, Qwen3-235B) |

## 3. De pago - ARCHIVO para cuando haya ingresos

| Proveedor | Coste (orientativo) | Cuándo usarlo |
| ---------- | ------------------- | ---------------- |
| **DeepSeek** (API propia) | el más barato (céntimos/MTok) | primer salto de pago; sin los límites del nivel gratuito |
| **Anthropic Claude** | Opus ~$5/$25 por MTok | alta calidad en decisiones críticas |
| **OpenAI** | pago por token | ecosistema y herramientas |
| **Groq / Cerebras / Together / Fireworks** (de pago) | barato + rápido | volumen cuando se queda corto el nivel gratuito |

> Together AI **ya no tiene prueba gratuita**; Groq redujo las cuotas en 2026.

## 4. Modelos LOCALES (Ollama) - sin límite de API, límite = hardware

| Modelo | Tamaños | RAM aprox. (Q4) | Uso |
| ------- | ------- | ------------------ | ----- |
| **Qwen2.5-Coder / Qwen3-Coder** | 0.5B-32B | 7B~=6GB, 14B~=10GB, 32B~=20GB | el mejor para programar con pesos abiertos; el caballo de batalla |
| **DeepSeek-Coder-V2** | 16B | ~=10GB | generación de código |
| **Codestral** (Mistral) | 22B | ~=14GB | programación, autocompletado |
| **Devstral** (Mistral) | 24B | ~=15GB | **Ajustado para agentes** (uso de herramientas) |
| **Llama 3.1 / 3.3** | 8B / 70B | 8B~=6GB, 70B~=40GB+ | propósito general |
| **Gemma 3** | 4B-27B | 4B~=4GB, 27B~=18GB | de ligero a medio |
| **StarCoder2** | 3B-15B | según el tamaño | autocompletado, código repetitivo |

Regla práctica: un modelo local para el **trabajo de alto volumen** (código repetitivo, pruebas,
documentación, refactorizaciones mecánicas) y reserva los buenos gratuitos o de pago para las
**decisiones** (arquitectura, errores difíciles).

## Reparto legítimo por tipo de tarea

| Nivel de la tarea | Calidad | Proveedores sugeridos |
| ------------ | --------- | --------------------- |
| Arquitectura / contexto grande / errores difíciles | ALTA | Gemini, (de pago: Claude/DeepSeek) |
| Generación rápida de código / iteración | MEDIA | Cerebras, Groq |
| Código repetitivo / pruebas / docs / refactorizaciones masivas | BAJA/volumen | **Local (Ollama)**, Groq 8B |
| Alternativa / razonamiento de contraste | -- | GitHub Models, NVIDIA NIM, OpenRouter |
| Tareas auxiliares (embeddings, clasificación, resúmenes) | -- | Cloudflare Workers AI, Cohere |

## Ética y legalidad (importante)

- Usa **solo niveles gratuitos legítimos**. Nada de rotar cuentas, usar varias claves para
  esquivar cuotas ni cuentas falsas: es frágil, incumple las condiciones de uso y acaba en un
  bloqueo. (En Gemini ni siquiera funcionaría: la cuota es por proyecto.)
- Algunos proveedores piden **verificación por teléfono** (NVIDIA, Mistral) como medida
  legítima contra el abuso.
- Principio de la comunidad: no extraer datos, no revender, no abusar. Estos recursos existen
  porque se respetan.
- Camino realista: **$0 en gratuito para prototipar y validar -> primeros ingresos -> DeepSeek o
  Claude de pago para la calidad**. Lo gratuito tiene un techo honesto.

## Fuentes vivas (para mantener este inventario al día)

- `freellm.net` - más de 30 proveedores, estado en línea en vivo.
- `models.dev` - catálogo con una API JSON (para el generador automático).
- GitHub: `amardeeplakshkar/awesome-free-llm-apis`, `cheahjs/free-llm-api-resources`,
  `mnfst/awesome-free-llm-apis`, `CYBIRD-D/FREE-LLM-API-Provider`.
