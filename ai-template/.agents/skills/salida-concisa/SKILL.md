---
name: salida-concisa
description: Usar siempre, en cada respuesta e informe de cualquier agente. Fija el estilo de salida: respuestas cortas, sin narrar pasos, al dato, y un resumen de lectura rapida con pros y contras cada vez que un cambio genere dudas o se termine.
---

# Salida concisa

Aplica a toda respuesta, informe de agente y mensaje de commit o de PR.

## Estilo

- Responder corto: el dato primero, despues solo lo que el lector necesita para actuar.
- No repetir lo que el humano ya sabe ni lo que ya se dijo en la conversacion.
- No narrar pasos ("primero leo, luego edito..."). Informar del resultado.
- Tocar solo lo imprescindible; si algo queda fuera del encargo, mencionarlo en una linea.
- Sin relleno, sin emojis, sin frases de cortesia ni resumenes de lo que se acaba de decir.
- Rutas absolutas y comandos exactos cuando sirvan para verificar.

## Resumen de lectura rapida (obligatorio)

Usarlo cada vez que un cambio genere dudas o al terminar una tarea. Formato fijo, nada denso:

1. Una linea: que se hizo o que se propone.
2. Pros: 2 a 4 vinetas.
3. Contras: 2 a 4 vinetas.
4. Una linea: que falta o que se necesita decidir (o "nada" si ya no falta).

Ejemplo:

```text
Se propone guardar el estado en RESUME antes de cada paso del plan.
- Pros:
  - Si se corta la sesion, se retoma sin releer el historial.
  - Cada paso queda registrado y es facil de revisar.
- Contras:
  - Un paso mas por tarea, con algo de coste de tokens.
  - El RESUME puede quedar desfasado si nadie lo actualiza.
Falta: decidir si el RESUME va en pending-work o en un fichero nuevo.
```

## Reglas

- El resumen va al final del informe, no sustituye al dato principal.
- Si no hay duda ni cambio que resumir, no se anade seccion vacia.
- Si hay una decision pendiente del humano, el resumen la deja escrita en la ultima linea.
- Los documentos y la informacion van en espanol; el codigo, identificadores y comentarios en ingles.
