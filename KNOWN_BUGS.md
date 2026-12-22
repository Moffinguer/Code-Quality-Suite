# Errores conocidos

<!-- Convención: informal; tabla de defectos conocidos (fecha, dónde, síntoma, estado). Generada por code-quality-suite (git repo-files); edítala libremente. -->

Errores encontrados y aún no corregidos. Un error encontrado en una versión liberada se añade aquí
primero (`git bug-conocido`) y la fila llega a todas las ramas abiertas; la corrección después
actualiza o elimina la fila.

Estado: `open`; `fixing: <rama>`; `deferred: <version>`.

| Fecha | Dónde | Síntoma | Estado |
| --- | --- | --- | --- |
| 2026-11-23 | `ai-init.sh`, `qs-run.sh` | python3 no existe en Windows (solo `python`): settings.json nunca se genera, sin aviso | fixing: 7.1.1/cleanup/python_cmd |
| 2026-11-15 | puerta, otras herramientas de copia temporal | juliaformatter, mh-style, bicep-format, ktlint, rubocop, sqlfluff... pueden perder la configuración del proyecto en modo comprobación | deferred: documentado en TROUBLESHOOTING |
| 2026-11-14 | primer push a GitHub | pre-push encontró 328 hallazgos previos de la puerta en 268 ficheros | deferred: limpieza de línea base 6.1.x |
| 2026-11-16 | `children_pending` (git-flow-lib.sh) | cuenta los hijos SPIKE, REVIEW y CHECKPOINT como pendientes, y bloquean su ORIGINAL padre de integrarse | open: filtrarlos cuando lleguen las ramas creadoras |
| 2026-11-21 | `install.sh` / limpieza de imágenes (`qs_clean_old_images`) | instalar una versión borra las imágenes de todas las demás versiones de la máquina | open: conservar las imágenes que aún usan repositorios o ramas locales |
| 2026-11-21 | release con alias locales al repo | alias y hooks ejecutan los scripts de la rama activa; en un ORIGINAL antiguo los scripts viejos fallan (`unknown option --ot`) y la release de la OT borra la rama que tiene los scripts nuevos | open: solución provisional, liberar desde un HEAD suelto en la punta |
| 2026-11-21 | fusión de ajustes de `git ia` (ai-init.sh, settings-merge.py) | falla en un worktree (`.git` es un fichero); un BOM o comentarios abortan `git ia`; una fila retirada igual a una fila deny del usuario se elimina; los duplicados se mantienen | fixing: 6.0.0/special/permissions |
| 2026-11-21 | etiqueta de release de OT (`ot/<v>/<ot>`) | la lista pública de etiquetas mezcla etiquetas de OT con etiquetas de versión; solo se quieren las de número de versión | open: solución provisional con una referencia oculta (`refs/ot/...`); corrección de código antes de la release 6.0.0 |
| 2026-11-21 | `si_merge_refusal` (special-integra.sh) | el rechazo nombra la rama dos veces; una fusión fast-forward salta pre-merge-commit | open (bajo) |
| 2026-11-21 | `qs_publish_rename` (autopublish) | el renombrado atómico cae a borrar-viejo y subir-nuevo; si se rechaza el nombre nuevo, origin pierde la rama | fixing: 6.0.0/special/autopublish |
| 2026-11-21 | `special_path_match` (reglas de hooks) | lanza una subshell por glob y fichero: unos 0,25 s por fichero en Git Bash (200 ficheros = 51 s) | fixing: 6.0.0/special/hooks_rules |
| 2026-11-22 | `bootstrap.sh` / `qs-init.sh` ejecutan `install.sh` directamente | el índice guarda install.sh y bootstrap.sh como 100644 (core.fileMode=false en Windows): en un checkout Linux `git iniciar` falla con "Permission denied" | open (medio): fijar el modo en el índice o ejecutarlos con bash |
| 2026-11-22 | precomprobación de `git release --ot` | una final integrada y reubicada en local deja una copia equivalente en parches en origin; la release de la OT rechaza "local and origin diverged" | deferred: 7.2.1 (aceptar una rama cuya copia en origin es equivalente en parches) |
| 2026-11-22 | `git publicar --version` | el commit de develop y la etiqueta se hicieron en local, pero origin conservo el estado anterior | open: investigar en 7.2.1 |
| 2026-11-22 | `tests/unit/test_docs.py` DL1 vs imagen de la puerta | el render espera una insignia HTML en el README, pero el motor de la imagen 6.0.0 la rechaza ("not a semantic versión"); DL1 falla en README.md:3 | deferred: 7.2.1 |
| 2026-11-23 | releases y combinar etiquetas | las versiones 5.0.0-RC1 y 6.0.0 se liberaron (y se combinaron en 6.1.0) pero no tienen etiqueta: combinar borra las etiquetas locales de las versiones combinadas | deferred: 7.2.1 (etiquetar cada versión liberada, conservar y subir las etiquetas) |
| 2026-11-23 | vista previa de release de OT (`git changelog --ot`) | la lista de vista previa "From ... since ..." usa `--first-parent --no-merges` y muestra 1 de 3 cambios de una rama fusionada; el CHANGELOG.md escrito es correcto | open |
