# Estilo de código y documentación

Comentarios mínimos, en inglés, fáciles de localizar con `grep`.

## Principios

- Comenta solo cuando el código NO se explica por sí mismo. Primero los nombres y la estructura;
  los comentarios son la excepción, no la regla.
- Explica el POR QUÉ (decisiones no evidentes), nunca narres el QUÉ que el código ya dice.
- El código, los comentarios, los docstrings y los mensajes de log van en inglés. Los
  ficheros estándar de la raíz (README, INSTALL...) también: es la lengua común de quien desarrolla.
  Los manuales de `docs/` van en español.

## Anclas localizables con grep

| Ancla | Significado | Búscala con |
| -------- | --------- | ----------- |
| Primera línea de comentario de un fichero | propósito del fichero en una línea | `grep -rn '^# [a-z-]*\.'` |
| `why:` | razón de una decisión no evidente | `grep -rn 'why:'` |
| Docstrings de Python | contrato del módulo o la función | `grep -rn 'def \|"""'` |

## Por lenguaje

- **Bash**: cabecera del fichero = una línea `# <name> - <purpose>`. Una función lleva una sola
  línea encima SOLO si su nombre no basta. Decisiones no evidentes: `# why: ...`.
- **Python**: docstring de módulo + docstrings en las funciones no triviales. Sin narración en
  línea.
- **SQL**: un comentario `--` de una línea sobre una tabla solo si su propósito no es evidente.
- **Dockerfile/YAML**: cabeceras de sección de una línea; `# why:` para los pasos no evidentes.
