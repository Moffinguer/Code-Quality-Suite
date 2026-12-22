# Ficheros del repositorio: convención, generación y comprobaciones

Cada repositorio instalado con la suite recibe los ficheros estándar de abajo. `git repo-files`
crea los que faltan, rellenados con lo que el repositorio ya sabe; nunca sobrescribe un fichero
que ya tienes. El instalador lo ejecuta una vez (`QS_REPO_FILES=0` lo omite). La puerta de calidad
valida los ficheros que tienen formato cuando cambian.

```bash
git repo-files -n                       # what would be created
git repo-files                          # create the missing ones (review and commit them)
git repo-files --force CONTRIBUTORS.md  # regenerate one from the current history
git add -A && git commit -m "docs: repository files"
```

Las partes que solo puede escribir el equipo se marcan con `<!-- qs:fill: what to write -->` (`# qs:fill` en
`CODEOWNERS` y `AUTHORS`). La puerta avisa, sin bloquear, mientras un marcador siga en un fichero
confirmado. Un fichero que se encuentre en `docs/` o `.github/` (o con otra capitalización, `readme.md`)
cuenta como presente.

## Los ficheros

| Fichero | Convención | Generado a partir de | Comprobado por la puerta |
| --- | --- | --- | --- |
| `README.md` | [Google README style guide](https://google.github.io/styleguide/docguide/READMEs.html), [GitHub READMEs](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-readmes) | `pom.xml` (nombre, descripción, Java, módulos, empaquetado, licencia), origin, comandos de compilación | insignia de versión = última publicación de `CHANGELOG.md` (error); sin insignia (aviso) |
| `CHANGELOG.md` | [Common Changelog](https://common-changelog.org/) | las últimas 10 etiquetas de publicación (`v1.2.3` o `1.2.3`) y la historia entre ellas | título, `## [x.y.z] - YYYY-MM-DD`, semver, fechas reales, la más reciente primero, sin duplicados, sin `Unreleased`, grupos Changed/Added/Removed/Fixed en orden, elementos de lista de una línea, definiciones de enlaces (errores); cambios sin referencias, texto antes de la primera publicación (avisos) |
| `VERSION` | [Semantic Versioning 2.0.0](https://semver.org/) (el significado; el fichero es una línea) | versión de `pom.xml` (sin `-SNAPSHOT`), `package.json`, la última etiqueta, si no `0.1.0` | una línea, semver, = la versión de la rama, = `pom.xml` (o `-SNAPSHOT`), no más antigua que la última publicación (errores) |
| `CONTRIBUTING.md` | [GitHub: contributor guidelines](https://docs.github.com/en/communities/setting-up-your-project-for-healthy-contributions/setting-guidelines-for-repository-contributors) | el modelo de ramas, las reglas de commit y de codificación de la suite | marcadores `qs:fill` |
| `CODE_OF_CONDUCT.md` | [Contributor Covenant](https://www.contributor-covenant.org/) 2.1, adoptado por referencia | - | marcadores `qs:fill` (el contacto) |
| `LICENSE` | [SPDX License List](https://spdx.org/licenses/), [REUSE](https://reuse.software/spec/) | `<licenses>` de `pom.xml`; si no, una nota (las administraciones públicas españolas suelen publicar bajo EUPL-1.2) | vacío (error); marcadores `[year]`, `[fullname]` (aviso) |
| `AUTHORS` | [GNU Coding Standards](https://www.gnu.org/prep/standards/) | `git log`: `Name <e-mail>`, los que más commits tienen primero (sin bots) | - |
| `CONTRIBUTORS.md` | informal | `git log`: nombre, commits, años | - |
| `CITATION.cff` | [Citation File Format 1.2.0](https://citation-file-format.github.io/) | nombre, descripción, autores, última publicación y su fecha, URL del repositorio, licencia SPDX | YAML, `cff-version`, `message`, `title`, `authors` (cada uno con `family-names` o `name`), formato de `date-released` (errores); versión = última publicación (aviso) |
| `SECURITY.md` | [GitHub: security policy](https://docs.github.com/en/code-security/getting-started/adding-a-security-policy-to-your-repository) | las `MAJOR.MINOR.x` soportadas a partir de la última publicación | marcadores `qs:fill` (contacto, tiempo de respuesta) |
| `SUPPORT.md` | [GitHub: support resources](https://docs.github.com/en/communities/setting-up-your-project-for-healthy-contributions/creating-a-file-for-support-resources) | - | marcadores `qs:fill` |
| `CODEOWNERS` | [GitHub](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-code-owners) / code owners de GitLab (raíz, `.github/`, `docs/` o `.gitlab/`) | los dos committers más activos por carpeta superior en los últimos dos años (e-mails) | los propietarios son `@user`, `@org/team` o e-mails (error); una ruta sin propietario (aviso) |
| `MAINTAINERS.md` | informal; gobernanza de [CHAOSS](https://chaoss.community/) como modelo | los committers más activos del último año | marcadores `qs:fill` |
| `ROADMAP.md` | informal; [dirección de GitLab](https://about.gitlab.com/direction/) como modelo | última publicación, versión en desarrollo, árboles de versión en curso, ramas apartadas (`unmerged/`) | marcadores `qs:fill` |
| `FAQ.md` | informal, preguntas por tema | compilación, codificación, mensajes de commit, versión, árbol de ramas | marcadores `qs:fill` |
| `KNOWN_BUGS.md` | informal; tabla `Date / Where / Symptom / Status` | una tabla vacía con la leyenda de estados; las filas vienen de `git bug-conocido` o se escriben a mano, y nunca se reescriben | - |
| `INSTALL.md` | [GNU Coding Standards](https://www.gnu.org/prep/standards/) | requisitos (JDK, Maven / wrapper), comandos de compilación y de tests, artefactos por módulo | marcadores `qs:fill` |
| `ARCHITECTURE.md` | [arc42](https://arc42.org/) (resumido), [modelo C4](https://c4model.com/) para los diagramas | módulos (artefacto, empaquetado, descripción), frameworks vistos en `pom.xml` | marcadores `qs:fill` |
| `API.md` | [OpenAPI](https://spec.openapis.org/oas/latest.html), [RFC 9110](https://www.rfc-editor.org/rfc/rfc9110) | ficheros OpenAPI (`openapi*.yaml/json`, `swagger*`) y endpoints de `@GetMapping`... (Spring) y `@Path` (JAX-RS) | marcadores `qs:fill` |
| `DEVELOPMENT.md` | guías de [contributing.md](https://contributing.md/) | requisitos, ajustes UTF-8 de VS Code, hooks, compilación, flujo diario, comandos de publicación | marcadores `qs:fill` |

Cada fichero Markdown generado empieza con un comentario que nombra su convención, para que la siguiente
persona sepa de dónde viene la estructura.

## Convención interna (qué debe tener cada fichero)

| Fichero | Obligatorio | Secciones obligatorias |
| --- | --- | --- |
| `README.md` | siempre | título, insignia de versión, qué es, requisitos, inicio rápido (copiar y pegar), enlaces a la documentación, licencia |
| `CHANGELOG.md` | siempre | una entrada por publicación (la escribe `git release`) |
| `VERSION` | siempre | la versión en desarrollo |
| `CONTRIBUTING.md` | siempre | ramas, commits, revisión |
| `CODE_OF_CONDUCT.md` | siempre | adopción, contacto para informar |
| `LICENSE` | siempre | el texto completo de la licencia |
| `SECURITY.md` | siempre | versiones soportadas, cómo informar, tiempo de respuesta |
| `CODEOWNERS` | cuando la plataforma exige revisiones | un propietario para `*` |
| `INSTALL.md`, `DEVELOPMENT.md` | cuando el inicio rápido del README no basta | requisitos, compilación, despliegue / flujo diario |
| `ARCHITECTURE.md` | aplicaciones con más de un módulo o sistemas externos | objetivos, restricciones, bloques de construcción, decisiones |
| `API.md` | cuando otros sistemas la llaman | dónde está el contrato (OpenAPI), convenciones |
| `AUTHORS`, `CONTRIBUTORS.md`, `MAINTAINERS.md`, `CITATION.cff`, `ROADMAP.md`, `FAQ.md`, `SUPPORT.md` | recomendado | tal como se generan |
| `KNOWN_BUGS.md` | recomendado | una fila por bug sin resolver; un bug encontrado en una versión publicada se añade primero, en cada rama abierta (`git bug-conocido`) |

## Versiones en estos ficheros

`git release` los mantiene al día con el árbol de versión: `VERSION` y `pom.xml` (commit de versión),
`CHANGELOG.md` (entrada), la insignia del README y `CITATION.cff` (`version`,
`date-released`). Ver `docs/GIT-WORKFLOW.md`.
