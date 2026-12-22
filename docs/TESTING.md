# Pruebas al hacer push

Las pruebas se ejecutan solo en una operación delicada (el push), mediante `scripts/run-tests.sh`,
que invoca el hook pre-push. Se ejecutan en el host (necesitan la cadena de herramientas del
proyecto) y cualquier fallo bloquea el push.

## Precedencia

1. **Fichero de reglas**: `"tests": {"commands": [...]}` en `.quality-rules.json` (el motor los
   exporta a `.git/quality-suite/tests.txt` para el hook).
2. **`.quality-tests` explícito** en la raíz del repositorio (un comando por línea, `#` =
   comentario). Si existe, se ejecutan esos comandos: no se adivina nada.
3. **Autodetección** (opt-in: `"tests": {"autodetect": true}` o `QUALITY_TESTS_AUTODETECT=1`): la
   primera coincidencia entre `pom.xml` → `mvn -B test`, Gradle → `./gradlew test`,
   `package.json` con un script de test → `npm test`, `Cargo.toml` → `cargo test`, `go.mod` →
   `go test ./...`, `Makefile` con un objetivo `test:` → `make test`.
4. **Nada** definido → se omiten las pruebas (sin pruebas, sin bloqueo).

## Ejemplo de `.quality-tests`

```text
mvn -B test
# npm test --silent
# pytest -q
```

Copia `.quality-tests.example` a `.quality-tests` y edítalo. Cada comando se ejecuta desde la
raíz del repositorio; los resultados se registran con el sistema de logging (`comp=tests`).

## Notas

- Es independiente de `QUALITY_HEAVY_CMD` (un único comando arbitrario previo al push); pueden
  convivir. Las pruebas se ejecutan antes de la etapa pesada.
- La selección de pruebas por expresión regular no está implementada; define los comandos exactos
  que quieras.
