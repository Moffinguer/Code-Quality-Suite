# Soporte

<!-- Convention: GitHub support resources (https://docs.github.com/en/communities/setting-up-your-project-for-healthy-contributions/creating-a-file-for-support-resources). -->

## Ayúdate tú primero

| Problema | Consulta |
| --- | --- |
| un mensaje de un hook | [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md), [FAQ.md](FAQ.md) |
| instalación, actualización | [INSTALL.md](INSTALL.md), sección 10 |
| reglas, codificación, mensajes de commit | [docs/QUALITY-RULES.md](docs/QUALITY-RULES.md) |
| ramas, versiones, releases | [docs/GIT-WORKFLOW.md](docs/GIT-WORKFLOW.md) |
| agentes de IA y la pasarela | [docs/AI-SETUP.md](docs/AI-SETUP.md), [docs/AI-DEMO.md](docs/AI-DEMO.md) |

## Qué reunir antes de preguntar

```bash
suite="$(sed -n 's/^QUALITY_SUITE_DIR="\(.*\)"/\1/p' "$(git rev-parse --git-path hooks)/quality-suite.env")"
cat "$suite/VERSION"                                   # suite version
git actualizar-suite --status                          # image, languages, repositories
tail -n 50 .git/quality-suite/quality-suite.log        # what the gate did
tail -n 50 ~/.config/code-quality-suite/install.log    # the last tools install
QUALITY_LOG_LEVEL=DEBUG git commit                     # the failing commit, with every detail
```

Quita contraseñas, claves y datos personales de los logs antes de enviarlos.

## Dónde preguntar

Escribe al mantenedor indicado en [MAINTAINERS.md](MAINTAINERS.md), o abre una incidencia en las
[GitHub Issues](https://github.com/Moffinguer/Code-Quality-Suite/issues) del repositorio. Problemas de
seguridad: solo por [SECURITY.md](SECURITY.md).
