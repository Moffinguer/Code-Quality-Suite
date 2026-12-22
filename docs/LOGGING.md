# Logging (normalizado, localizable con grep)

Todo mensaje de herramienta o de hook pasa por un único formato estructurado para poder
detectarlo y filtrarlo después. Está implementado en `log-lib.sh` (hooks de git, lado del host) y
en `engine/qslog.py` (el motor de análisis en el contenedor); ambos escriben el mismo formato en
el mismo fichero.

## Formato

Texto (por defecto):

```text
<ts> <LEVEL> comp=<component> [file=<f>] [action=<a>] [status=<SUCCESS|ERROR>] msg="..."
```

JSON (un objeto por línea) con `QUALITY_LOG_FORMAT=json`.

Cuando un paso falla, se imprime la salida de la propia herramienta con cada línea atribuida como
`[qs:<language>:<tool>] <line>`; los pasos correctos permanecen en silencio (su resultado queda
en el log).

## Ajustes (variables de entorno, p. ej. en `.git/hooks/quality-suite.env`)

| Variable | Por defecto | Significado |
| ----- | --------- | --------- |
| `QUALITY_LOG_LEVEL` | INFO | DEBUG / INFO / WARN / ERROR |
| `QUALITY_LOG_FORMAT` | text | text o json |
| `QUALITY_LOG_CONSOLE` | WARN | qué se repite además en el terminal |
| `QUALITY_LOG_FILE` | `.git/quality-suite/quality-suite.log` | fichero al que añadir también |

## Qué se registra

- **Ejecución del motor**: `comp=engine` inicio y fin de la ejecución; por cada fichero y cada
  paso una línea `comp=<language> file=<f> action=<tool> status=SUCCESS|ERROR` (p. ej. "format by
  prettier", "lint by checkstyle failed"); `status=SKIP` cuando falta una herramienta o no puede
  ejecutarse sin conexión.
- **Fichero de reglas**: `comp=rules` cuando se crea el fichero, cuando se añade un lenguaje
  (con el origen de la versión), cada cambio (`added|modified|removed <path>: old -> new`) y la
  regeneración de las configuraciones nativas.
- **Marcas identificativas**: `comp=marker action=fix` cuando se añade un shebang o una modeline.
- **Instalador** (salida de la construcción de la imagen): `[qs-install] INFO|WARN|ERROR …`,
  incluido el sha256 de cada descarga sin versión fijada.
- **Hooks**: `comp=pre-commit` / `comp=pre-push`: una línea por fichero
  (`msg="staged"/"pushing" file=Y action=fix/check`) y un resultado final de la ejecución.
- **Pruebas**: `comp=tests`: una línea de resultado por comando.

## Revisión

```text
grep 'status=ERROR' .git/quality-suite/quality-suite.log     # everything that failed
grep 'comp=python'  .git/quality-suite/quality-suite.log     # one tool/language
grep 'comp=pre-push' .git/quality-suite/quality-suite.log    # push history
grep 'comp=rules'    .git/quality-suite/quality-suite.log    # every change to the rules file
```
