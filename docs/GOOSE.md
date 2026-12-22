# Goose - instalación y configuración (capa de agentes de IA)

> En desarrollo: el desarrollo con agentes de IA solo está probado y configurado con Claude Code.
> OpenCode y otros modelos, la pasarela de modelos y la base de datos de ai-stack aún no son
> funcionales.

Goose es el entorno de ejecución de agentes de código abierto que usamos en lugar de un
orquestador propio. Se ejecuta en local (aplicación de escritorio + CLI), habla con más de 25
proveedores de modelos y con modelos locales mediante Ollama, y admite una jerarquía director ->
subagentes: un modelo potente planifica y los modelos baratos o locales hacen la mayor parte del
trabajo (rangos por modelo, para minimizar el coste).

> Desde la 2.1 el camino principal es Claude Code con subagentes por rol más la pasarela local
> (`docs/AI-SETUP.md`). Goose sigue siendo un entorno de ejecución alternativo; apúntalo a la
> pasarela (sección 6) para que use los mismos roles, alternativas y presupuestos.

## 1. Instalación

- Aplicación de escritorio o CLI desde la documentación oficial de Goose (goose-docs.ai). En
  macOS/Linux la CLI se instala con el script oficial; en Windows usa la aplicación de escritorio
  o WSL.
- Verifica: `goose --version`.

## 2. Configurar los proveedores (tus claves de API)

Ejecuta `goose configure` y añade los proveedores de los que tengas clave: Anthropic, OpenAI,
Google Gemini, DeepSeek, Groq, OpenRouter, etc. Goose guarda las claves (fichero de
configuración / llavero del sistema), no este repositorio.

Modelos locales (sin coste de API, límite = tu hardware):

```text
# install Ollama, then:
ollama pull qwen3-coder      # or llama3.3, qwen3, devstral...
# add Ollama in `goose configure` as an OpenAI-compatible provider:
#   base URL http://localhost:11434
```

## 3. Niveles de modelo (los "rangos") para minimizar el coste

Dos mecanismos, usa ambos:

- **Reparto director / trabajador**: pon un modelo potente como director (planificación y
  decisiones) y uno más barato o local como trabajador (ejecución). Es la forma más rápida de
  repartir el coste en 2 niveles.
- **Recetas**: define una receta por rol (orquestador, arquitecto, backend, pruebas, código
  repetitivo), cada una con su propio prompt (tu `AGENTS.md`), herramientas y modelo. Apunta los
  niveles bajos a modelos gratuitos o locales y el nivel superior a un modelo potente.

Correspondencia sugerida (ajústala a tus claves):

| Rango | Rol | Nivel de modelo |
| ------ | ------ | ----------- |
| 0 | Orquestador / arquitecto | potente (de pago, o el mejor gratuito) |
| 1 | Backend / frontend / BD | gratuito bueno (Groq/Cerebras/Gemini) |
| 2 | Pruebas / código repetitivo / docs | gratuito barato o local (Ollama) |

## 4. Jerarquía / equipos

Una receta director descompone un requisito y delega en subagentes que se ejecutan en paralelo;
los subagentes pueden ser incluso otros agentes de programación (Aider, Claude Code) mediante el
Agent Client Protocol.

Nota de fiabilidad (de pruebas de 2026): la descomposición autónoma multidominio con modelos
gratuitos o locales se desvía pasados ~2-3 traspasos. Mantén puntos de control humanos y acota
cada trabajador a una tarea concreta; no esperes un organigrama totalmente autónomo.

## 5. Qué modelos conectar

Véanse `docs/PROVIDERS.md` (inventario gratuito / freemium / de pago / local) y
`docs/MODELS.md` (modelos asignados a niveles).

## 6. A través de la pasarela (alternativa / enrutamiento)

Arranca `ai-stack` (`docs/AI-SETUP.md`, sección 3) y añádelo en `goose configure` como proveedor
compatible con OpenAI: URL base `http://localhost:4000/v1`, clave de API = tu clave virtual de
LiteLLM (`QS_GATEWAY_KEY`), modelo = un alias de rol (`role-dev`, `role-intern`, `role-local`). La
petición de un rol se encadena entonces entre proveedores (alternativas en
`ai-stack/litellm/config.yaml`).
