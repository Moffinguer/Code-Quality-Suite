---
name: informe-visual
description: usar al terminar una oleada, una version o cuando el humano pida ver el estado. Muestra en un visual compacto los tests preparados, las funciones definidas y la estrategia general.
---

# Informe visual

Cuando termina una oleada, una version o el humano pide ver el estado, presentar un solo visual
compacto. El texto va fuera del visual y es corto (ver `salida-concisa`).

## Que muestra el visual

1. Tests preparados: casos de hooks y unitarios nuevos, con su recuento (p. ej. `hooks: 12 casos, unitarios: 34`).
2. Funciones definidas, agrupadas por prefijo (`fc_*`, `forge_*`, `publish_*`...), con recuento por grupo.
3. Estrategia general como flujo: cola -> ramas -> agentes -> bateria -> integra -> release.

## Como obtener los datos

Usar la base y el tip de la oleada (`<base>` y `<tip>`). No tocar el arbol de trabajo:

- Tests nuevos: `git diff --name-only --diff-filter=A <base> <tip> -- tests`
- Funciones nuevas: `git diff <base> <tip>` y buscar lineas anadidas:
  - shell: `grep -E '^\+[a-z_][a-z0-9_]*\(\) \{'`
  - Python: `grep -E '^\+def '`
  Agrupar por el prefijo anterior al primer `_`.
- Recuento: contar con `wc -l` o `sort | uniq -c`, nunca a mano.

## Formato

- Una tabla o un diagrama inline en el chat: una seccion por punto, cada una con sus cifras.
- Si el cliente dispone de pagina o artifact para visuales, usarla y dar el enlace en una linea.
- Un solo visual por informe. No repetirlo en cada paso.
- Sin emojis. Nombres de rama completos cuando identifiquen la oleada.

## Reglas

- Solo lectura: no crea ramas, commits ni ficheros de informe.
- Si un dato no se puede obtener (base o tip ausentes), decirlo en una linea. No inventar cifras.
- Las cifras son las que devuelve git, no estimaciones.
- Al final, el resumen de lectura rapida solo si hay duda o una decision pendiente del humano.
