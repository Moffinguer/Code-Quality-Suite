# Integración con la forja 7.2.0 - investigación sobre GitHub

Fecha: 2026-11-22. Las fuentes son documentación oficial; "(sin verificar)" marca las
afirmaciones que la página consultada no confirmó. Base REST: <https://docs.github.com/en/rest>

## 1. Projects (v2)

- Ya no es solo GraphQL. GraphQL es la vía clásica
  (<https://docs.github.com/en/issues/planning-and-tracking-with-projects/automating-your-project/using-the-api-to-manage-projects>):
  `createProjectV2`, `updateProjectV2`, `addProjectV2ItemById`, `addProjectV2DraftIssue`,
  `updateProjectV2ItemFieldValue`, `deleteProjectV2Item`. Crear un proyecto requiere el id de nodo
  del propietario. Esa página advierte que no se puede añadir y actualizar un elemento en la misma
  llamada.
- REST cubre ahora campos, elementos y vistas:
  - Campos: `GET|POST /orgs/{org}/projectsV2/{n}/fields` y `/users/{username}/projectsV2/{n}/fields`
    (<https://docs.github.com/en/rest/projects/fields>). La documentación de `data_type` es
    incoherente.
  - Elementos: `POST .../projectsV2/{n}/items` con `type` = `Issue` o `PullRequest` y o bien `id`
    o bien `owner`+`repo`+`number`; `GET` items (filtro `q`, `fields`, cursores, per_page <= 100);
    `PATCH .../items/{item_id}` fija valores de campos
    (<https://docs.github.com/en/rest/projects/items>).
  - Las vistas SÍ se pueden crear por API: `POST /orgs/{org}/projectsV2/{n}/views` y
    `POST /users/{user_id}/projectsV2/{n}/views`; en el cuerpo, `name` y `layout`
    (table|board|roadmap) son obligatorios; opcionales `filter`, `visible_fields` (ids de campo),
    `sort_by`, `group_by`, `vertical_group_by`
    (<https://docs.github.com/en/rest/projects/views>). La variante de usuario usa el id numérico
    del usuario; la de organización, el login. Una vista es un filtro guardado, no un contenedor:
    una vista por versión = filtro `milestone:"<version>"`. Agrupar por el campo Milestone con
    `group_by` requiere el id del campo que da el endpoint de campos (sin verificar).
  - Crear el proyecto en sí: solo está documentado `createProjectV2` de GraphQL; la página de
    permisos de los PAT de grano fino no lista ningún endpoint REST para crear un proyecto
    (<https://docs.github.com/en/rest/authentication/permissions-required-for-fine-grained-personal-access-tokens>).
    Trátalo como GraphQL o como un paso manual único (guardar el número de proyecto en la
    configuración).
- Scopes del token (página using-the-api anterior): PAT clásico o token de instalación de GitHub
  App; `project` para leer y escribir, `read:project` para leer;
  `gh auth login --scopes "project"` (o `gh auth refresh -s project`). Una GitHub App necesita el
  permiso Projects; vincular un proyecto nuevo a un repositorio con `createProjectV2` requiere
  además el permiso `Contents` del repositorio.
- PAT de grano fino: los proyectos de organización funcionan con el permiso de organización
  "Projects" (escritura para elementos, campos y vistas). Esa página no lista nada para proyectos
  de usuario, así que los PAT de grano fino para ellos están sin confirmar (carencia conocida
  desde hace tiempo, no verificada aquí). Para proyectos de usuario, usa un PAT clásico o el
  login de `gh`.
- Usuario u organización: se admiten ambos; la ruta REST solo cambia en `orgs/{org}` frente a
  `users/{username}`; GraphQL usa `organization(login:)` / `user(login:)`.
- Un proyecto puede contener incidencias y PR de muchos repositorios (el endpoint de elementos
  recibe owner/repo/number).

## 2. Issues

- Crear: `POST /repos/{owner}/{repo}/issues` (title, body, labels[], assignees[], número de
  milestone) (<https://docs.github.com/en/rest/issues/issues>). Permiso de grano fino: escritura
  en Issues (página de permisos anterior). Labels: `POST /repos/{owner}/{repo}/labels`
  (<https://docs.github.com/en/rest/issues/labels>). CLI: `gh issue create --title --body --label
  --milestone`, `gh label create`.
- Vincular una incidencia a una rama:
  - Interfaz: barra lateral Development, hasta diez incidencias por rama o PR; la incidencia puede
    estar en otro repositorio
    (<https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/linking-a-pull-request-to-an-issue>).
  - CLI: `gh issue develop <n> --base <branch> --name <new-branch> [--checkout] [--list]`
    (<https://cli.github.com/manual/gh_issue_develop>). Crea la rama desde `--base` y la vincula;
    `--list` permite comprobar si ya está vinculada.
  - GraphQL: `createLinkedBranch` (entrada: issueId, oid = sha del commit, name, repositoryId)
    existe en el esquema y es lo que usa `gh issue develop`; el índice de referencia consultado no
    desplegó su página, así que confírmalo en
    <https://docs.github.com/en/graphql/reference/mutations> (sin verificar aquí).
  - Ningún endpoint REST vincula una rama EXISTENTE a una incidencia. Consecuencia: crear primero
    la incidencia y crear la ORIGINAL a través de ella (antes de que `git np/nr` cree la rama), o
    recurrir a una línea `Branch: <name>` en el cuerpo de la incidencia y a un vínculo Development
    manual.
- De PR a incidencia: las palabras clave close/closes/closed, fix/fixes/fixed,
  resolve/resolves/resolved (se admiten dos puntos y mayúsculas, y `owner/repo#n` entre
  repositorios) actúan SOLO cuando la PR apunta a la rama por defecto (misma página). Nuestras PR
  apuntan a otras ramas, así que el cierre automático casi nunca saltará: la herramienta debe
  cerrar la incidencia ella misma (en `git integra` o en la entrega).
- Sub-issues: REST `POST /repos/{o}/{r}/issues/{n}/sub_issues` (`sub_issue_id` = id de la
  incidencia, no el número; `replace_parent` opcional), `GET .../parent`, `GET .../sub_issues`,
  `DELETE .../sub_issue`, `PATCH .../sub_issues/priority`; la sub-issue debe tener el mismo
  propietario que la madre; las llamadas rápidas pueden topar con los límites secundarios
  (<https://docs.github.com/en/rest/issues/sub-issues>). Esa página no indica el número máximo ni
  el anidamiento. Encaje: incidencia de la OT = madre, incidencias de funcionalidad = sub-issues.

## 3. Milestones

- REST: `POST /repos/{o}/{r}/milestones` (title obligatorio; `state` open|closed; `description`;
  `due_on` en ISO 8601 `YYYY-MM-DDTHH:MM:SSZ`), `PATCH .../milestones/{number}` (todo opcional),
  `GET` de la lista (state, sort due_on|completeness, per_page <= 100), `DELETE` (204)
  (<https://docs.github.com/en/rest/issues/milestones>). La creación puede devolver 422 al validar
  o si se abusa de ella. Permiso de grano fino: escritura en Issues o en Pull requests (página de
  permisos).
- Los milestones son por repositorio (no de toda la organización): una OT con varios repositorios
  necesita uno en cada uno.
- Las incidencias se asignan con `milestone` (número) al crearlas o actualizarlas, o con
  `gh issue edit --milestone`.
- Consejos prácticos (no documentados): los títulos son únicos por repositorio (duplicado ->
  422), así que "asegurar" = listar y buscar por título; envía `due_on` como
  `YYYY-MM-DDT12:00:00Z` para que la fecha no se desplace un día en otras zonas horarias. Al
  entregar, cierra el milestone con `state=closed`.
- Las vistas pueden filtrar por milestone, así que (a) y (c) se combinan.

## 4. Límites, idempotencia, sin conexión

- Primarios: PAT 5.000 peticiones/h; instalación de App de 5.000 hasta 12.500 (15.000 en
  Enterprise Cloud); `GITHUB_TOKEN` 1.000/h por repositorio
  (<https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api>).
  GraphQL: 5.000 puntos/h por usuario, máximo de 500.000 nodos por llamada, `first/last` 1..100,
  puntos aproximadamente peticiones/100, mínimo 1
  (<https://docs.github.com/en/graphql/overview/rate-limits-and-node-limits-for-the-graphql-api>).
- Secundarios: 100 peticiones concurrentes; GraphQL 2.000 pts/min, REST 900 pts/min (las
  escrituras cuestan 5, las lecturas 1, las mutaciones GraphQL 5); creación de contenido unas
  80/min y 500/h; topes de CPU. Ante un límite secundario, respeta `retry-after` /
  `x-ratelimit-reset`; si no, espera >= 1 min y aplica backoff; escribe en serie; ignorar los
  límites puede acabar en el bloqueo de la integración (página de límites REST). Una OT con 30
  funcionalidades son unas 100 escrituras: asumible con una pausa de 1 s entre creaciones.
- API de búsqueda: 30 peticiones/min autenticado, 1.000 resultados como máximo, consulta <= 256
  caracteres
  (<https://docs.github.com/en/rest/search/search#search-issues-and-pull-requests>). El retraso
  del índice de búsqueda es conocimiento general (no está en la página): nunca confíes en la
  búsqueda justo después de crear.
- Paginación: en REST `per_page` <= 100 más cabeceras `Link` (`gh api --paginate`); los elementos
  de proyecto usan cursores (`before`/`after`).
- Idempotencia (no existe cabecera idempotency-key, así que reintentar tras un timeout puede
  duplicar):
  1. Fichero de estado local (ignorado por git, p. ej. `.git/cqs-forge.json`): versión -> número
     de milestone, rama de funcionalidad -> número/id de incidencia, número de proyecto, id de
     vista.
  2. Antes de crear nada, verificar con un GET directo sobre el id/número guardado (consistencia
     fuerte).
  3. Si se pierde el estado: listar milestones por título; listar incidencias con
     `GET /repos/.../issues?labels=cqs:<ot>&state=all` y buscar el título (listado, no Search).
  4. Marcador oculto en el cuerpo `<!-- cqs:feature=<branch> -->` para reconstruir el estado.
  5. Volver a comprobar antes de reintentar cualquier POST.
- Sin conexión: `gh` termina con código distinto de cero. La sincronización con la forja nunca
  debe bloquear a git: encola las intenciones en una bandeja de salida local (operación y
  argumentos, incluida la fecha límite ya tecleada) y reprodúcelas en la siguiente ejecución con
  conexión (`forge_sync`).

## 5. Autenticación para una CLI

- Preferir `gh` (<https://cli.github.com/manual/gh_api>): `gh api repos/o/r/milestones -f
  title=... -f due_on=...`, `gh api graphql -f query=...`, `--paginate`, `--jq`. Gestiona
  autenticación, host (`GH_HOST`), paginación y cabeceras; el token vive en el llavero del sistema
  (`gh auth login`), nunca en el repositorio. Sin interfaz: variable de entorno `GH_TOKEN`.
  Compruébalo con `gh auth status`; scope de proyectos: `gh auth refresh -s project`.
- curl directo: necesita `Authorization: Bearer`, `Accept: application/vnd.github+json`,
  `X-GitHub-Api-Version`; el token solo desde el entorno o un gestor de credenciales, nunca desde
  un fichero versionado. Se mantiene como alternativa cuando no hay `gh`.
- PAT frente a App: el PAT clásico es lo más simple y sirve para proyectos de usuario, pero va
  ligado a una persona y es poco granular (`repo`, `project`). El PAT de grano fino da el mínimo
  privilegio (escritura en Issues, escritura en Projects de organización), pero los proyectos de
  usuario están sin confirmar. La GitHub App aporta identidad de bot, límites más altos (hasta
  12.500/h) y tokens de vida corta, pero exige registro y gestión de claves: excesivo para el MVP.
  Recomendación: autenticación con `gh` (scopes `repo`, `project`) para el MVP; documentar un PAT
  de grano fino para proyectos de organización; la App como opción posterior.
- Regla de clase de datos (regla 6 de AGENTS.md): los títulos y cuerpos de las incidencias salen
  de la máquina; en proyectos `regulated`, envía solo nombres de rama e ids, nunca extractos de
  código o datos.

## 6. Tabla de portabilidad

| Concepto | GitHub | GitLab | Azure DevOps |
| --- | --- | --- | --- |
| Contenedor de versión + fecha | Milestone (por repositorio, `due_on`) | Milestone (proyecto/grupo, `due_date`) | Iteration path (fechas de inicio y fin) |
| Elemento de trabajo por funcionalidad | Issue | Issue (Epic a nivel de grupo, Premium) | Work item (Feature / User Story) |
| Padre/hijo | Sub-issues (REST) | Epics / vínculos entre incidencias | Relación Parent-Child (nativa) |
| Tablero / vista agrupada | Vista de Projects v2 (REST) | Issue board (listas por label/milestone) | Boards, Backlogs, Queries por iteración |
| Vínculo con la rama | `createLinkedBranch` / `gh issue develop`; palabras clave solo en la rama por defecto | Crear rama desde la incidencia; `Closes #n` en la rama por defecto | `AB#123` en rama/PR/commit; vínculo Development |
| CLI de autenticación | `gh` | `glab` | `az devops` |
| Límite de peticiones | 5.000/h + secundarios | configurable por instancia | limitación por TSTU |

Las columnas de GitLab y Azure son conocimiento general, NO consultado: verificar en
docs.gitlab.com y learn.microsoft.com/azure/devops antes de portar. Modelo genérico:
Release(version, due) / Item(feature, branch, parent) / Board(version) / Link(item, branch).

## 7. MVP recomendado e interfaz de proveedor

Viabilidad: (a) vista por versión: SÍ con la API REST de vistas (filtro por milestone); el
proyecto en sí se crea una vez, con GraphQL o a mano. (b) incidencia por funcionalidad: SÍ;
vincularla a la ORIGINAL solo es fiable cuando la rama se crea desde la incidencia; una rama ya
existente no se puede vincular por API. (c) milestone por versión con fecha límite: SÍ (REST); la
pregunta obligatoria es local de la suite.

Alcance del MVP (7.2.0):

1. Configuración en el `.quality-rules.json` personal (ignorado por git): provider=github, owner,
   repo y número de proyecto opcional. Sin token en la configuración; usar `gh auth`.
2. `git np` (se crea la OT): preguntar SIEMPRE la fecha límite (YYYY-MM-DD, no se admite vacía; en
   modo no interactivo hace falta `--due`), `ensure_release(version, due)`; si el milestone existe
   sin fecha, fijarla con PATCH.
3. `git nr` (ORIGINAL de funcionalidad): `ensure_item` (labels `cqs:<version>`, `cqs:<ot>`,
   milestone, madre = incidencia de la OT como sub-issue) y después la rama a través de la
   incidencia (vinculada) o una línea `Branch:` en el cuerpo.
4. `ensure_board(version)`: añadir incidencias y PR al proyecto y crear una vista de tabla
   `<version>` con filtro `milestone:"<version>"`; avisar y omitir si no hay proyecto
   configurado.
5. `git subir`: añadir la PR al proyecto; `git integra` cierra la incidencia (`state=closed`,
   `state_reason=completed`) porque las palabras clave no actúan sobre ramas base que no sean la
   de por defecto.
6. Estado local y bandeja de salida para la idempotencia y el trabajo sin conexión (sección 4).
Fuera del MVP: creación de proyectos, ajustes cosméticos (d), autenticación con GitHub App, campos
personalizados, vista roadmap, GHES.

Interfaz mínima de proveedor (un fichero por forja, p. ej. `scripts/forge/<provider>.sh`; ids por
stdout, salida 0 cuando ya existe, 75 cuando queda encolado sin conexión):

```bash
forge_available                                   # CLI present and authenticated
forge_ensure_release <version> <due>              # milestone | iteration; prints id
forge_set_due        <version> <due>
forge_ensure_item    <feature> <branch> <release> [parent_id] [labels]   # issue | work item
forge_link_branch    <item_id> <branch>           # createLinkedBranch | body marker | AB# link
forge_ensure_board   <version>                    # project view | board | query; no-op if unsupported
forge_add_to_board   <item_or_pr_id> <version>
forge_register_pr    <pr_number> <item_id>
forge_close_item     <item_id> [reason]
forge_sync                                        # replay the outbox
```

Los indicadores de capacidad por proveedor (`milestone,view_api,branch_link_new_only,sub_issues`)
permiten que el núcleo se degrade con elegancia cuando una forja carece de una función.
