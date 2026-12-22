# Hoja de ruta

Ideas y objetivos de la suite. No están ligados a una versión; el trabajo planificado vive en la
especificación de cada versión, y el changelog registra lo que se ha entregado.

## Modelo de ramas y releases

- Limpieza de ramas temporales: `git integra` borra las finales al momento; `git release` audita el árbol.
- Ramas `FEAT_` y `BUG_` fuera de los árboles de versión, agrupadas en una versión bajo demanda.
- Ramas HOTFIX, REPRO y BACKPORT (decidir antes la política de la rama principal).
- Debatir nuevos tipos de rama: snapshot, beta, experimental.
- Detector de solapes `git solape`, si aún no está construido.
- Tipos adicionales de Conventional Commits más allá del conjunto actual.
- Integración con la forja (apartada el 2026-12-21 por excesiva por ahora): incidencias, hitos y Projects por OT y funcionalidad, sobre la capa de forja de la 8.0.0; estudio y MVP en [docs/research/forge-github.md](docs/research/forge-github.md).
- Flujo híbrido (`branches.flow: hybrid`), tras integrar las versiones en vuelo (7.1.1, 7.2.0 y 8.0.0): squash solo en las hojas (cada tarea final es un commit) y `merge --no-ff` en cada frontera hacia su ORIGINAL (módulo, OT, versión, develop), de modo que el grafo muestra de donde vino cada cambio aunque se borren las ramas, y `git log --first-parent` da una entrada por componente, OT o versión; las etiquetas marcan cuando llegó una versión a develop y a main. Requiere adaptar `git integra`, `git publicar`, `git release` y las comprobaciones FG4/G1.
- Prueba real de la release con un repositorio Maven: versión de `pom.xml` y el driver de fusión.

## Puerta de calidad

- Batería de tests en los hooks (`.quality-tests`): conjunto rápido en pre-push, ejecución completa en CI.
- Limpieza de línea base de los hallazgos que la puerta ya reporta en código antiguo.
- Otras herramientas de copia temporal en modo comprobación.
- Formateadores para JSP y PL/SQL cuando exista uno fiable.
- Motor: `detect_language` omite los ficheros cuyo lenguaje ya está detectado.
- Piloto: una rama por lenguaje que reescribe las configuraciones de linter y formateador a partir de las de la comunidad.
- Piloto: ramas BUG_ para los bugs conocidos abiertos.
- Trabajo aplazado: `refactor_tests` y `format_branch`.
- Retrospectiva: novedad, huecos, más niveles de calidad, herramientas y parsers propios.

## IA y agentes

- Agentes en paralelo e ingeniería de prompts.
- Soporte de agentes más allá de Claude Code: OpenCode, otros modelos, la pasarela y la base de datos de ai-stack.
- Capa de IA ([docs/AI-SETUP.md](docs/AI-SETUP.md)): llevar las notificaciones de los clientes a la bandeja de entrada.
- Skills que leen la bandeja de conocimiento una vez alimentada.
- [Paso 4](docs/KNOWLEDGE-FLYWHEEL.md) del volante con LangGraph: triaje, worker, puerta, lecciones.
- Orquestación de micro-tareas: el líder planifica tareas atómicas para agentes baratos, una ejecución de tests por lote.
- Jerarquía de agentes según el riesgo del cambio, con modelos de pago solo en los niveles altos.
- Un catálogo de modelos en base de datos, para definir y reordenar modelos sin editar YAML.
- Cada sesión de la configuración de IA usa los plugins ponytail y caveman.
- Plugins que llaman a modelos de otras plataformas, para mejorar rendimiento y coste.
- Una herramienta o plugin de memoria de proyecto para que los agentes conserven el estado entre sesiones.
- Una herramienta o plugin integrado con Claude que convierta cada fichero compartido a Markdown.

## Forja y CI

- Rulesets y comprobaciones remotas de hooks en el servidor.
- Integración con forjas, GitHub primero: un módulo de proveedor por forja; los hosts desconocidos quedan desactivados.
- Vista de proyecto por versión, una incidencia por rama de funcionalidad, un hito por versión.
- Estudiar primero los límites de la API de GitHub.
- Comprobaciones en servidor del modelo de ramas y de los ficheros del repositorio en pipelines de Azure DevOps.

## Plataformas e instalación

- Soporte completo para Linux, Windows y macOS.
- Carpeta de configuración central por máquina, enlazada con enlaces simbólicos en cada repo (copia si los enlaces están bloqueados).
- Instalación en Windows 11 según [INSTALL.md](INSTALL.md): comprobar si los hooks pasan a ser enlaces simbólicos o stubs.
- Limpieza de imágenes que conserve las que están en uso; `rules_upgrade` la ejecuta.
- Fijar el `sha256` de cada descarga en cuánto la primera construcción real los imprima.

## Documentación

- Cadena de redacción del changelog: DOCS escribe el changelog.
- Manual de usuario completo.
