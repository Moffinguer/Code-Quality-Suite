# Versiones fijadas

Toda herramienta, entorno de ejecución y paquete que instala la imagen está fijado a una versión
exacta, de modo que dos máquinas (o la misma máquina un mes después) analizan el código con
exactamente las mismas herramientas.

| Qué | Dónde se fija | Cómo |
| --- | --- | --- |
| Herramientas (npm, pip, releases de GitHub/URL, jars, phars) | `registry/src/*.py` | versiones exactas: `name@1.2.3`, `name==1.2.3`, etiqueta de release |
| Entornos de ejecución (Node, Go, Rust, Dart, Julia, PowerShell) | `registry/src/base.py` (`NODE_V`, `GO_V`...) | versión exacta; las descargas se comprueban contra el SHA-256 del proveedor cuando lo publica |
| Paquetes apt (Ubuntu 24.04) | `Dockerfile` `ARG QS_APT_SNAPSHOT` | el archivo de Ubuntu tal como estaba en esa fecha (snapshot.ubuntu.com); `QS_APT_SNAPSHOT=off` usa el archivo vivo |
| Imagen base | `base-image.lock` (opcional) | digest de Ubuntu; se crea con `scripts/build-image.sh --pin <suite-dir>` |

Regla usada al elegir versiones: el último release estable publicado por el proyecto (sin
alpha/beta/rc/dev/nightly), en la línea LTS cuando la comunidad la tiene (Node 24 LTS, OpenJDK
21, .NET 10), salvo que una dependencia lo impida (véase "Retenidas a propósito" más abajo).

Si el servidor de snapshots no es accesible (proxy corporativo), la construcción avisa y recurre
al archivo vivo; las versiones instaladas son entonces las actualizaciones actuales de Ubuntu.

## Comprobar actualizaciones

```bash
python3 tools/check-versions.py                  # report: ok | update | held
python3 tools/check-versions.py --verify-assets  # also check every release asset still downloads
python3 tools/check-versions.py --only npm,pip --json
```

Lee npm y PyPI y lista las etiquetas de GitHub con `git ls-remote` (sin token y sin límite de
peticiones de la API). Para cada `update` comprueba además que el nuevo release publica de verdad
los ficheros que descargamos. Para subir de versión: edita la versión en `registry/src/`, ejecuta
`python3 tools/gen.py`, las pruebas (`python3 -m unittest discover -s tests/unit`,
`python3 tests/noclash/run.py`, `bash tests/hooks/run.sh`) y reconstruye con `QS_REBUILD=1`.

## Retenidas a propósito

| Paquete | Fijado | Más nuevo | Por qué |
| --- | --- | --- | --- |
| typescript | 6.0.x | 7.x | typescript-eslint 8 admite `<6.1`; la 7.x es el port nativo (Go) sin la API de JS |
| graphql | 16.x | 17.x | graphql-schema-linter y @graphql-eslint exigen `^16` |
| regal | v0.43.0 | etiquetas v2.2.x | esas etiquetas no publican binarios de release |
| OpenJDK | 21 | 25 | ejecuta todas las herramientas JVM de aquí; algunas (detekt) aún no están certificadas en la 25 |

## Cambios en la 2.1

- dotenv-linter 4: subcomando `check`, `--ignore-checks` (el antiguo `--skip` en un fichero de
  reglas sigue funcionando), comprobación de actualizaciones desactivada
  (`DOTENV_LINTER_SKIP_UPDATES=1`).
- eslint-plugin-astro / astro-eslint-parser 3.x, .NET SDK 10, Node 24.21.0, Go 1.27.2,
  Rust 1.99.0, Dart 3.13.5, Julia 1.13.1 y actualizaciones de parche (véase `git log`).
