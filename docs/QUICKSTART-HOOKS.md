# Inicio rápido: los hooks de calidad

Lo que necesitas en la máquina: **Git** (Git Bash en Windows) y **Docker** en marcha. Nada más:
cada formateador y cada linter vive en una imagen de Docker. Los comandos son para Git Bash o cualquier bash.

## 1. Una vez por máquina (2 minutos)

```bash
cd /c/dev                                        # cualquier carpeta; guarda la suite ahí
unzip code-quality-suite.zip
bash code-quality-suite/git-integration/setup-global.sh
```

Obtienes `git clonar <url>` (clon + hooks), `git actualizar-suite` (actualizaciones, sección 5) y una
plantilla de clon: los repositorios que clones desde ahora instalan los hooks por sí mismos en su primer
commit.

## 2. Cada repositorio (un comando)

| Situación | Comando |
| --- | --- |
| clonar uno nuevo | `git clonar https://.../repo.git` |
| un clon que ya tienes | `bash /c/dev/code-quality-suite/bootstrap.sh /path/to/repo` |
| solo hooks, nada preinstalado | `bash /c/dev/code-quality-suite/install.sh /path/to/repo` |

`bootstrap` gestiona además el bloque de `.gitattributes` (finales de línea LF) y preinstala las herramientas
de los lenguajes que ya están en el repositorio; `install.sh` deja eso para el primer commit.

## 3. Qué se instala

```text
~/.config/code-quality-suite/              (Windows: %USERPROFILE%\.config\code-quality-suite)
├── hooks/        the 7 hooks, ONE copy for the whole machine
└── repos.list    repositories that use them (for updates)

<repo>/.git/hooks/pre-commit  ->  ~/.config/code-quality-suite/hooks/pre-commit   (symbolic link, x7)
<repo>/.git/hooks/quality-suite.env   this repository's settings (suite folder, versions)
<repo>/.quality-rules.json            the rules; created on the first commit, git-ignored

Docker image code-quality-suite:<version>   ONE for every repository; tools are added per language
```

Los hooks comunes solo localizan la carpeta de la suite y ejecutan sus hooks, así que la lógica vive en un solo
sitio. En Windows, los enlaces simbólicos necesitan el Modo de desarrollador (Configuración > Sistema > Para programadores).
Sin él, cada hook del repositorio es un fichero de una línea que llama al común: mismo comportamiento, nada que
mantener. `QS_HOOK_LINKS=0` fuerza esa forma (por ejemplo, en repositorios de una unidad de red).

## 4. Los primeros commits

Cada comprobación se ejecuta en un contenedor desechable (`--rm`, sin red, de solo lectura) creado desde la
imagen compartida. Las herramientas viven en la imagen, no en el contenedor, así que todos los repositorios usan las
mismas y no hay nada que limpiar entre commits.

| Cuándo | Qué pasa |
| --- | --- |
| primer commit en la máquina (repo A: Java + CSS) | construye la imagen base, añade una capa con las herramientas de Java y CSS (red, una vez) |
| primer commit en el repo B (Python + C) | misma imagen: añade una capa solo con Python y C |
| el repo A añade luego un fichero Python | nada que instalar: Python ya está en la imagen |
| dos repositorios se instalan a la vez | uno espera al otro (cerrojo de toda la máquina), y después instala solo lo que aún falta |

El primer commit de un lenguaje nuevo tarda unos minutos; después, un commit tarda segundos.
Para ver qué hay instalado: `git actualizar-suite --status`.

## 5. Actualizar la suite

1. Sustituye la carpeta de la suite por la versión nueva (bórrala y descomprime la nueva en la misma
   ruta; también funciona una carpeta distinta).
2. `git actualizar-suite` (o `bash <nueva carpeta>/scripts/qs-update.sh` si cambió la carpeta).
3. Haz commit como siempre: el primer commit de cada repositorio reinstala las herramientas de sus
   lenguajes, igual que una primera instalación.

Detalles, y los mismos pasos a mano con comandos de docker: `docs/UPDATING.md`.

## 6. Día a día

| Comando | Hace |
| --- | --- |
| `git commit` | formatea y comprueba los ficheros preparados; bloquea ante errores (registro: `.git/quality-suite/quality-suite.log`) |
| `git push` | las mismas comprobaciones en modo de solo lectura sobre lo que subes, después los tests del proyecto |
| `git np / nr / es / subir / integra / arbol` | modelo de ramas (`docs/GIT-WORKFLOW.md`) |
| editar `.quality-rules.json` | cambiar reglas, niveles, versiones (`docs/QUALITY-RULES.md`) |

Saltar una vez (el CI seguirá comprobando): `git commit --no-verify`.

## Quitar de un repositorio

Borra los 7 hooks y `quality-suite.env` de `.git/hooks/`, y la línea del repositorio en
`~/.config/code-quality-suite/repos.list`. La imagen se queda para los demás repositorios.
