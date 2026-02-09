VARIABLE v_periodo NUMBER;
EXEC :v_periodo := EXTRACT(YEAR FROM SYSDATE) - 1;



DECLARE
    ----------------------------------------------------------------
    -- VARRAY con tipos de transacción
    ----------------------------------------------------------------
    TYPE t_varray_tipos IS VARRAY(2) OF VARCHAR2(40);

    v_tipos_transaccion t_varray_tipos :=
        t_varray_tipos(
            'Avance en Efectivo',
            'Súper Avance en Efectivo'
        );

    ----------------------------------------------------------------
    -- Registro PL/SQL
    ----------------------------------------------------------------
    TYPE r_detalle IS RECORD (
        numrun               cliente.numrun%TYPE,
        dvrun                cliente.dvrun%TYPE,
        nro_tarjeta          tarjeta_cliente.nro_tarjeta%TYPE,
        nro_transaccion      transaccion_tarjeta_cliente.nro_transaccion%TYPE,
        fecha_transaccion    DATE,
        tipo_transaccion     VARCHAR2(40),
        monto_total          NUMBER
    );

    v_reg_detalle r_detalle;

    ----------------------------------------------------------------
    -- Cursor explícito DETALLE
    ----------------------------------------------------------------
    CURSOR c_detalle IS
        SELECT  c.numrun,
                c.dvrun,
                tc.nro_tarjeta,
                ttc.nro_transaccion,
                ttc.fecha_transaccion,
                ttt.nombre_tptran_tarjeta,
                ttc.monto_total_transaccion
        FROM cliente c
        JOIN tarjeta_cliente tc
            ON c.numrun = tc.numrun
        JOIN transaccion_tarjeta_cliente ttc
            ON tc.nro_tarjeta = ttc.nro_tarjeta
        JOIN tipo_transaccion_tarjeta ttt
            ON ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta
        WHERE ttt.nombre_tptran_tarjeta IN (
        'Avance en Efectivo',
        'Súper Avance en Efectivo'
)
        AND EXTRACT(YEAR FROM ttc.fecha_transaccion) = :v_periodo
        ORDER BY ttc.fecha_transaccion, c.numrun;

    ----------------------------------------------------------------
    -- Cursor explícito RESUMEN (con parámetro)
    ----------------------------------------------------------------
    CURSOR c_resumen (p_mes VARCHAR2, p_tipo VARCHAR2) IS
        SELECT SUM(ttc.monto_total_transaccion)
        FROM transaccion_tarjeta_cliente ttc
        JOIN tipo_transaccion_tarjeta ttt
            ON ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta
        WHERE TO_CHAR(ttc.fecha_transaccion,'MMYYYY') = p_mes
        AND ttt.nombre_tptran_tarjeta = p_tipo;

    ----------------------------------------------------------------
    -- Variables de control
    ----------------------------------------------------------------
    v_aporte            NUMBER;
    v_porcentaje        NUMBER;
    v_total_registros   NUMBER := 0;
    v_procesados        NUMBER := 0;

    ----------------------------------------------------------------
    -- Excepción definida por usuario
    ----------------------------------------------------------------
    e_inconsistencia_proceso EXCEPTION;

BEGIN

    ----------------------------------------------------------------
    -- TRUNCAR tablas destino
    ----------------------------------------------------------------
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';

    ----------------------------------------------------------------
    -- PROCESO DETALLE
    ----------------------------------------------------------------
    OPEN c_detalle;
    LOOP
        FETCH c_detalle INTO v_reg_detalle;
        EXIT WHEN c_detalle%NOTFOUND;

        v_total_registros := v_total_registros + 1;

        ----------------------------------------------------------------
        -- Obtener porcentaje según tramo
        ----------------------------------------------------------------
        SELECT porc_aporte_sbif
        INTO v_porcentaje
        FROM tramo_aporte_sbif
        WHERE v_reg_detalle.monto_total BETWEEN
              tramo_inf_av_sav AND tramo_sup_av_sav;

        ----------------------------------------------------------------
        -- Calcular aporte (REDONDEADO)
        ----------------------------------------------------------------
        v_aporte :=
            ROUND(v_reg_detalle.monto_total * v_porcentaje / 100);

        ----------------------------------------------------------------
        -- Insertar detalle
        ----------------------------------------------------------------
        INSERT INTO detalle_aporte_sbif
        VALUES (
            v_reg_detalle.numrun,
            v_reg_detalle.dvrun,
            v_reg_detalle.nro_tarjeta,
            v_reg_detalle.nro_transaccion,
            v_reg_detalle.fecha_transaccion,
            v_reg_detalle.tipo_transaccion,
            v_reg_detalle.monto_total,
            v_aporte
        );

        v_procesados := v_procesados + 1;

    END LOOP;
    CLOSE c_detalle;

    ----------------------------------------------------------------
    -- Validar iteraciones
    ----------------------------------------------------------------
    IF v_total_registros <> v_procesados THEN
        RAISE e_inconsistencia_proceso;
    END IF;

    ----------------------------------------------------------------
    -- PROCESO RESUMEN
    ----------------------------------------------------------------
    FOR i IN 1 .. v_tipos_transaccion.COUNT LOOP

        FOR m IN (
            SELECT DISTINCT TO_CHAR(fecha_transaccion,'MMYYYY') mes
            FROM transaccion_tarjeta_cliente
            WHERE EXTRACT(YEAR FROM fecha_transaccion) = :v_periodo
            ORDER BY mes
        ) LOOP

            DECLARE
                v_monto_total   NUMBER;
                v_aporte_total  NUMBER;
                v_porcentaje2   NUMBER;
            BEGIN

                OPEN c_resumen(m.mes, v_tipos_transaccion(i));
                FETCH c_resumen INTO v_monto_total;
                CLOSE c_resumen;

                IF v_monto_total IS NOT NULL THEN

                    ----------------------------------------------------
                    -- Obtener porcentaje SBIF
                    ----------------------------------------------------
                    SELECT porc_aporte_sbif
                    INTO v_porcentaje2
                    FROM tramo_aporte_sbif
                    WHERE v_monto_total BETWEEN
                          tramo_inf_av_sav AND tramo_sup_av_sav;

                    ----------------------------------------------------
                    -- Calcular aporte
                    ----------------------------------------------------
                    v_aporte_total :=
                        ROUND(v_monto_total * v_porcentaje2 / 100);

                    INSERT INTO resumen_aporte_sbif
                    VALUES (
                        m.mes,
                        v_tipos_transaccion(i),
                        v_monto_total,
                        v_aporte_total
                    );

                END IF;

            END;

        END LOOP;

    END LOOP;

    ----------------------------------------------------------------
    -- Confirmar transacción
    ----------------------------------------------------------------
    COMMIT;

EXCEPTION

    ----------------------------------------------------------------
    -- Excepción predefinida
    ----------------------------------------------------------------
    WHEN NO_DATA_FOUND THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('No se encontró tramo SBIF para algún monto.');

    ----------------------------------------------------------------
    -- Excepción no predefinida
    ----------------------------------------------------------------
    WHEN TOO_MANY_ROWS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error: tramo SBIF duplicado.');

    ----------------------------------------------------------------
    -- Excepción definida por usuario
    ----------------------------------------------------------------
    WHEN e_inconsistencia_proceso THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error: inconsistencia en conteo de registros.');

    ----------------------------------------------------------------
    -- Otros errores
    ----------------------------------------------------------------
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error inesperado: ' || SQLERRM);

END;
/


-- 1. Cantidad de registros generados por el proceso

SELECT COUNT(*) AS total_detalle
FROM DETALLE_APORTE_SBIF;

SELECT COUNT(*) AS total_resumen
FROM RESUMEN_APORTE_SBIF;

-- Validación de que TODOS los avances del año parametrizado
-- fueron procesado

SELECT COUNT(*) AS total_avances_origen
FROM transaccion_tarjeta_cliente ttc
JOIN tipo_transaccion_tarjeta ttt
  ON ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta
WHERE EXTRACT(YEAR FROM ttc.fecha_transaccion) = 2025
AND ttt.nombre_tptran_tarjeta IN
('Avance en Efectivo','Súper Avance en Efectivo');

SELECT COUNT(*) AS total_avances_procesados
FROM DETALLE_APORTE_SBIF;



-- Validación CONTABLE:
--La suma de montos reales debe coincidir con la suma procesada

SELECT
    (
        SELECT SUM(ttc.monto_total_transaccion)
        FROM transaccion_tarjeta_cliente ttc
        JOIN tipo_transaccion_tarjeta ttt
          ON ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM ttc.fecha_transaccion) = 2025
        AND ttt.nombre_tptran_tarjeta IN
        ('Avance en Efectivo','Súper Avance en Efectivo')
    ) AS monto_real,
    (
        SELECT SUM(monto_transaccion)
        FROM DETALLE_APORTE_SBIF
    ) AS monto_procesado
FROM dual;


-- Validación de integridad:
--Verifica que no existan transacciones duplicadas

SELECT nro_tarjeta, nro_transaccion, COUNT(*) AS duplicados
FROM DETALLE_APORTE_SBIF
GROUP BY nro_tarjeta, nro_transaccion
HAVING COUNT(*) > 1;


-- Validación de consistencia por transacción:
-- Monto origen vs monto procesado (auditoría fina)

SELECT
    ttc.nro_tarjeta,
    ttc.nro_transaccion,
    ttc.monto_total_transaccion AS monto_origen,
    das.monto_transaccion       AS monto_procesado
FROM transaccion_tarjeta_cliente ttc
JOIN tipo_transaccion_tarjeta ttt
  ON ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta
JOIN detalle_aporte_sbif das
  ON das.nro_tarjeta = ttc.nro_tarjeta
 AND das.nro_transaccion = ttc.nro_transaccion
WHERE EXTRACT(YEAR FROM ttc.fecha_transaccion) = 2025
AND ttt.nombre_tptran_tarjeta IN
('Avance en Efectivo','Súper Avance en Efectivo')
ORDER BY ttc.fecha_transaccion;
