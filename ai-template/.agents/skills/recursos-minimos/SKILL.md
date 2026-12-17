---
name: recursos-minimos
description: Usar siempre, en cada sesion y en cada agente: desconectar los conectores, MCP y herramientas externas que no se necesiten, guardar un resumen vivo del contexto en la memoria del proyecto y gastar lo minimo en recursos externos (red, imagenes docker, modelos caros).
---

# Recursos minimos

Aplica a toda sesion y a todo agente, desde el primer comando.

## Conectores y herramientas externas

- Al empezar, listar solo los conectores y MCP que la tarea necesita. Desconectar el resto.
- Un conector se vuelve a conectar solo cuando un paso concreto lo necesita, y se desconecta
  de nuevo al terminar ese paso.
- No cargar esquemas de herramientas diferidas que no se vayan a usar.

## Resumen vivo del contexto

- Mantener en la memoria del proyecto un resumen corto: que se hace, decisiones tomadas,
  siguiente paso. Actualizarlo tras cada paso relevante.
- Asi la sesion puede retomarse sin depender del historial del chat.
- No copiar en el resumen salidas largas: solo rutas, ids y conclusiones.

## Consumo minimo de recursos externos

- Llamadas de red: solo las imprescindibles. Una lectura publica simple se hace con una
  peticion directa, no con un navegador.
- Imagenes docker: no reconstruir si la existente sirve. Reconstruir solo si cambia el
  Dockerfile o sus dependencias.
- Modelos: usar el mas barato que sirva para la tarea. Reservar los modelos caros para
  planificar y revisar.
- Respetar la clase de datos: lo `regulated` nunca sale a endpoints externos no permitidos.

## Lectura y salidas

- Leer solo lo necesario de cada fichero: rangos de lineas, cabeceras, `grep` antes que leer
  completo.
- Filtrar las salidas de comandos: `head`, `tail`, `grep` o conteos. Nunca volcar logs enteros.
- Si una salida se corta, pedir el fragmento que falta, no el fichero entero.

## Checklist

- [ ] Solo los conectores y MCP de este paso estan conectados.
- [ ] El resumen vivo en memoria esta al dia (hecho, decisiones, siguiente paso).
- [ ] Ninguna llamada de red o imagen docker innecesaria.
- [ ] Se usa el modelo mas barato que sirve.
- [ ] Ficheros leidos por rangos y salidas filtradas.
