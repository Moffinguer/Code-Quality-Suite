# Otras herramientas de puerta de calidad

> En desarrollo: el desarrollo con agentes de IA solo está probado y configurado con Claude Code.
> OpenCode y otros modelos, la pasarela de modelos y la base de datos de ai-stack aún no son
> funcionales.

Qué más existe para garantizar la calidad antes de que el código aterrice, cómo se relaciona con
esta suite y qué se deja fuera a propósito. Regla práctica: **el hook de commit se mantiene
rápido, local y sin conexión; todo lo que necesite descargar una base de datos, un servidor o la
compilación completa del proyecto pertenece a la etapa pesada del push o a la CI.**

## Próximos pasos recomendados (para un contexto Java/JSP/Maven)

1. **CI como puerta inevitable**: `scripts/ci-check.sh` en cada pull request, con el fichero de
   reglas versionado (los hooks se pueden saltar con `--no-verify`, la CI no).
2. **Vulnerabilidades de dependencias en la CI**: OSV-Scanner o Trivy (`trivy fs`, SBOM + CVE).
   Ambos necesitan una base de datos de vulnerabilidades (se descarga a diario), así que no
   encajan en un hook sin conexión.
3. **Cobertura en las líneas modificadas**: JaCoCo en `mvn verify` (etapa pesada) + `diff-cover`
   para fallar solo cuando el código nuevo no tiene pruebas.
4. **Reglas de arquitectura como pruebas**: ArchUnit (capas, ciclos, nombres) se ejecuta con
   `mvn test`.
5. **Patrones de seguridad**: Semgrep CE con reglas incluidas en el repositorio (sin descarga del
   registro), en `strict` o en la CI.
6. **Duplicados**: PMD CPD o jscpd en la CI (necesitan todo el código base para ser útiles).
7. **Comentarios en el PR**: reviewdog publica la salida de cualquier linter como comentarios de
   revisión.

## Marcos de hooks

| Herramienta | Qué es | Relación con esta suite |
| --- | --- | --- |
| pre-commit | marco de Python, `.pre-commit-config.yaml` por repositorio, entornos de herramienta por hook | ejecutor alternativo; esta suite ya aporta aislamiento (Docker) y el fichero único de reglas |
| lefthook | ejecutor rápido en Go, trabajos en paralelo, apto para monorepos | puede llamar a los hooks de la suite como un solo trabajo |
| husky + lint-staged | estándar del ecosistema Node | solo repositorios centrados en JS; puede llamar a la suite |

## Agregadores (muchos linters en uno)

| Herramienta | Notas |
| --- | --- |
| MegaLinter | Docker, más de 100 linters, orientado a CI; imágenes enormes. Sus descriptores inspiraron este registro |
| super-linter | agregador de GitHub; solo CI |
| Trunk Check | ejecutor local hermético con caché; CLI gratuita, funciones en la nube opcionales |
| qlty | CLI de código abierto (sucesora del motor de Code Climate), plugins locales |
| treefmt | un solo comando para muchos formateadores (centrado en Nix) |

Esta suite se diferencia en: instalación por lenguaje bajo demanda, un fichero de reglas con
reglas base, niveles sin choques, marcas identificativas y ejecución sin conexión.

## Análisis estático más allá de los linters por lenguaje

| Herramienta | Local/sin conexión | Estado aquí |
| --- | --- | --- |
| Semgrep CE | sí, con reglas locales | candidata para `strict` (las reglas deben incluirse en el repositorio) |
| ast-grep | sí | candidata para reglas estructurales propias |
| PMD CPD, jscpd | sí | candidatas (CI) |
| Lizard | sí | **incluida** (strict) |
| SonarQube / SonarCloud, Codacy, DeepSource, Qodana | servidor/nube | excluidas por ahora |
| CodeQL | CLI local, la licencia limita el uso en código cerrado | excluida |
| Snyk | nube | excluida |

## Secretos y cadena de suministro

| Herramienta | Notas |
| --- | --- |
| Gitleaks | **incluida** (standard), reglas integradas |
| TruffleHog, detect-secrets | alternativas; la verificación de TruffleHog llama a la red |
| OSV-Scanner, Trivy, Grype | descargan bases de datos de vulnerabilidades: CI |
| Syft | generación de SBOM: CI/release |
| OWASP Dependency-Check | clave de la API de NVD + base de datos: CI |
| REUSE (`reuse lint`) | cabeceras de licencia / cumplimiento SPDX: candidata |

## Higiene de commits y revisión

| Herramienta | Notas |
| --- | --- |
| hook commit-msg (esta suite) | Conventional Commits, longitud del asunto |
| commitlint, gitlint | alternativas con conjuntos de reglas más ricos |
| reviewdog | salida de linters como comentarios del PR (cualquier CI) |
| Danger | reglas del PR (tamaño, changelog, etiquetas) |
| diff-cover | cobertura/calidad solo sobre el diff |
