# Errores conocidos

<!-- Convención: informal; tabla de defectos conocidos (fecha, dónde, síntoma, estado). Generada por code-quality-suite (git repo-files); edítala libremente. -->

Errores encontrados, corregidos o no. Un error encontrado en una versión liberada se añade aquí
primero (`git bug-conocido`) y la fila llega a todas las ramas abiertas; la corrección después
actualiza o elimina la fila.

Estado: `open`; `fixing: <rama>`; `deferred: <version>`; `fixed: <version>`.

| Fecha | Dónde | Síntoma | Estado |
| --- | --- | --- | --- |
| 2026-11-15 | puerta, otras herramientas de copia temporal | juliaformatter, mh-style, bicep-format, ktlint, rubocop, sqlfluff... pueden perder la configuración del proyecto en modo comprobación | deferred: documentado en TROUBLESHOOTING |
| 2026-11-14 | primer push a GitHub | pre-push encontró 328 hallazgos previos de la puerta en 268 ficheros | deferred: limpieza de línea base 6.1.x |
| 2026-11-22 | `git publicar --version` | el commit de develop y la etiqueta se hicieron en local, pero origin conservo el estado anterior | open: sin reproducir ni verificar |
