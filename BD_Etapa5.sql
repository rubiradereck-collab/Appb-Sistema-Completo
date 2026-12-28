/* ============================================================================
   Etapa 5 — Sistema de Incidencias APPB (PostgreSQL)

   Qué hace: elimina por completo la encuesta de satisfacción (calificación de
   1 a 5 estrellas) que se agregó en la Etapa 3.
     - Borra las columnas incidencias.calificacion y incidencias.fechacalificacion
       (las calificaciones ya registradas se pierden).
     - Borra lineabase.satisfaccionpromedio.
     - Borra la función sp_incidencias_calificar y el trigger que limpiaba la
       calificación al reabrir un ticket.
     - Vuelve a crear sp_incidencias_listar, sp_lineabase_obtener y
       sp_lineabase_guardar sin esos campos.
   Los registros de auditoría con la acción "Calificar" se conservan como historial.

   ESTE CAMBIO NO SE PUEDE DESHACER sin restaurar un respaldo.

   Cómo ejecutarlo: como usuario postgres, en dbincidencias, después de
   BD_Etapa4.sql. Haz un respaldo antes. Se puede volver a ejecutar.
   Detén el Bot y la API antes, y actualízalos junto con el escritorio: las
   versiones anteriores todavía leen esas columnas y fallarían.

   Instalación nueva: BD_Completa.sql -> BD_Etapa2.sql -> BD_Etapa3.sql
                      -> BD_Etapa4.sql -> BD_Etapa5.sql -> BD_Datos_Iniciales.sql
                      -> BD_Seguridad_Roles.sql
   ============================================================================ */

BEGIN;

DO $$
BEGIN
    IF to_regclass('public.lineabase') IS NULL THEN
        RAISE EXCEPTION 'Primero ejecuta BD_Etapa3.sql y BD_Etapa4.sql.';
    END IF;
END
$$;

-- Cuántas calificaciones había, para el resumen del final
CREATE TEMP TABLE etapa5_resumen (calificaciones_borradas INT) ON COMMIT DROP;
DO $$
DECLARE
    v INT := 0;
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'public' AND table_name = 'incidencias' AND column_name = 'calificacion') THEN
        EXECUTE 'SELECT COUNT(calificacion) FROM incidencias' INTO v;
    END IF;
    INSERT INTO etapa5_resumen VALUES (v);
END
$$;

/* ----------------------------------------------------------------------------
   1. Funciones y trigger de la encuesta
   ---------------------------------------------------------------------------- */

DROP TRIGGER IF EXISTS trg_incidencias_calificacion ON incidencias;
DROP FUNCTION IF EXISTS tg_incidencias_calificacion();
DROP FUNCTION IF EXISTS sp_incidencias_calificar(INT, INT, INT);

/* ----------------------------------------------------------------------------
   2. Funciones que devolvían o guardaban la calificación
   (se borran antes que las columnas porque dependen de ellas)
   ---------------------------------------------------------------------------- */

DROP FUNCTION IF EXISTS sp_incidencias_listar();
CREATE FUNCTION sp_incidencias_listar()
RETURNS TABLE (idincidencia INT, numeroticket VARCHAR, fecha TIMESTAMP, empleado VARCHAR,
               idarea INT, nombrearea CITEXT, tipoincidencia VARCHAR, descripcion TEXT,
               idprioridad INT, nombreprioridad CITEXT, idestado INT, nombreestado CITEXT,
               idtecnicoasignado INT, tecnicoasignado VARCHAR, fechasolucion TIMESTAMP,
               observaciones TEXT, filaversion BYTEA,
               idtipoincidencia INT, idusuarioreporta INT,
               fechaasignacion TIMESTAMP, fechaprimerarespuesta TIMESTAMP)
LANGUAGE sql STABLE AS $$
    SELECT
        i.idincidencia, i.numeroticket, i.fecha, i.empleado,
        i.idarea, a.nombrearea, i.tipoincidencia, i.descripcion,
        i.idprioridad, p.nombre, i.idestado, e.nombre,
        i.idtecnicoasignado, (u.nombre || ' ' || u.apellido)::VARCHAR, i.fechasolucion,
        i.observaciones, int8send(i.filaversion),
        i.idtipoincidencia, i.idusuarioreporta,
        i.fechaasignacion, i.fechaprimerarespuesta
    FROM incidencias i
    INNER JOIN areas a       ON i.idarea = a.idarea
    INNER JOIN prioridades p ON i.idprioridad = p.idprioridad
    INNER JOIN estados e     ON i.idestado = e.idestado
    LEFT JOIN usuarios u     ON i.idtecnicoasignado = u.idusuario
    ORDER BY i.fecha DESC;
$$;

DROP FUNCTION IF EXISTS sp_lineabase_obtener();
CREATE FUNCTION sp_lineabase_obtener()
RETURNS TABLE (idlineabase INT, fecharegistro TIMESTAMP, nombreusuario VARCHAR, periodo VARCHAR,
               totalincidencias INT, tiempopromedioresolucionhoras NUMERIC, tiempoprimerarespuestahoras NUMERIC,
               porcentajeslacumplido NUMERIC, fuente VARCHAR, observaciones TEXT)
LANGUAGE sql STABLE AS $$
    SELECT l.idlineabase, l.fecharegistro, l.nombreusuario, l.periodo,
           l.totalincidencias, l.tiempopromedioresolucionhoras, l.tiempoprimerarespuestahoras,
           l.porcentajeslacumplido, l.fuente, l.observaciones
    FROM lineabase l
    ORDER BY l.fecharegistro DESC, l.idlineabase DESC
    LIMIT 1;
$$;

DROP FUNCTION IF EXISTS sp_lineabase_guardar(INT, VARCHAR, VARCHAR, INT, NUMERIC, NUMERIC, NUMERIC, NUMERIC, VARCHAR, TEXT);
DROP FUNCTION IF EXISTS sp_lineabase_guardar(INT, VARCHAR, VARCHAR, INT, NUMERIC, NUMERIC, NUMERIC, VARCHAR, TEXT);
CREATE FUNCTION sp_lineabase_guardar(
    p_idusuario                     INT,
    p_nombreusuario                 VARCHAR,
    p_periodo                       VARCHAR,
    p_totalincidencias              INT,
    p_tiempopromedioresolucionhoras NUMERIC,
    p_tiempoprimerarespuestahoras   NUMERIC,
    p_porcentajeslacumplido         NUMERIC,
    p_fuente                        VARCHAR,
    p_observaciones                 TEXT)
RETURNS INT LANGUAGE sql AS $$
    INSERT INTO lineabase (idusuario, nombreusuario, periodo, totalincidencias, tiempopromedioresolucionhoras,
                           tiempoprimerarespuestahoras, porcentajeslacumplido, fuente, observaciones)
    VALUES (p_idusuario, p_nombreusuario, p_periodo, p_totalincidencias, p_tiempopromedioresolucionhoras,
            p_tiempoprimerarespuestahoras, p_porcentajeslacumplido, p_fuente, p_observaciones)
    RETURNING idlineabase;
$$;

/* ----------------------------------------------------------------------------
   3. Columnas
   ---------------------------------------------------------------------------- */

ALTER TABLE incidencias DROP CONSTRAINT IF EXISTS ck_incidencias_calificacion;
ALTER TABLE incidencias DROP COLUMN IF EXISTS calificacion;
ALTER TABLE incidencias DROP COLUMN IF EXISTS fechacalificacion;
ALTER TABLE lineabase   DROP COLUMN IF EXISTS satisfaccionpromedio;

/* ----------------------------------------------------------------------------
   4. Permisos de las funciones que se volvieron a crear (igual que en las etapas anteriores)
   ---------------------------------------------------------------------------- */

DO $$
DECLARE
    f RECORD;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'appb_escritorio') THEN
        FOR f IN
            SELECT p.oid::regprocedure AS firma
            FROM pg_proc p
            JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.proname LIKE 'sp\_%'
        LOOP
            EXECUTE format('ALTER FUNCTION %s SECURITY DEFINER SET search_path = public, pg_temp', f.firma);
            EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC', f.firma);
            EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO appb_escritorio', f.firma);
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'appb_app') THEN
                EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO appb_app', f.firma);
            END IF;
        END LOOP;
        RAISE NOTICE 'Permisos de appb_escritorio aplicados a las funciones nuevas.';
    END IF;
END
$$;

SELECT 'Etapa 5 aplicada: encuesta de satisfacción eliminada' AS resultado,
       calificaciones_borradas
FROM etapa5_resumen;

COMMIT;
