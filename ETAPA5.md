# Etapa 5 — Se elimina la encuesta de satisfacción (despliegue en el servidor)

La calificación de 1 a 5 estrellas que se agregó en la Etapa 3 se elimina del sistema por completo.

## Qué cambia

| Componente | Cambio |
|---|---|
| Base de datos | `BD_Etapa5.sql` borra `incidencias.calificacion`, `incidencias.fechacalificacion` y `lineabase.satisfaccionpromedio`, la función `sp_incidencias_calificar` y el trigger que limpiaba la calificación. Vuelve a crear `sp_incidencias_listar`, `sp_lineabase_obtener` y `sp_lineabase_guardar` sin esos campos. |
| Bot | Ya no envía los botones de estrellas al resolver o cerrar un ticket. Si alguien toca un botón de un mensaje viejo, el bot responde "La encuesta de satisfacción ya no está disponible" y quita los botones. El correo del reporte mensual ya no trae la línea de satisfacción. |
| API | Se quita `POST /api/incidencias/:id/calificacion` y los botones de estrellas en los avisos de Telegram. |
| App móvil | Se quita "¿Cómo calificas la atención?" del detalle del ticket. |
| Escritorio | Se quita la columna "Calif." de Incidencias y el campo "Satisfacción" de la línea base (Informe final). |
| Reportes | El reporte mensual (PDF, Excel y correo) y el Informe final ya no tienen el indicador de satisfacción. En el Excel del Informe final, la hoja "Mes a mes" pierde las columnas "Satisfacción" y "Calificaciones". |

Los registros de auditoría con la acción "Calificar" se conservan como historial.

**No se puede deshacer:** las calificaciones que ya existían se borran. Para recuperarlas habría que restaurar el respaldo.

## Pasos

Todo se actualiza junto: el Bot, la API y el escritorio anteriores leen las columnas que se borran y fallarían con la base nueva.

1. **Respaldo**
   ```
   "C:\Program Files\PostgreSQL\18\bin\pg_dump.exe" -U postgres -Fc --create -f C:\Respaldos\APPB\antes_etapa5.dump dbincidencias
   ```
   Copia también las carpetas actuales del Bot y de la API.
2. **Detener** los servicios Incidencias Telegram Bot y APPB API Node Server.
3. **Base de datos:** ejecutar `BD_Etapa5.sql` en pgAdmin como `postgres`, en `dbincidencias`. Al final muestra cuántas calificaciones se borraron.
4. **API:** copiar `api-mock\index.js` y `api-mock\db_postgres.js` (sin tocar `.env`) y reiniciar el servicio.
5. **Bot:** compilar en Release y reemplazar los archivos sin tocar `Bot.exe.config`. Iniciar el servicio.
6. **Escritorio:** generar el instalador con `generar_instalador.bat` e instalarlo en cada PC.
7. **App móvil:** generar el APK nuevo e instalarlo.

## Pruebas

1. Escritorio, Incidencias: la lista carga y ya no aparece la columna "Calif.".
2. Dashboard → Informe final: la línea base no tiene "Satisfacción"; se guarda y el PDF y el Excel se generan sin ese indicador.
3. Telegram: un técnico marca Resuelto un ticket; quien lo reportó recibe el aviso sin botones de estrellas.
4. Telegram: tocar un botón de estrellas de un mensaje viejo muestra "La encuesta de satisfacción ya no está disponible".
5. App móvil: el detalle de un ticket resuelto ya no pregunta por la calificación.

## Si hay que volver atrás

```
dropdb -U postgres dbincidencias
pg_restore -U postgres -C -d postgres C:\Respaldos\APPB\antes_etapa5.dump
```

Y vuelve a poner las carpetas anteriores del Bot, la API y el escritorio.
