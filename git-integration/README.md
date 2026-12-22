# Integración con git (clonar y listo)

Ejecutar una vez por máquina:

```bash
./git-integration/setup-global.sh              # alias + first-commit self-install
./git-integration/setup-global.sh --on-clone   # ... and also offer it right after `git clone`
```

## `git clonar` (clonar y preparar en un solo comando)

```bash
git clonar https://github.com/owner/repo.git [dest]
```

Un alias global de git que ejecuta `bootstrap.sh` con la URL: clona (en `dest`, la carpeta en la
que estas, o `CQS_WORKSPACE` de `bootstrap.config`), añade el bloque de `.gitattributes`, construye
la imagen base, instala los hooks y preinstala las herramientas de los lenguajes que ya están en el
repositorio. Funciona desde Git Bash, cmd y PowerShell (git ejecuta los alias con su propio shell).

## Autoinstalación en el primer commit (init.templateDir)

Cada `git clone` / `git init` nuevo recibe un hook de plantilla: el primer commit o push instala la
suite y después ejecuta el hook real. No hay nada que recordar para los repositorios nuevos.

## Justo después de `git clone` (`--on-clone`, opcional)

Git ejecuta un hook de plantilla `post-checkout` al final de `git clone` (primer argumento = ref
nulo). Con `--on-clone` ese hook pregunta `Install the code-quality-suite in <repo>? [Y/n]` y
ejecuta el bootstrap. Los clones sin terminal (IDEs, CI) se omiten salvo que se defina
`CQS_AUTO_BOOTSTRAP=1`. Solo se ejecuta *tu* plantilla: los hooks del repositorio clonado nunca se
copian ni se ejecutan.

## Dónde viven los hooks

Una copia por máquina en `~/.config/code-quality-suite/hooks/` (Windows:
`%USERPROFILE%\.config\code-quality-suite\hooks`); el `.git/hooks/<nombre>` de cada repositorio es un
enlace simbólico a ella (o un stub de una línea donde los enlaces no están permitidos), y sus ajustes
propios quedan en `.git/hooks/quality-suite.env`. No se usa `core.hooksPath`: ocultaría los ajustes
propios del repositorio y chocaria con herramientas que gestionan los hooks de esa forma (Husky);
`install.sh` se niega a tocar hooks gestionados mediante `core.hooksPath` salvo que se defina
`QS_FORCE_HOOKS=1`.

## `git actualizar-suite`

Tras descomprimir una versión nueva de la suite: elimina los contenedores parados de la suite y las
imágenes de todas las demás versiones (los contenedores en ejecución nunca se paran y su imagen se
conserva; las etiquetas que no son versiones, como `wt-textot`, se conservan con una nota),
construye la nueva base y vuelve a apuntar cada repositorio instalado y esta configuración global.
`--keep-old` no elimina nada; `--status` muestra lo que se eliminaría. Ver `INSTALL.md` (sección 6).
