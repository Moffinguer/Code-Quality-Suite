# Política de seguridad

<!-- Convention: GitHub security policy (https://docs.github.com/en/code-security/getting-started/adding-a-security-policy-to-your-repository). -->

## Versiones soportadas

| Versión | Soportada |
| --- | --- |
| 2.6.x | sí |
| anteriores | no: actualiza con `git actualizar-suite` ([INSTALL.md](INSTALL.md)) |

## Notificar una vulnerabilidad

No abras una incidencia pública ni publiques detalles. Escribe al mantenedor indicado en
[MAINTAINERS.md](MAINTAINERS.md) con la versión de la suite (`cat VERSION`), los pasos para
reproducirla y el impacto que esperas. Recibirás respuesta en <!-- qs:fill: response time, e.g. 5 working days -->,
y acordamos la fecha de la corrección y la de la divulgación.

## Cómo protege la suite tu código

| Area | Medida |
| --- | --- |
| Contenedor de análisis | `--network none --read-only --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp`, un contenedor desechable por comprobación (`--rm`), el usuario del host en Linux |
| Acceso al repositorio | el árbol de trabajo solo en lectura-escritura durante un commit (formateo); el almacén de objetos en solo lectura; un push comprueba una copia exportada |
| Red | solo al construir la imagen, cuando se instala un lenguaje por primera vez; las comprobaciones son sin conexión |
| Cadena de suministro | cada herramienta y runtime fijado a una versión, apt desde una instantánea fechada de Ubuntu, bloqueo por digest de la imagen base, fijaciones `sha256=` donde se conocen; `tools/check-versions.py` revisa las actualizaciones |
| Secretos | la puerta bloquea claves privadas (integrado) y formatos de secretos conocidos (Gitleaks); ningún secreto entra en una imagen ni en un Dockerfile |
| Pasarela de IA | claves solo en `ai-stack/.env` (nunca commiteado); LiteLLM fijado a una etiqueta revisada (PyPI 1.82.7 y 1.82.8 estaban comprometidas) |

## Reglas para código regulado

- El código regulado nunca va a niveles gratuitos ni a ningún servicio que entrene con los prompts:
  solo modelos locales (`role-local`, Ollama) o endpoints de pago que no entrenen con ellos.
- Una suscripción de Claude solo se usa dentro del cliente oficial de Claude Code.
- Los niveles gratuitos y la demo de IA (`LITELLM_CONFIG=demo.yaml`) son solo para código publico o
  inventado.
- Nunca uses claves de API filtradas o publicas.
