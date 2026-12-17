---
name: nunca-parado
description: Usar cuando haya que esperar a la suite de calidad, a un comando largo o a otro agente. No quedarse parado: seguir con trabajo que no dependa de la espera.
---

# Nunca parado

Esperar no es trabajo. Mientras algo largo corre, el agente avanza en otra tarea.

## Reglas

1. Lo largo (suite de calidad, tests completos, build, otro agente) se lanza en segundo plano.
2. Mientras corre, sigue con una tarea que no dependa de su resultado.
3. Si la tarea siguiente depende del resultado, no te quedes parado. Elige una:
   - Rama hermana bajo el mismo padre. La crea el lead con `git nr <nombre> --from <ORIGINAL>`;
     el agente nunca crea ramas.
   - Esqueleto de lo siguiente (ver skill `base-compartida`), que luego se traslada con
     `git cherry-pick -x`.
4. Revisa el resultado en cuanto avise que ha terminado. No hagas polling: no consultes el
   estado en bucle ni repitas `sleep`.
5. Anota en la memoria lo que queda en vuelo: comando, rama, hora de lanzamiento y que
   depende de ello. Si se corta la sesion, la siguiente retoma desde esa nota.
6. Lo que sigue en vuelo al cerrar la tarea se reporta con su estado, no se da por hecho.

## Ejemplo

La suite de calidad de la oleada 2 tarda unos 35 min.

- Minuto 0: se lanza `qs-run.sh` en segundo plano sobre los ficheros de la oleada 2.
- Minuto 0 a 35: mientras, se prepara la oleada 3 (esqueleto en una rama hermana, tests
  nuevos, documentacion que no depende de la oleada 2).
- Memoria: "en vuelo: qs-run oleada 2 (lanzado 10:05); depende de ello: integrar oleada 2".
- Minuto 35: llega el aviso del resultado. Se revisa el informe, se corrigen los hallazgos y
  se traslada el esqueleto con cherry-pick solo si la oleada 2 quedo limpia.

## Checklist antes de parar

- [ ] No hay ningun comando largo sin revisar.
- [ ] Lo que queda en vuelo esta anotado en la memoria.
- [ ] El trabajo preparado mientras tanto esta en commits atomicos y subido.
