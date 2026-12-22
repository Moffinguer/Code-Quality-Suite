# El fichero de reglas: `.quality-rules.json`

Un fichero editable en la raíz del repositorio decide qué comprueba cada herramienta. Git lo
ignora (`.git/info/exclude`), así que cada clon puede ajustarlo; súbelo al repositorio a propósito
si el equipo debe compartirlo (la CI aplica entonces exactamente las mismas reglas).

## Cómo configurar

Edita el fichero con cualquier editor. Un editor que cargue el esquema JSON
(`schema/quality-rules.schema.json`) completa las claves y marca los valores erróneos. Cada clave
que omitas conserva su valor por defecto, así que basta un fichero corto. Las claves marcadas
*(5.0.0-RC1 o 6.0.0)* son las que añadieron esas versiones.

### Empezar con un fichero mínimo

```json
{
  "level": "standard"
}
```

El primer commit lo completa con el esqueleto (exclusiones, comprobaciones del repositorio,
pruebas). El primer commit de cada lenguaje añade su sección con las reglas base de la imagen.
Tus valores se conservan; la suite solo mantiene `detected_version`.

### Cambiar el nivel

Usa `strict` en un proyecto nuevo y `syntax` en código heredado que aún no debes tocar. Un
lenguaje concreto puede tener su propio nivel; `off` lo omite por completo. La tabla de niveles
está en [Niveles](#niveles).

```json
{
  "level": "strict",
  "languages": {
    "perl": { "level": "syntax" }
  }
}
```

### Desactivar o activar una herramienta

Cada bloque de herramienta tiene `enabled`. Ponlo en `false` para que esa herramienta deje de
ejecutarse. Las herramientas desactivadas por defecto (opt-in) se ejecutan cuando pones
`enabled` en `true`.

```json
{
  "languages": {
    "java": {
      "analysis": { "pmd": { "enabled": false } }
    },
    "dockerfile": {
      "formatting": { "dockerfmt": { "enabled": true } }
    }
  }
}
```

### Excluir rutas

`exclude` admite patrones glob para las rutas que la suite deja fuera. Para que un fichero
generado se siga comprobando en sintaxis pero nunca se reescriba, usa en su lugar la marca de
generado descrita en
[Ficheros grandes y ficheros generados](#ficheros-grandes-y-ficheros-generados-qs-large-file).

```json
{
  "exclude": ["generated/**", "*.pb.go", "vendor/**"]
}
```

### Fijar la versión de un lenguaje

`"auto"` detecta la versión a partir del proyecto (pom.xml, pyproject.toml, ...). Un valor fijo
la fija. El valor gobierna el analizador y las herramientas que se citan en
[Versiones](#versiones).

```json
{
  "languages": {
    "java": { "version": "17" },
    "sql": { "version": "postgres" }
  }
}
```

### Leer un fichero en otro juego de caracteres

Usa `by_glob` para los ficheros que no son UTF-8. Gana el primer glob que coincide. Los ficheros
en otro juego de caracteres nunca se reformatean, así que los bytes quedan tal cual.

```json
{
  "encoding": {
    "by_glob": {
      "src/main/resources/**/*.properties": "iso-8859-1"
    }
  }
}
```

### Tipos de commit y longitud del asunto

La comprobación del mensaje de commit lee `commit`. Deja `charset` en `ascii` salvo que el equipo
acuerde otra cosa. Subir `subject_max` es una decisión del equipo: el valor por defecto, 50, es
la norma del equipo.

```json
{
  "commit": {
    "types": ["feat", "fix", "docs", "chore", "test"],
    "subject_max": 50,
    "charset": "ascii"
  }
}
```

### Bloque de ficheros del commit *(5.0.0-RC1 o 6.0.0)*

`commit.files` fija cómo se comprueba el bloque `Files:` de cada mensaje de commit: `block`
(por defecto), `warn` u `off`.

```json
{
  "commit": {
    "files": "block"
  }
}
```

### Flujo de ramas y versión del pom

`branches.flow` *(5.0.0-RC1 o 6.0.0)* es `squash` (por defecto, modelo 5.x) o `merge` (obsoleto).
Compruébalo antes de integrar: el flujo del fichero debe coincidir con el del ORIGINAL de
destino. `branches.pom_version` indica cómo sigue `pom.xml` al árbol de versiones (`update`,
`snapshot`, `check` u `off`).

```json
{
  "branches": {
    "flow": "squash",
    "pom_version": "update"
  }
}
```

### Claves de ramas añadidas en 5.0.0-RC1 o 6.0.0

Estas claves dan forma a los nombres y a las ramas especiales. Los valores por defecto sirven
para la mayoría de los equipos.

- `branches.testing_leaf` *(5.0.0-RC1 o 6.0.0)*: hoja reservada del entorno de pruebas TESTING,
  por defecto `TESTING`.
- `branches.ot_tag` *(5.0.0-RC1 o 6.0.0)*: etiqueta anotada en el ORIGINAL de la OT al publicar
  la OT; debe contener `{ot}`. Una cadena vacía la desactiva.
- `branches.special` *(5.0.0-RC1 o 6.0.0)*: un objeto por rama especial (MIGRATION, DOCS,
  ...). Pon una rama especial en `false` para desactivarla.

```json
{
  "branches": {
    "testing_leaf": "TESTING",
    "ot_tag": "ot/{version}/{ot}",
    "special": {
      "MIGRATION": false
    }
  }
}
```

### Comando de pruebas al hacer push

`tests.commands` lista los comandos de pruebas que ejecuta el push (se exportan a
`.git/quality-suite/tests.txt`). Pon `autodetect` en `true` solo cuando el proyecto no tenga
comandos propios.

```json
{
  "tests": {
    "commands": ["mvn -B -q test"],
    "autodetect": false
  }
}
```

### Comprobar el cambio

- Un fichero no válido (JSON incorrecto, tipo erróneo, nivel desconocido) bloquea el commit y
  muestra la línea y la columna. Los lenguajes y herramientas desconocidos solo avisan.
- `bash scripts/qs-run.sh --check <file>` informa de los hallazgos sin cambiar nada.
- Por defecto solo se formatean y juzgan las líneas cambiadas desde `HEAD`. `bash scripts/qs-run.sh --full <file>`
  (o `QS_GATE_SCOPE=full`) juzga el fichero entero: úsalo para una limpieza de base o una rama FORMAT.
- Cada cambio aplicado se registra en `.git/quality-suite/quality-suite.log`.

### Dónde está la lista completa

El esquema JSON `schema/quality-rules.schema.json` (generado) contiene todas las claves, sus
valores permitidos y su valor por defecto. Los ids de lenguajes y herramientas están en
`docs/LANGUAGES.md`; las claves de ramas se describen en `docs/GIT-WORKFLOW.md`.

La sección `docs` (en minúsculas, con `docs.language`) fija el idioma de la documentación; no es
el tipo especial `DOCS` de `branches.special`.

## Ciclo de vida

1. El primer commit lo crea como esqueleto: nivel, exclusiones, comprobaciones de todo el
   repositorio, pruebas.
2. La primera vez que se hace commit de un lenguaje, la suite añade su sección con las **reglas
   base de la imagen** (las mismas que aplicaba la v1: Checkstyle, PMD, clang-format, perltidy,
   SQLFluff, Prettier, markdownlint, hadolint...). No se añade nada más hasta que aparece un
   lenguaje nuevo.
3. Tú lo editas. Tus valores nunca se sobrescriben; la suite solo mantiene `detected_version`.
4. En cada commit la suite lo compara con la última instantánea aplicada
   (`.git/quality-suite/rules.applied.json`), registra cada cambio y regenera los ficheros de
   configuración nativos (`.git/quality-suite/generated/<lang>/<tool>/…`, para inspección). Esas
   configuraciones son las que reciben las herramientas, así que el cambio se aplica en el mismo
   commit.

```text
2026-10-04T21:43:39Z INFO comp=rules file=.quality-rules.json action=change status=SUCCESS msg="modified languages.python.formatting.ruff-format.rules.line-length: 100 -> 120"
2026-10-04T21:43:39Z INFO comp=rules file=.quality-rules.json action=apply status=SUCCESS msg="1 change(s) applied; native configs regenerated in .git/quality-suite/generated"
```

Un fichero no válido (JSON incorrecto, tipos erróneos, nivel desconocido) bloquea el commit con
la línea y la columna; los lenguajes y herramientas desconocidos solo avisan.

## Estructura

```jsonc
{
  "$schema": "file:///…/schema/quality-rules.schema.json",
  "version": 1,
  "level": "standard",
  "data_class": "internal",
  "exclude": ["generated/**", "*.pb.go"],
  "encoding": { "charset": "utf-8", "bom": "forbid", "by_language": {}, "by_glob": {}, "mojibake": "block" },
  "commit":   { "charset": "ascii", "types": ["feat", "fix", "…"], "subject_max": 50 },
  "branches": { "parent_leaf": "ORIGINAL", "levels": ["…version…", "…ot…"], "…": "…" },
  "global": { "<tool>": { "enabled": true, "rules": {} } },
  "languages": {
    "<language>": {
      "enabled": true,
      "level": "inherit",
      "version": "auto",
      "detected_version": "17 (pom.xml)",
      "extensions": [".jspx2"],
      "syntax":     { "<tool>": { … } },
      "formatting": { "<tool>": { … } },
      "analysis":   { "<tool>": { … } }
    }
  },
  "tests": { "commands": [], "autodetect": false }
}
```

Bloque de herramienta: `enabled`, `level` (nivel mínimo de esa herramienta), `args` (argumentos
extra de la línea de comandos), `autofix` (linters: aplicar correcciones seguras durante el
commit), `rules` (la configuración de la herramienta).

Categorías: `syntax` (analizadores), `formatting` (marca identificativa + el formateador),
`analysis` (linters y analizadores profundos). Los ids de lenguajes y herramientas están en
`docs/LANGUAGES.md`; el esquema JSON da a los editores la autocompletación y las reglas por
defecto de cada herramienta.

## Clase de datos (`data_class`)

Clave de primer nivel (no es una sección). La clase de datos del repositorio:

| Valor | Significado |
| --- | --- |
| `public` | datos y código públicos: cualquier modelo o endpoint puede verlos |
| `internal` | por defecto: el código y los datos propios del equipo |
| `regulated` | datos regulados: `git cuarentena` (QUARANTINE) rechaza el repositorio, y sus datos nunca van a niveles gratuitos de modelos ni a endpoints de terceros que entrenan con los prompts |

Los valores no válidos bloquean el commit. Los hooks lo leen del entorno de política como
`QS_DATA_CLASS`, igual que las demás claves.

## Codificación (`encoding`)

Todo fichero de texto compartido debe usar un único juego de caracteres (por defecto **UTF-8
sin BOM**). La comprobación se ejecuta sobre cada fichero modificado **antes que cualquier
herramienta**: si una falla, el commit se detiene en el acto, no se formatea ni se analiza nada y
la consola lista los ficheros afectados:

<!-- qs-allow-mojibake-begin: the examples below show damaged text on purpose -->
```text
[quality-suite] ENCODING: 2 file(s) with encoding problems. Nothing was formatted or analysed.
[quality-suite]   src/main/java/es/jda/Login.java
[quality-suite]       line 12, column 20: "CanciÃ³n" should be "Canción" (UTF-8 text read as Windows-1252 and saved again)
[quality-suite]   src/main/resources/messages.properties
[quality-suite]       not valid UTF-8 at line 3, column 9 (byte 0xF1): saved as Windows-1252/ISO-8859-1 (ANSI) instead of UTF-8: 2 character(s); line 3: "año"; line 4: "niño". Repair: git encoding --fix FILE
[quality-suite] Repair: git encoding --fix <file>   (or reopen it in VS Code with the right encoding, then 'Save with Encoding' -> UTF-8)
```

Qué detecta:

| Problema | Causa típica | Se muestra como |
| --- | --- | --- |
| UTF-8 no válido | el fichero se guardó como Windows-1252 / ANSI | la línea y la palabra, decodificadas como Windows-1252 |
| codificaciones mezcladas | un fichero UTF-8 abierto como Windows-1252, con texto nuevo escrito y guardado en Windows-1252 | las líneas en Windows-1252 |
| doble codificación (mojibake) | un fichero UTF-8 abierto como Windows-1252 y guardado como UTF-8: `ó` -> `Ã³`, `’` -> `â€™` | la palabra dañada y la correcta |
| caracteres de reemplazo `�` | un fichero Windows-1252 abierto como UTF-8 y guardado: se pierden los acentos | la línea (y el original, de la versión anterior) |
| acentos convertidos en `?` | guardado en un juego de caracteres sin esas letras | la línea y el original |
| BOM, UTF-16 | ajustes del editor | la corrección |
<!-- qs-allow-mojibake-end -->

El daño que **ya está en la versión anterior** del fichero (`HEAD` en un commit, la rama remota
en un push) en una línea que no has tocado es solo un aviso: no estás obligado a reparar
ficheros antiguos para hacer commit de un cambio junto a ellos.

**Reparación.** `git encoding` comprueba los ficheros que has cambiado (en el área de preparación,
modificados o nuevos); `git encoding --fix [file...]` los repara en su sitio: los bytes
Windows-1252 pasan a UTF-8, el texto con doble codificación se decodifica de nuevo y las líneas
cuyos acentos pasaron a `?` o `�` los recuperan de la versión <!-- qs-allow-mojibake -->
anterior. Lo que no puede reparar se lista. Revisa con `git diff` antes de hacer commit.

**VS Code**, para que no vuelva a ocurrir (Configuración, JSON):

```json
{ "files.encoding": "utf8", "files.autoGuessEncoding": false }
```

Para un fichero ya dañado: el nombre de la codificación en la barra de estado -> *Reopen with
Encoding* -> aquella en la que se guardó realmente (Windows 1252 para ANSI) -> comprueba los
acentos -> *Save with Encoding* -> UTF-8.

| Clave | Por defecto | Significado |
| --- | --- | --- |
| `enabled` | `true` | `false` desactiva la comprobación |
| `charset` | `utf-8` | `utf-8`, `ascii`, `iso-8859-1`, `iso-8859-15`, `windows-1252`, `utf-16` ... |
| `bom` | `forbid` | `forbid`, `allow` o `require` (BOM de UTF-8) |
| `by_language` | `{"powershell": {"bom": "allow"}}` | id de lenguaje -> juego de caracteres, o `{charset, bom}` |
| `by_glob` | `{}` | glob de ruta -> juego de caracteres, o `{charset, bom}`; la primera coincidencia gana a `by_language` |
| `mojibake` | `block` | `block`, `warn` u `off`: texto dañado por guardarlo en la codificación equivocada |
| `mojibake_ignore` | `[]` | globs de ruta que nunca se comprueban en busca de mojibake (ficheros de prueba que lo contienen a propósito) |

Una sola línea que deba contener ese texto a propósito puede llevar la marca
`qs-allow-mojibake` (en un comentario); `qs-allow-mojibake-begin` ... `qs-allow-mojibake-end`
exime las líneas que quedan entre ambas.

Ejemplo heredado (`.properties` de Java que deben seguir en ISO-8859-1):
`"by_glob": {"src/main/resources/**/*.properties": "iso-8859-1"}`. Los ficheros declarados en un
juego de caracteres distinto de UTF-8 que contienen bytes no ASCII nunca se formatean (los
formateadores asumen UTF-8 y los corromperían); los linters sí se ejecutan, y `{charset}` pasa el
juego de caracteres declarado a las herramientas que lo aceptan (PMD `--encoding`).

## Mensajes de commit (`commit`)

| Clave | Por defecto | Significado |
| --- | --- | --- |
| `charset` | `ascii` | `ascii`: sin acentos, eñes, diéresis ni otros caracteres no ASCII; `utf-8`; `any` |
| `types` | tipos de Conventional Commits | valores `<type>` permitidos |
| `subject_max` | `50` | longitud máxima del asunto |
| `conventional` | `true` | `false` omite la comprobación del formato Conventional Commits |
| `forbidden_coauthors` | Claude, Anthropic, GPT, OpenAI, Copilot, Gemini, Aider, Codex, `*@anthropic.com`, `*@openai.com` | globs de nombre o correo (sin distinguir mayúsculas) rechazados como coautores |

Un mensaje rechazado imprime las líneas que fallan y una sugerencia en ASCII
(`feat: anadir validacion` para `feat: añadir validación`).

## Ramas (`branches`)

El modelo de ramas y sus claves se describen en `docs/GIT-WORKFLOW.md` (incluidas las claves de
release `release_leaf`, `archive_prefix`, `version_file`, `changelog_file`, `readme_file`,
`pom_version`, `tag_url`, `commit_url`, y `build_cmd`, la compilación completa que ejecuta un push
de MIGRATION) y `publish_on_create` (por defecto `true`: toda rama que crea un comando de la
suite se sube a origin con `-u`; con `false`, o `QS_PUBLISH=0` para un solo comando, se deja a
`git subir`). `delivery` (`auto` | `pr` | `push`, por defecto `auto`) dice cómo llega a la forja un
ORIGINAL integrado; se exporta como `QS_BR_DELIVERY`.

### Ramas especiales (`branches.special`)

Una tabla indica qué tipos de rama reservados existen y qué reglas tiene cada uno. Los valores
por defecto (6.0.0) están en `engine/policy.py`; el esquema JSON lista cada propiedad. Un
proyecto sobrescribe una propiedad (`"TESTS": {"paths": ["qa/**"]}`: las demás propiedades
conservan su valor por defecto) o desactiva un tipo entero (`"FORMAT": false`): un tipo
desactivado no está reservado y una rama con ese nombre es una rama ordinaria. TESTING
(`branches.testing_leaf`) no está en la tabla.

| Tipo | Dónde (`at`) | Integra | Orden | Notas |
| --- | --- | --- | --- | --- |
| `MIGRATION` | versión | squash | primero, bloquea la versión | commits de compilación, sin `feat`; compilación completa al hacer push |
| `DOCS` | versión, sin hijas | squash | última | commits de docs y chore, rutas `@docs`; el único lugar para CHANGELOG.md y el badge |
| `REFACTOR` | nodo | squash | última | commits de refactor, nivel de puerta `strict` |
| `FORMAT` | nodo, sin hijas | squash, nunca se rebasa | sola | commits `style` |
| `TESTS` | nodo | squash | cualquiera | commits de test y chore, rutas `@tests` |
| `SPIKE` | nodo | `apply` (se extraen los commits) | cualquiera | se borra en el release |
| `ATTEMPT-<n>` | tarea | `choose` (solo la elección del intento) | cualquiera | cuenta en el changelog de la tarea |
| `REVIEW-<task>` | tarea | `apply` | cualquiera | se borra en el release |
| `QUARANTINE-<task>` | tarea | `apply` | cualquiera | trailer `Generated-by`, nivel de puerta `strict` |
| `CHECKPOINT-<task>` | tarea, sin hijas | nunca | cualquiera | nunca se sube, nivel de puerta `format` |

Propiedades de una entrada:

| Propiedad | Valores | Significado |
| --- | --- | --- |
| `at` | `version`, `node`, `task` | dónde puede vivir la rama |
| `children` | bool | puede convertirse en `<X>/ORIGINAL` con hijas |
| `suffix` | `none`, `n`, `task` | `ATTEMPT-<n>`, `REVIEW-<task>` |
| `integrates` | `squash`, `never`, `choose`, `apply` | cómo trata la integración a la rama |
| `order` | `any`, `first`, `last`, `alone` | cuándo se integra entre sus hermanas |
| `rebase` | bool | `false` en FORMAT: se regenera, nunca se rebasa |
| `types` | lista de tipos de Conventional Commits, `["*"]` = todos, `[]` = sin commits propios | tipos de commit permitidos |
| `paths` | lista de globs y `@repo-files`, `@docs`, `@tests`; `[]` = cualquiera | rutas permitidas |
| `level` | `off`, `syntax`, `format`, `standard`, `strict` o `null` | nivel de la puerta para la rama |
| `push` | `normal`, `never` | CHECKPOINT nunca se sube |
| `push_checks` | `default`, `full` | `full`: compilación completa y pruebas al hacer push |
| `trailers` | lista | trailers que debe llevar cada commit propio |
| `locks` | bool | mientras exista no se puede crear ninguna otra rama de la versión |
| `on_release` | `required`, `optional`, `delete`, `set_aside` | qué hace con ella el release de la versión |
| `changelog` | `none`, `changed`, `task` | cómo aparece en el changelog |

No configurables (la validación rechaza otro valor): `FORMAT.rebase` (`false`),
`ATTEMPT.integrates` (`choose`), `CHECKPOINT.push` (`never`). También se rechazan: un tipo
desconocido (`HOTFIX`), una propiedad desconocida, un valor erróneo y un tipo con el mismo
nombre que `parent_leaf`, `release_leaf` o `testing_leaf` (sin distinguir mayúsculas).

`DOCS.on_release` es `required` en los ficheros nuevos (DOCS escribe el changelog). Un fichero
escrito por la 5.x recibe `optional` cuando la suite lo migra (`branches.model` 6), de modo que
el escritor de changelog de la 5.x siga funcionando hasta que el proyecto ponga `required`
(véase `docs/UPDATING.md`). Los hooks y los scripts leen la tabla como `QS_SP_NAMES` (tipos
activados) y `QS_SP_<TYPE>_<PROP>` desde `policy.env` (booleanos `1`/`0`, listas unidas con `|`).

## Ficheros del repositorio (`qs-repo-files`)

Una comprobación integrada de las comprobaciones del repositorio (`global`, siempre activa)
valida los ficheros estándar cuando cambian: `VERSION` (semver, = la versión de la rama, =
`pom.xml`), `CHANGELOG.md` (Common Changelog), el badge de versión del README (= el último
release), `CITATION.cff` (claves obligatorias), `CODEOWNERS` (propietarios), `LICENSE` (marcas
de plantilla), y avisa mientras un fichero generado conserve marcas `qs:fill`. Detalles:
`docs/REPO-FILES.md`.

## Ficheros grandes y ficheros generados (`qs-large-file`)

`qs-large-file` rechaza los ficheros que superan `max_kb` (por defecto 512 KB). Los ficheros
generados quedan exentos mediante una marca versionada para todo el repositorio: define el
atributo git `qs-generated` (o `linguist-generated`) en `.gitattributes`, por ejemplo
`schema/quality-rules.schema.json qs-generated`. La comprobación lo lee con `git check-attr`; si
git no puede responder (por ejemplo dentro de un contenedor), se analiza directamente el
`.gitattributes` de la raíz (un patrón sin `/` coincide con el nombre base a cualquier
profundidad, un patrón con `/` se ancla a la raíz, `*` no cruza `/`, `**` sí). Las macros, los
patrones entrecomillados y los `.gitattributes` de subdirectorios no se admiten ahí y fallan
cerrando: el fichero no queda exento. Un `-qs-generated` explícito gana a `linguist-generated`.
Cualquier otro fichero sigue sujeto al límite. No subas `max_kb` en el `.quality-rules.json`
personal por este motivo.

La misma marca también omite para ese fichero los pasos de marca identificativa, formato, lint y
análisis profundo, de modo que los formateadores nunca reescriben la salida de un generador (lo
que haría fallar `tools/gen.py --check`). Las comprobaciones de sintaxis y la búsqueda de
secretos (`gitleaks`, `qs-private-key`) siguen cubriendo los ficheros generados.

La marca es una decisión de confianza: desactiva el formato y el lint de ese fichero, así que un
cambio en `.gitattributes` se revisa como código (`/.gitattributes` tiene una entrada en
CODEOWNERS).

## Niveles

| Nivel | Ejecuta | Uso típico |
| --- | --- | --- |
| `off` | nada | código de terceros incluido o generado |
| `syntax` | solo analizadores | código heredado que no debes tocar |
| `format` | + shebang/modeline + formateador | |
| `standard` | + linters (por defecto) | |
| `strict` | + análisis profundo: comprobadores de tipos, seguridad, erratas, complejidad, editorconfig | proyectos nuevos |

Un lenguaje se ejecuta con su propio `level`; si no lo tiene, con `QUALITY_LEVEL` del entorno; y
si tampoco, con el `level` de primer nivel. El `level` de una herramienta es el nivel mínimo en
el que esa herramienta se ejecuta (por ejemplo `"mypy": {"level": "standard"}` ejecuta una
herramienta profunda en `standard`, como hacía la v1).

## Versiones

`"version": "auto"` la detecta en cada commit a partir del proyecto (pom.xml, build.gradle,
pyproject.toml, composer.json, go.mod, Cargo.toml, .ruby-version, CMakeLists.txt,
Package.swift, pubspec.yaml…) y la registra en `detected_version`. Un valor fijo la fija.
Precedencia: `version` en este fichero > variable heredada en `.git/hooks/quality-suite.env`
(`PMD_JAVA_VERSION`, `SQL_DIALECT`, `LUA_VERSION`, `RUST_EDITION`, `PHP_VERSION`,
`GO_VERSION`, `PYTHON_VERSION`, `QS_*_VERSION`) > detección > valor por defecto. Una variable
heredada se copia en `version` la primera vez que se añade el lenguaje.

Qué gobierna la versión: PMD `--use-version`, Ruff `target-version` y el analizador de Python,
mypy `python_version`, PHPStan `phpVersion`, RuboCop `TargetRubyVersion`, rustfmt `--edition`,
golangci-lint `run.go`, StyLua `syntax` y luacheck `--std`, el dialecto de scalafmt, SwiftFormat
`--swiftversion`, `dart format --language-version`, cppcheck `--std`, GHDL `--std`, el dialecto
SQL de SQLFluff. Un valor que pongas en `rules` siempre gana al derivado de la versión.

## Cómo se convierten las `rules` en configuración nativa

| Configuración de la herramienta | Estrategia | Notas |
| --- | --- | --- |
| JSON/JSONC, YAML, TOML, INI, opciones de perltidy | fichero base **fusionado** con tus reglas | los diccionarios se fusionan, las listas se reemplazan |
| Checkstyle | `{"Module": {"prop": "v"}}`, `false` quita, `true` añade | se tratan los módulos de nivel Checker |
| PMD | `{"category/java/x.xml": bool, "category/java/x.xml/Rule": false or {props}}` | |
| ESLint (`eslint.config.mjs`) | las reglas son una capa sobre la base de la imagen | `$config` para claves de configuración extra |
| PHP CS Fixer | `{"@PSR12": true, "rule": {...}}` fusionado en la configuración base | |
| herramientas guiadas por opciones (shfmt, ShellCheck, cppcheck, gersemi…) | las reglas pasan a ser opciones de línea de comandos | `"-i": 2`, `"--severity": "warning"` |
| configuraciones compartidas (Ruff, RuboCop, SQLFluff, djLint, markdownlint, vsg, groovy, dotenv) | el linter **hereda** las reglas del formateador | la longitud de línea se fija una sola vez |

Quitar una clave devuelve el valor por defecto de la imagen; para desactivar una regla,
ponla explícitamente (`false`, `null`, `"off"`, `"disable"`, lo que use la herramienta).

## Marcas identificativas

`formatting.qs-marker.rules` contiene el shebang (`"shebang": "#!/usr/bin/env bash"`,
`"always": true` para shell) o la modeline que se usa en las extensiones ambiguas
(`"modeline": "% -*- mode: matlab -*-"`). Los scripts reciben el shebang cuando son ejecutables
en git o no tienen extensión; los scripts de shell, siempre. El cambio se añade al commit.

## Ejemplos

```jsonc
// Python: 120 columnas para el formateador Y el linter (el linter lo hereda)
"python": { "formatting": { "ruff-format": { "rules": { "line-length": 120 } } } }

// Java: fijar el nivel del lenguaje y relajar un límite de Checkstyle
"java": { "version": "17", "analysis": { "checkstyle": { "rules": { "MethodLength": { "max": "120" } } } } }

// SQL: PostgreSQL en lugar de Oracle
"sql": { "version": "postgres" }

// XML: validar contra un esquema del repositorio (XML_SCHEMA de la v1)
"xml": { "analysis": { "xmllint-schema": { "rules": { "schema": "schemas/app.xsd" } } } }

// Dockerfile: probar el formateador opt-in
"dockerfile": { "formatting": { "dockerfmt": { "enabled": true } } }

// Módulo heredado: solo sintaxis
"perl": { "level": "syntax" }

// Asociar una extensión extra a un lenguaje
"jsp": { "extensions": [".jspx2"] }

// Pruebas al hacer push (tienen prioridad sobre .quality-tests)
"tests": { "commands": ["mvn -B -q test"], "autodetect": false }
```

## Dónde está cada cosa

| Ruta | Qué es |
| --- | --- |
| `.quality-rules.json` | las reglas (esto es lo que editas) |
| `.git/quality-suite/rules.applied.json` | instantánea de las últimas reglas aplicadas |
| `.git/quality-suite/generated/` | configuraciones nativas generadas a partir de las reglas |
| `.git/quality-suite/quality-suite.log` | SUCCESS/ERROR por fichero y herramienta + cambios de reglas |
| `.git/quality-suite/tests.txt` | comandos de pruebas exportados para el hook de push |
| `schema/quality-rules.schema.json` | esquema JSON (autocompletado, validación, valores por defecto) |
