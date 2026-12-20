---
name: salida-en-vivo
description: Usar siempre que se lance un script o comando largo. El humano debe ver su salida en tiempo real, no solo que se ha lanzado.
---

# Salida en vivo

Decir "se ha lanzado X" no basta. El humano quiere ver lo que escribe el comando mientras corre.

## Reglas

1. Lo largo (suite de calidad, tests, build, instalacion, script de datos) se lanza con su
   salida escrita a un fichero de log, por ejemplo `<temporal>/<nombre>.log`.
2. Abre una pestana visible del terminal del cliente que siga ese fichero:
   - PowerShell: `Get-Content -Wait -Tail 40 <fichero>`
   - bash: `tail -f <fichero>`
3. Alternativa: ejecuta el comando directamente en esa pestana, para que la salida salga
   ahi sin fichero intermedio.
4. Reutiliza la pestana si ya existe para esa tarea; no abras una nueva por cada comando.
5. Cierra o para la pestana al terminar el comando (Ctrl+C en el seguimiento, o cierra la
   pestana). Indica en el informe si quedo abierta.
6. Nunca hagas polling del fichero para el humano: no consultes el log en bucle ni repitas
   `sleep` para ver si ha avanzado. La pestana ya muestra la salida.
7. Combina con `nunca-parado`: mientras corre, sigue con trabajo que no dependa del resultado.
   Revisa el resultado cuando el comando termine.

## Checklist

- [ ] La salida del comando se escribe a un fichero o corre en una pestana visible.
- [ ] Hay una pestana que la muestra, reutilizada si ya existia.
- [ ] Al terminar, la pestana se cierra o se para, y se informa.
- [ ] No se ha hecho polling para el humano.
