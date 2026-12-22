# Contribuir

<!-- Convention: GitHub guidelines for repository contributors (https://docs.github.com/en/communities/setting-up-your-project-for-healthy-contributions/setting-guidelines-for-repository-contributors). -->

Gracias por mejorar la suite. Lee primero el [código de conducta](CODE_OF_CONDUCT.md); el entorno
y las pruebas están en [DEVELOPMENT.md](DEVELOPMENT.md).

## Las reglas

1. **Todo es local y sin conexión en el momento de la comprobación.** Sin servidores ni
   herramientas propietarias; una herramienta que necesita red pertenece a la construcción de la
   imagen, nunca a una comprobación.
2. **Fija las versiones.** Una herramienta nueva llega con su versión (y `sha256=` cuando se
   conoce) en `registry/src`; `python3 tools/gen.py` regenera los ficheros generados.
3. **El contenedor se mantiene endurecido**: `--network none --read-only --cap-drop ALL
   --security-opt no-new-privileges`.
4. **Windows importa.** Todo script funciona en Git Bash: sin `jq`, sin opciones solo de GNU sin
   alternativa, rutas del anfitrión mediante `qs_hostpath`.
5. **Las pruebas lo demuestran.** Un cambio de comportamiento viene con una comprobación en
   `tests/hooks/run.sh` o `tests/unit/test_engine.py`, y todas las pruebas pasan:

   ```bash
   python3 tests/unit/test_engine.py && bash tests/hooks/run.sh && python3 tools/gen.py --check
   ```

6. **Código, identificadores y comentarios en inglés**; la documentación en español. Comentarios
   mínimos, `why:` para las decisiones ([docs/CODE_STYLE.md](docs/CODE_STYLE.md)).
7. Ficheros en **UTF-8**, finales de línea LF.

## Commits

Conventional Commits, solo ASCII, asunto de hasta 50 caracteres:

```text
feat(engine): detect mojibake in staged files
fix(hooks): keep unstaged edits on a failed commit
docs: group the install guides in INSTALL.md
```

### Tipos aceptados

Los `commit.types` por defecto del motor (`engine/policy.py`); un proyecto puede cambiarlos en
`.quality-rules.json`. La última columna es el grupo de la entrada del changelog
(`engine/changelog.py`); los tipos "omitido" nunca llegan al changelog.

| Tipo | Significado | Grupo del changelog |
| --- | --- | --- |
| `feat` | una funcionalidad nueva | Added |
| `fix` | una corrección de error | Fixed |
| `docs` | solo documentación | omitido |
| `style` | formato, sin cambio de comportamiento | omitido |
| `refactor` | cambio de código que ni corrige ni añade | Changed |
| `perf` | mejora de rendimiento | Changed |
| `test` | añadir o corregir pruebas | omitido |
| `build` | sistema de construcción, dependencias, imagen | Changed |
| `ci` | configuración de CI | omitido |
| `chore` | mantenimiento, herramientas | omitido |
| `revert` | deshacer un commit anterior | Changed |

### Reglas

- Solo ASCII (escribe "anadir validacion", no tildes ni eñes) y un asunto de como máximo 50
  caracteres.
- Un `!` tras el tipo o el ámbito (`feat(api)!: drop the old flag`), o un pie `BREAKING CHANGE:`,
  marca un cambio incompatible.
- Trailers: `Files:` lista los ficheros del commit (lo añade el hook) y `Norms: <ids>` lista las
  normas aplicadas, cuando el proyecto tiene un mapa de normas.

Un cambio lógico por commit. Un cambio visible para el usuario lleva una línea en
[CHANGELOG.md](CHANGELOG.md) (Common Changelog: imperativo, con una referencia) en el mismo
cambio.

## Proponer un cambio

Describe el problema y el cambio, adjunta la salida de las pruebas e indica cómo lo probaste en
Windows cuando toca los hooks o los scripts. Los responsables de [CODEOWNERS](CODEOWNERS) lo
revisan.
