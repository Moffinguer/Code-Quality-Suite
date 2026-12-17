---
name: base-compartida
description: Usar al planificar o repartir trabajo entre ramas cuando unas dependen de otras; esqueleto estable trasladado con cherry-pick
---

# Base compartida entre ramas

Si una feature espera a X, no esperes: construye un esqueleto estable y llevalo con
`git cherry-pick -x` a cada rama que lo necesite. Asi todos los agentes trabajan a la vez y la
integracion final es minima.

## Cuando aplicarla

- Dos o mas ramas finales tocan la misma interfaz, fichero o fixture y una depende de la otra.
- Un agente quedaria parado hasta que otra rama termine.
- No la uses si la dependencia es solo logica pendiente: espera o divide la tarea.

## Como disenar el esqueleto

- Estable: solo lo que no va a cambiar (interfaces, firmas, estructura de ficheros).
- Minimo: stubs con su comentario de documentacion, fixtures y helpers compartidos.
- Sin logica que pueda cambiar: si dudas, dejala fuera.
- Commit atomico, mensaje Conventional ASCII, un solo commit.

## Donde vive

- Opcion A: su propia rama final, integrada primero en el ORIGINAL; las demas la sincronizan.
- Opcion B: un commit en la rama de la feature que manda; las otras lo reciben por cherry-pick.
- Elige A si lo usan varias ramas hermanas; B si solo una lo define.

## Como trasladarlo

- `git cherry-pick -x <sha>` en cada rama final que lo necesite (el `-x` deja el origen).
- Nunca `git merge` entre ramas finales.
- Lo hace el lead, o un agente solo con instruccion explicita del lead.
- Nunca sobre un ORIGINAL: ahi solo mueve `git integra`.

## Al integrar

- `git integra` hace rebase: el commit es identico (mismo parche), asi que se salta solo.
- Si alguien lo modifico en su rama, el conflicto es pequeno y localizado en esos ficheros.

## Avisar a los demas agentes

- `SendMessage` a cada agente afectado, o linea en su brief, con el sha y la rama de origen:
  "esqueleto <sha> en <rama>: haz `git cherry-pick -x <sha>` y sigue".
- El lead anota en el fichero de estado que ramas ya lo tienen.

## Riesgos

- El esqueleto cambia demasiado: rehazlo en un commit nuevo y trasladalo otra vez; nunca
  reescribas el commit ya repartido.
- Meter logica en el esqueleto: genera conflictos al integrar. Mantenlo minimo.
- Olvidar una rama: comprueba con `git log --grep "cherry picked from commit <sha>"`.
