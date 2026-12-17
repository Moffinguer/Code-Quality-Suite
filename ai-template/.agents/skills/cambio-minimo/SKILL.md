---
name: cambio-minimo
description: "Usar siempre que se edite código o documentación: tocar solo lo imprescindible para la tarea, sin refactors, formateos ni renombrados que no se pidan."
---

# Cambio mínimo

Cada commit hace una sola cosa y su diff se lee en un minuto.

## Qué tocar

- Solo los archivos y líneas que necesita la tarea pedida.
- Nada de refactors, formateos, reordenar imports ni limpiezas de paso.
- No renombrar ni mover lo que no se pide, aunque parezca mejor.
- Un cambio de comportamiento y un cambio de estilo van en commits separados.

## Qué hacer con lo que se ve fuera de alcance

Si ves algo mejorable o un fallo que no es la tarea:

1. No lo cambies en este commit.
2. Anótalo: un error en `dev_documents/KNOWN-BUGS.md`; una mejora en la cola de la versión (pending work).
3. Sigue con tu tarea.

## Cómo comprobarlo antes de commitear

1. `git diff --stat`: ¿aparecen solo los archivos previstos? Si sobra uno, quita sus cambios con `git restore <archivo>` (solo si son tuyos y no intencionados).
2. `git diff`: revisa cada hunk y pregúntate si lo pide la tarea. Si no, quítalo.
3. `git diff --check`: sin espacios al final de línea ni cambios de fin de línea no pedidos.
4. Si el diff no cabe en un minuto de lectura, parte el trabajo en commits atómicos.

## Ejemplo

Tarea: "validar el NIF en el alta de usuarios".

Bien: un diff de 6 líneas.

```diff
+    if (!validateNif(nif)) {
+        throw new IllegalArgumentException("invalid NIF");
+    }
```

Mal: el mismo bloque, más un "reordenar imports", un renombrado de `tmp` a `nifTemporal` y un formateo de 40 líneas del archivo. Esos cambios van en otro commit o se anotan; nunca en este.

## Antes de dar la tarea por terminada

Resume el cambio en pocas líneas, con pros y contras, para que el humano lo lea rápido. Si tienes dudas sobre el alcance, pregunta antes de tocar más.
