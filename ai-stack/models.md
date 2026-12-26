# Model catalogue

The one list of the gateway models. **The line order of the Models table is the preference**: move a
line up to prefer that model in every role that names it. Then run
`python3 scripts/ai-models.py generate`, which writes `litellm/config.yaml`, `litellm/demo.yaml` and
`litellm/providers.yaml`. It is a Markdown table because one model is one line, GitHub shows it as a
table, and Python reads it without a YAML library.

## Data classes

- `data` is the highest class that a model may receive: `regulated`, `internal` or `public`.
  An empty cell means `public`.
- Above `public` only a `local` model or a `paid` endpoint that does not train on prompts.
  Free tiers, Bytez, NVIDIA NIM and DeepSeek are always `public`.
- A role never uses a model below its own class, also not as a fallback: the request fails.
- `on` = `no` keeps a model out of the gateway. Paid models are off: there is no API budget. Turn a
  `regulated` one on only if your contract allows that provider.

## Roles

`first` pins one model to the head of a role (`-` = the table order). `demo` columns are for
`demo.yaml`, the free setup.

| role | data | demo data | first | demo first |
| --- | --- | --- | --- | --- |
| role-lead | internal | public | - | - |
| role-dev | internal | public | - | - |
| role-review | internal | public | - | - |
| role-intern | public | public | - | - |
| role-long | public | public | - | - |
| role-local | regulated | regulated | - | - |

## Models

Price in USD per million tokens, input/output. `?` = not confirmed. Role names are written without
`role-`.

| name | provider | model | context | price | tier | data | on | roles | demo |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| claude-fable | anthropic | claude-fable-5-2 | 1M | 8/40 | paid | regulated | no | - | - |
| claude-opus | anthropic | claude-opus-5-6 | 1M | 4/20 | paid | regulated | no | lead, review | - |
| claude-sonnet | anthropic | claude-sonnet-5-6 | 1M | 2/10 | paid | regulated | no | lead, dev, review | - |
| claude-haiku | anthropic | claude-haiku-5-5 | 1M | 0.10/0.50 | paid | regulated | no | dev, intern | - |
| gemini-flash | gemini | gemini-3.8-flash | 1M | 0 | free | public | yes | intern, long | lead, dev, review, intern, long |
| deepseek-pro | deepseek | deepseek-v4-pro | 1M | 0.66/1.98 | paid | public | no | - | - |
| openrouter-glm | openrouter | z-ai/glm-5.3:free | 1M | 0 | free | public | yes | intern | lead, dev, review, intern |
| openrouter-nemotron | openrouter | nvidia/nemotron-3-ultra-550b-a55b:free | 1M | 0 | free | public | yes | intern | lead, dev, review, intern |
| nvidia-kimi | nvidia_nim | moonshotai/kimi-k3.1-pro | 1M | 0 | free | public | yes | - | lead, dev, review, intern |
| gemini-flash-lite | gemini | gemini-3.5-flash-lite | ? | 0 | free | public | yes | intern, long | intern, long |
| deepseek-flash | deepseek | deepseek-flash | 1M | 0.15/0.60 | paid | public | no | intern, long | intern, long |
| codestral | codestral | codestral-latest | ? | 0 | free | public | yes | - | dev |
| groq-gpt-oss | groq | openai/gpt-oss-120b | 131K | 0 | free | public | yes | intern | lead, dev, review, intern |
| cerebras-gpt-oss | cerebras | gpt-oss-120b | 131K | ? | paid | public | no | intern | lead, dev, review, intern |
| cerebras-qwen | cerebras | qwen-3.8-27b | 128K | ? | paid | public | no | - | - |
| sambanova-gpt-oss | sambanova | gpt-oss-120b | ? | 0 | free | public | yes | intern | lead, dev, review, intern |
| mistral-small | mistral | mistral-small-latest | ? | 0 | free | public | yes | intern | lead, dev, review, intern |
| github-gpt | github | openai/gpt-4.1-mini | 8K | 0 | free | public | yes | intern | lead, dev, review, intern |
| cohere-command | cohere_chat | command-a-03-2025 | ? | 0 | free | public | yes | intern | intern |
| openrouter-free | openrouter | openrouter/free | ? | 0 | free | public | yes | intern | lead, dev, review, intern |
| groq-gpt-oss-small | groq | openai/gpt-oss-20b | 131K | 0 | free | public | yes | - | - |
| free-pool | freellmapi | auto | ? | 0 | free | public | yes | intern | lead, dev, review, intern |
| bytez-qwen | bytez | Qwen/Qwen3-1.7B | ? | 0 | free | public | yes | - | - |
| huggingface-any | huggingface | * | ? | 0 | free | public | yes | - | - |
| cloudflare-any | cloudflare | * | ? | 0 | free | public | yes | - | - |
| local-coder | ollama | qwen2.5-coder:7b | 32K | 0 | local | regulated | yes | lead, dev, review, local | local |
