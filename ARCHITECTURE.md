# Arquitectura

<!-- Convention: arc42 (https://arc42.org/), shortened; C4 model (https://c4model.com/) levels in the diagrams. -->

## 1. Objetivos y contexto

Una puerta de calidad local y determinista para cada repositorio de la máquina del desarrollador,
con independencia de quién escriba el código (una persona o un agente de IA), más el flujo de
trabajo que la rodea: modelo de ramas, versiones, releases, ficheros estándar del repositorio y
una capa de agentes de IA que debe pasar la misma puerta.

**Estado de este documento.** Describe el sistema a fecha de **6.1.0 + 7.0.0**. No todo está
construido todavía; cada sección indica qué parte describe:

| Marca | Significado | Fuente |
| --- | --- | --- |
| built | en el árbol de este documento (suite 4.2.1 en `develop`) | el código |
| 6.1.0 | flujo squash, bloque `Files:`, release de OT y de versión, sandbox TESTING (5.0.0-RC1); ramas especiales, publicar al crear, actualización de reglas, flujo de agentes (6.0.0). Desarrolladas en sus propios árboles de ramas, combinadas en 6.1.0, **aún no en `develop`** | `docs/5.0.0-RC1/spec.md`, `docs/6.0.0/spec.md` |
| 7.0.0 | ajustes de GitHub como código, GitHub Actions que repiten las comprobaciones locales, biblioteca común de comprobaciones. **Especificado, no construido** | `docs/7.0.0/spec.md` |

```text
 developer / AI agent ──git commit / push──> git hooks (host) ──docker run──> engine (container)
         │                                        │                               │
         └──git aliases (np, release...)──> git-rama.sh (host) ──docker run──> engine tools
                                                  │                         (pom.xml, CHANGELOG)
 CI pipeline ──scripts/ci-check.sh──> same engine, same rules
 AI agents ──LiteLLM gateway (ai-stack)──> model providers / local Ollama
```

## 2. Restricciones

| Restricción | Consecuencia |
| --- | --- |
| El código de la clase de datos `regulated` no se envía nunca a servicios que entrenan con los prompts | la puerta corre sin conexión; los roles de IA para código real usan solo endpoints de pago sin entrenamiento o modelos locales |
| Windows 11 + Git Bash + Docker Desktop como plataforma principal | solo bash (sin jq, sin opciones solo de GNU), rutas del anfitrión mediante `cygpath`, stubs cuando no se permiten enlaces simbólicos |
| Sin runtimes locales en los proyectos | cada herramienta vive en la imagen; el anfitrión solo necesita git y docker |
| Reproducible | herramientas fijadas por versión, apt desde una instantánea fechada, digest de la imagen base bloqueado |
| Herramientas sin conexión al comprobar | red solo durante `docker build` (lenguaje nuevo) |
| Secretos nunca en imágenes ni repositorios | `ai-stack/.env` es local; la puerta bloquea claves privadas y formatos de secreto conocidos |

## 3. Bloques de construcción

| Bloque | Dónde | Responsabilidad |
| --- | --- | --- |
| Hooks | `hooks/` (una copia por máquina, enlazada en cada repositorio) | recogen los ficheros, preparan y restauran ediciones parciales, llaman al motor, bloquean |
| Motor | `engine/qs.py` + módulos | clasifica ficheros, puerta de codificación y mojibake, fichero de reglas, configuraciones nativas, pipelines por lenguaje, comprobaciones del repositorio, herramientas de versión, changelog y ficheros estándar |
| Catálogo | `registry/src/*.py` -> `registry.json` | lenguajes, subtipos, herramientas, roles, instalaciones, niveles |
| Instalador | `install/qs-install`, `scripts/ensure-langs.sh`, `scripts/build-image.sh` | añade una capa de imagen con las herramientas de lenguajes nuevos, bajo un bloqueo de toda la máquina |
| Flujo de ramas | `scripts/git-rama.sh`, `git-flow-lib.sh`, `merge-version.sh` | alias de git: árbol, integración, versiones, release, combinar; merge driver para los ficheros de versión |
| Ficheros del repositorio | `engine/repofiles.py`, `changelog.py`, `maven.py`, `semver.py` | generan y validan README, CHANGELOG, VERSION ...; versiones en pom.xml |
| Configuración de la máquina | `install.sh`, `bootstrap.*`, `git-integration/`, `scripts/qs-update.sh` | instalar, clonar, actualizar, reapuntar repositorios |
| Capa de IA | `ai-template/`, `scripts/ai-*.sh`, `ai-stack/` | ficheros de agentes y skills por repositorio; pasarela de modelos con roles y alternativas |

### 3.1 Capas (resumen)

Los bloques se entregan en cuatro capas; cada una aporta valor por sí sola. Orden recomendado:
1, CI, 2, 3, 4.

| Capa | Bloques | Qué aporta |
| --- | --- | --- |
| 1 Puerta de calidad | Motor, Catálogo, Instalador | 184 lenguajes: una comprobación de sintaxis, un formateador y linters por lenguaje, al nivel fijado en `.quality-rules.json` |
| 2 Hooks locales de Git | Hooks, Flujo de ramas, Ficheros del repositorio | `pre-commit` formatea y bloquea, `pre-push` vuelve a comprobar en modo check, `commit-msg` exige Conventional Commits, `prepare-commit-msg` precarga el mensaje |
| 3 CI/CD | `scripts/ci-check.sh`, `examples/ci/` | el mismo motor sobre los ficheros cambiados de una PR; los hooks locales se saltan con `--no-verify`, la CI no. 7.0.0 añade GitHub Actions (sección 7) |
| 4 Desarrollo asistido por IA | Capa de IA | todo código generado por IA pasa la misma puerta antes de entrar en el repositorio (sección 3.2) |

### 3.2 Esqueleto de agentes

*Tabla de roles copiada de `ai-template/AGENTS.md`; pasos del skill `team-flow`.* **Estado:
construido (4.2.1).** Los permisos de 6.1.0 se marcan como tales. Los subagentes de Claude Code
no pueden lanzar otros subagentes, así que solo la sesión principal (el lead, también analista de
negocio) delega. Los roles viven en `.claude/agents/`; OpenCode recibe los mismos en
`.opencode/agents/`.

| Rol | Modelo | Qué hace | Puede ejecutar | Nunca |
| --- | --- | --- | --- | --- |
| sesión principal (lead, analista de negocio) | el más potente disponible | lee `dev_documents/`, delega, crea e integra ramas, escala al humano | `git np`, `nr`, `es`, `convertir-padre`, `integra` | escribe código extenso él mismo |
| systems-analyst | opus | spec, plan, árbol de ramas para `git es -n`, una tarea por rama final, sugerencias para conflictos de merge | git de solo lectura; 6.1.0: ejecuta `git es`, `np`, `nr`, `integra` | edita código fuente |
| developer | sonnet | implementa una tarea en su propia rama final; puerta y hooks antes de la revisión | commits, `git subir`, la puerta; 6.1.0: puede crear ramas CHECKPOINT | hace merge en un ORIGINAL |
| reviewer | opus | revisa diffs contra normas y reglas de calidad | git de solo lectura; 6.1.0: commits en ramas REVIEW | edita código |
| qa | sonnet | pruebas, ejecuciones de la puerta, comprobaciones de regresión; los hallazgos abren el ciclo `<final-branch>/bugfix` | la puerta, pruebas; 6.1.0: ejecuta `git tests` y `git revision` | cambia código de producción |
| docs-writer | haiku | documentación a partir de recetas | commits en su rama | inventa requisitos |
| intern | haiku | código repetitivo, renombrados, pequeñas ediciones mecánicas | commits en su rama | toca código de seguridad |
| external-worker | haiku | entrega tareas baratas y no reguladas a otros modelos mediante la pasarela | roles de la pasarela | envía datos regulados |

La columna "Puede ejecutar" resume `team-flow` y `branch-workflow`. Las filas de permisos por
agente salen de `oc_bash_rules` en `scripts/ai-sync.sh` (y de `ai-template/.claude/settings.json`),
no de ajustes por agente.

*Flujo del skill `team-flow`.*

```text
humano ── requisitos ──> lead (analista de negocio) ── requisitos, procesos ──> systems-analyst
                                                                                     │ spec.md, plan.md
                          el humano aprueba la spec y luego el plan <────────────────┘
lead: git es -n, luego git es  (crea el árbol de ramas)
  ├─> developer (un worktree por rama final): código, puerta, git subir
  │     ├─> qa: hallazgos en docs/<v>/<req>/bugfix.md
  │     │     └─> lead: git convertir-padre + git nr bugfix; el developer corrige; qa otra vez, hasta limpio
  │     └─> reviewer: veredicto
  └─> lead: git integra, de abajo arriba; el humano aprueba cada merge
humano: git release (6.1.0: la release de OT sigue escribiendo el CHANGELOG), git publicar
```

Puntos de control humanos: aprobar la spec, aprobar el plan, aprobar cada merge (de abajo arriba)
y el merge en `develop`. El contexto compartido (`dev_documents/`, `docs/<v>/`) está ignorado por
git y existe solo en el worktree principal: el lead pasa rutas absolutas. Los modelos distintos de
Claude trabajan como developers mediante `role-dev` de OpenCode o `external-worker`, solo con
datos no regulados. La pasarela (`ai-stack/`, LiteLLM) asigna roles a proveedores y alternativas;
aún no es funcional para agentes distintos de Claude Code (trabajo en curso, véase
[docs/AI-SETUP.md](docs/AI-SETUP.md)).

### 3.3 Comandos y ramas

*Árbol de ramas copiado de [docs/GIT-WORKFLOW.md](docs/GIT-WORKFLOW.md) ("Modelo de ramas").*

```text
develop
├─ 6.22.6/ORIGINAL                         versión (siempre padre; Semantic Versioning)
│  └─ 6.22.6/188858/ORIGINAL               OT 188858
│     └─ 6.22.6/188858/RF001/ORIGINAL      requisito RF001
│        ├─ 6.22.6/188858/RF001/login      rama final
│        └─ 6.22.6/188858/RF001/bank/ORIGINAL
│           ├─ 6.22.6/188858/RF001/bank/bugfix
│           └─ 6.22.6/188858/RF001/bank/payments
└─ 6.22.6-SNAPSHOT/ORIGINAL                otro árbol de versión a su lado (git nueva-version)
   └─ 6.22.6-SNAPSHOT/188858/ORIGINAL ...
```

*Pipeline de commit copiado de [README.md](README.md) ("Qué ocurre").*

```text
git commit
  └─ pre-commit hook
       ├─ codificación de cada fichero preparado: UTF-8, sin mojibake  ── se detiene aquí si falla
       ├─ detecta los lenguajes de los ficheros preparados (motor, sin conexión)
       ├─ ¿faltan herramientas? → añade una capa de imagen (red, una vez por lenguaje)
       └─ docker run --network none --read-only … engine run <files>
            ├─ reglas: .quality-rules.json (+ configuraciones nativas generadas a partir de él)
            ├─ por lenguaje, en paralelo: sintaxis → marcar → formatear → lint → profundo
            ├─ comprobaciones del repositorio: secretos, marcas de conflicto, VERSION / CHANGELOG / badge del README
            └─ los ficheros formateados se vuelven a preparar en el mismo commit; log: .git/quality-suite/
```

Quién ejecuta cada comando y en qué nivel del árbol:

| Nivel | Comando | Quién | Efecto |
| --- | --- | --- | --- |
| develop -> versión | `git np <version>` (o `patch`, `minor`, `major`) | lead | crea `<v>/ORIGINAL` y su commit de versión |
| versión, OT, requisito | `git np <name>`, `git es` | lead | ramas padre (`<carpeta>/ORIGINAL`); `git es` crea un árbol entero |
| rama final | `git nr <name>` | lead | (built) crea la rama final; los developers nunca crean ramas; en 6.1.0 pueden crear ramas CHECKPOINT |
| rama final | commits, `git subir` | developer (qa corrige en `bugfix` igual) | los hooks se ejecutan; `git subir` rebasa la rama final sobre su ORIGINAL |
| final -> ORIGINAL | `git integra -m ... -m ...` | lead, tras qa y reviewer; el humano aprueba | built: merge. 6.1.0: UN commit squash con `Commits:`, `Files:`, `Refs:` por nivel, de abajo arriba |
| fin de OT | `git release` en la OT | humano | 6.1.0: RELEASE de OT `<v>/<ot>/RELEASE` con sus líneas de CHANGELOG (la release de OT sigue escribiendo el CHANGELOG), tag `ot/<v>/<ot>`, subárbol borrado |
| fin de versión | `git release` (6.1.0: `--version <v>`) | humano | built: `<v>/RELEASE` con VERSION, CHANGELOG.md, badge. 6.1.0: se rechaza hasta que cada OT tenga su RELEASE; tag |
| a develop | `git publicar`, `git combinar` | humano | built: merge en develop y tag. 6.1.0: rebase sobre develop, UN commit |

**Novedades de 6.1.0 (especificadas, aún no en `develop`).** `Files:` lista cada fichero de cada
commit; la línea del changelog es `- <Subject> (<short hash>; <OT>)`. **TESTING**
(`<nivel>/TESTING`) es una rama desechable que fusiona varias ramas para probarlas juntas y nunca
se integra (`git testing crear`, `estado`, `repartir`).

**Ramas especiales (6.1.0).** Nombres reservados en MAYÚSCULAS con reglas propias, todos leídos de
`branches.special` en `.quality-rules.json`: MIGRATION y DOCS a nivel de versión (en 6.1.0 la
release de OT sigue escribiendo el CHANGELOG; el modo en que DOCS escribe el changelog,
`git changelog --escribir`, está APLAZADO a una versión posterior y no está construido);
REFACTOR, FORMAT, TESTS y SPIKE como controles para personas; ATTEMPT-n, REVIEW-`<task>`,
QUARANTINE-`<task>` y CHECKPOINT-`<task>` como controles para agentes; TESTING como arriba. Los
hooks, `git arbol`, `git ayuda` y los permisos de los agentes leen la misma tabla. Cada rama que
crea un comando de la suite se publica justo después (`publish_on_create`; CHECKPOINT nunca).

## 4. Vista de ejecución

**Commit.** `pre-commit` lista los ficheros preparados, aparta las ediciones sin preparar,
instala los lenguajes que faltan (`ensure-langs`) y ejecuta `docker run --network none
--read-only` del motor con el repositorio en `/workspace` y el almacén de objetos de solo lectura
en `/qs-git`. El motor comprueba primero la codificación (se detiene ante un problema y lista los
ficheros), sincroniza el fichero de reglas, ejecuta los pipelines por lenguaje en paralelo
(sintaxis -> marcar -> formatear -> lint -> profundo) y las comprobaciones del repositorio; el
hook vuelve a preparar los ficheros formateados y restaura las ediciones sin preparar.

**Push.** `pre-push` comprueba el modelo de ramas, exporta el árbol enviado (`git archive`),
ejecuta el motor en modo check contra la base remota y después las pruebas del proyecto y el
comando pesado.

**Árbol de versión.** `git np 6.22.6` crea `6.22.6/ORIGINAL` y, sin hacer checkout, un commit que
escribe la versión: los ficheros se extraen (`git archive`), el motor los edita en el contenedor
(`version-set`) y se confirman con `git commit-tree`.

**Release (built).** `git release` analiza el árbol, crea `<version>/RELEASE`, confirma la versión,
la entrada de CHANGELOG.md (a partir de los merges de integración, `release-notes`) y el badge del
README, lo sube y borra el resto del árbol. `git publicar` lo fusiona en develop, etiqueta y lo
borra. `git combinar` rebasa varias ramas RELEASE en un worktree temporal.

**Release (6.1.0, aún no en `develop`).** Dos pasos revisados. Una OT se cierra con una release de
OT (`<v>/<ot>/RELEASE`: sus líneas de CHANGELOG, tag `ot/<v>/<ot>`, subárbol borrado). En 6.1.0 la
release de OT sigue escribiendo el CHANGELOG; el modo en que DOCS escribe el changelog
(`git changelog --escribir`) está APLAZADO a una versión posterior y no está construido. La
release de versión se rechaza hasta que cada OT tenga su RELEASE; rebasa las RELEASE de las OT en
`<v>/RELEASE`, comprueba el badge y, cuando llegue el modo DOCS, que DOCS contiene `CHANGELOG.md`;
después etiqueta. `git publicar` rebasa `<v>/RELEASE` sobre develop y lo aterriza como UN commit.
5.0.0-RC1 y 6.0.0 no se publican solas: `git combinar` las une y salen como 6.1.0.

## 5. Despliegue

```text
suite folder (VERSION <version>) ──> image code-quality-suite:<version> = base + one layer per language batch
~/.config/code-quality-suite/hooks/*  <── symbolic links (or stubs) from every <repo>/.git/hooks/
<repo>/.git/hooks/quality-suite.env   points at the suite folder
```

Una imagen por versión de la suite, compartida por todos los repositorios; las etiquetas
`qs.langs` y `qs.layers` registran lo que contiene. Una actualización elimina todas las imágenes
de la suite y reconstruye la base.

## 6. Decisiones

| Decisión | Por qué |
| --- | --- |
| Imagen Docker con las herramientas, no herramientas del anfitrión | las mismas versiones para todos; nada que instalar en los proyectos |
| Una imagen compartida por versión, capas por lenguaje | se instala una vez por máquina, no por repositorio |
| `ORIGINAL` como hoja del padre | las refs de git son ficheros y carpetas: `a/b` y `a/b/c` no pueden coexistir |
| Ramas finales rebasadas, padres fusionados | trabajo lineal por rama; las ramas compartidas nunca se reescriben |
| Release en dos pasos con una rama RELEASE | el changelog se revisa antes de llegar a develop |
| Semantic Versioning para las raíces de versión | el orden, la versión siguiente y las comprobaciones del changelog necesitan versiones comparables |
| Commit de versión sin checkout (`commit-tree`) | crear árboles nunca toca el árbol de trabajo |
| Merge driver para los ficheros de versión | cada árbol escribe su propia versión en las mismas líneas |
| Puerta de codificación antes de cualquier herramienta | los formateadores reescribirían el texto dañado y ocultarían la causa |
| Versión anterior desde un montaje de solo lectura del almacén de objetos | distinguir el daño nuevo del antiguo también en worktrees y árboles enviados |
| Common Changelog generado a partir de los merges de integración | los asuntos de `git integra` están curados; el `git log` en bruto es ruido |
| Pasarela LiteLLM con roles | los agentes nombran un rol; proveedores y alternativas cambian en un solo fichero |
| Squash por nivel (6.1.0) | un historial corto y acotado por OT; cada integración es un commit de un solo padre |
| Ramas especiales desde una sola tabla (6.1.0) | hooks, comandos, `git arbol` y permisos de agentes no pueden discrepar |
| Las Actions informan, los rulesets rechazan (7.0.0) | github.com no tiene hooks pre-receive |

## 7. GitHub (7.0.0, especificado, no construido)

*Fuente: `docs/7.0.0/spec.md`.* github.com no tiene hooks pre-receive, así que las GitHub Actions
se ejecutan después de aceptar un push: lo marcan en rojo, nunca lo rechazan. Solo los rulesets
rechazan pushes.

| Pieza | Dónde | Función |
| --- | --- | --- |
| Ajustes como código | `.github/repo-settings.json`, `scripts/gh-settings.sh` | opciones deseadas del repositorio, política de Actions y rulesets; el humano los aplica (`--diff`, luego `--apply`) con su propio `gh auth login`; los agentes lo tienen denegado |
| Rulesets | aplicados desde el JSON | rechazan el borrado y el non-fast-forward de `main` y `develop`, el non-fast-forward de `**/ORIGINAL`, la creación de `CHECKPOINT-*`, y la actualización y el borrado de tags de release y `ot/**` |
| Workflows | `.github/workflows/quality.yml`, `flow.yml`, `selftest.yml` | la puerta sobre los ficheros cambiados (solo diff hasta la limpieza de la línea base), modelo de ramas, mensajes, bloque `Files:`, guardas contra fugas de TESTING, reglas de release y de ramas especiales, las pruebas propias de la suite |
| Biblioteca común de comprobaciones | `scripts/flow-check-lib.sh`, `scripts/ci-flow-check.sh` | las reglas nuevas (develop solo se mueve con `git publicar`, tags, sin línea de coautor IA) escritas una vez y usadas por los hooks y las Actions |

```text
 push / PR ──> ruleset de GitHub (rechaza las violaciones a nivel de ref)
                  └─> Actions: quality, flow, selftest ──> mismo motor, mismas reglas, check en rojo
 local:  hooks (pre-commit, commit-msg, pre-push) ──> la misma biblioteca común
```

## 8. Riesgos y deuda técnica

- Las herramientas basadas en Node y algunas descargas solo se verifican en un entorno con
  conexión.
- `git combinar` con árboles copiados entre sí depende de `--rebase-merges`; los conflictos lo
  detienen.
- Los checksums de descarga solo se fijan donde se conocen (`sha256=` en el catálogo).
- Deuda de línea base: el repositorio tiene hallazgos previos de la puerta; las Actions de 7.0.0
  son solo diff hasta que llegue una limpieza (prevista para 6.1.x).

## 9. Glosario

| Término | Significado |
| --- | --- |
| OT | orden de trabajo, el segundo nivel de un nombre de rama |
| ORIGINAL | la rama padre de una carpeta de ramas |
| RELEASE | un árbol de versión listo para llegar a develop, en revisión |
| rama especial | una rama con nombre reservado en MAYÚSCULAS y reglas propias (6.1.0) |
| TESTING | rama desechable que fusiona varias ramas para probarlas juntas (6.1.0) |
| puerta (gate) | las comprobaciones que bloquean un commit o un push |
| rol | un alias de modelo de la pasarela (`role-lead`, `role-dev`, `role-local`...) |
