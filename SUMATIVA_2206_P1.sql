DECLARE
    /* ======================================================
       VARIABLES GENERALES
       ====================================================== */
    v_fecha_proceso DATE := SYSDATE;
    v_anno_proceso  NUMBER(4);
    v_total_emp     NUMBER;
    v_contador      NUMBER := 0;

    /* ======================================================
       VARIABLES %TYPE
       ====================================================== */
    v_id_emp        EMPLEADO.ID_EMP%TYPE;
    v_numrun        EMPLEADO.NUMRUN_EMP%TYPE;
    v_dvrun         EMPLEADO.DVRUN_EMP%TYPE;
    v_pnombre       EMPLEADO.PNOMBRE_EMP%TYPE;
    v_apaterno      EMPLEADO.APPATERNO_EMP%TYPE;
    v_sueldo        EMPLEADO.SUELDO_BASE%TYPE;
    v_fec_nac       EMPLEADO.FECHA_NAC%TYPE;
    v_fec_contrato  EMPLEADO.FECHA_CONTRATO%TYPE;
    v_estado_civil  ESTADO_CIVIL.NOMBRE_ESTADO_CIVIL%TYPE;
    v_comuna        COMUNA.NOMBRE_COMUNA%TYPE;

    /* ======================================================
       VARIABLES DE PROCESO
       ====================================================== */
    v_usuario       VARCHAR2(50);
    v_clave         VARCHAR2(50);
    v_anios         NUMBER;
    v_letras_ap     VARCHAR2(2);

BEGIN
    /* ======================================================
       SQL DINÁMICO: LIMPIEZA DE TABLAS
       ====================================================== */
    EXECUTE IMMEDIATE 'TRUNCATE TABLE USUARIO_CLAVE';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE PROY_MOVILIZACION';

    v_anno_proceso := EXTRACT(YEAR FROM v_fecha_proceso);

    /* ======================================================
       TOTAL EMPLEADOS
       ====================================================== */
    SELECT COUNT(*)
    INTO v_total_emp
    FROM EMPLEADO;

    /* ======================================================
       ITERACIÓN DE EMPLEADOS
       ====================================================== */
    FOR emp IN (
        SELECT e.ID_EMP,
               e.NUMRUN_EMP,
               e.DVRUN_EMP,
               e.PNOMBRE_EMP,
               e.APPATERNO_EMP,
               e.SUELDO_BASE,
               e.FECHA_NAC,
               e.FECHA_CONTRATO,
               ec.NOMBRE_ESTADO_CIVIL,
               c.NOMBRE_COMUNA
        FROM EMPLEADO e
        JOIN ESTADO_CIVIL ec
          ON e.ID_ESTADO_CIVIL = ec.ID_ESTADO_CIVIL
        JOIN COMUNA c
          ON e.ID_COMUNA = c.ID_COMUNA
        ORDER BY e.ID_EMP
    ) LOOP

        /* =======================
           ASIGNACIONES
           ======================= */
        v_id_emp       := emp.ID_EMP;
        v_numrun       := emp.NUMRUN_EMP;
        v_dvrun        := emp.DVRUN_EMP;
        v_pnombre      := emp.PNOMBRE_EMP;
        v_apaterno     := emp.APPATERNO_EMP;
        v_sueldo       := emp.SUELDO_BASE;
        v_fec_nac      := emp.FECHA_NAC;
        v_fec_contrato := emp.FECHA_CONTRATO;
        v_estado_civil := emp.NOMBRE_ESTADO_CIVIL;
        v_comuna       := emp.NOMBRE_COMUNA;

        /* =======================
           AÑOS TRABAJADOS
           ======================= */
        v_anios :=
            TRUNC(MONTHS_BETWEEN(v_fecha_proceso, v_fec_contrato) / 12);

        /* =======================
           USUARIO
           ======================= */
        v_usuario :=
              LOWER(SUBSTR(v_estado_civil,1,1))
           || LOWER(SUBSTR(v_pnombre,1,3))
           || LENGTH(v_pnombre)
           || '*'
           || MOD(v_sueldo,10)
           || v_dvrun
           || v_anios;

        IF v_anios < 10 THEN
            v_usuario := v_usuario || 'X';
        END IF;

        /* =======================
           LETRAS APELLIDO
           ======================= */
        IF v_estado_civil IN ('CASADO','ACUERDO UNION CIVIL') THEN
            v_letras_ap := LOWER(SUBSTR(v_apaterno,1,2));
        ELSIF v_estado_civil IN ('SOLTERO','DIVORCIADO') THEN
            v_letras_ap :=
                LOWER(SUBSTR(v_apaterno,1,1) || SUBSTR(v_apaterno,-1));
        ELSIF v_estado_civil = 'VIUDO' THEN
            v_letras_ap := LOWER(SUBSTR(v_apaterno,-3,2));
        ELSE
            v_letras_ap := LOWER(SUBSTR(v_apaterno,-2));
        END IF;

        /* =======================
           CLAVE
           ======================= */
        v_clave :=
              SUBSTR(TO_CHAR(v_numrun),3,1)
           || (EXTRACT(YEAR FROM v_fec_nac) + 2)
           || (MOD(v_sueldo,1000) - 1)
           || v_letras_ap
           || v_id_emp
           || TO_CHAR(v_fecha_proceso,'MMYYYY');

        /* =======================
           INSERT USUARIO_CLAVE
           ======================= */
        INSERT INTO USUARIO_CLAVE
        VALUES (
            v_id_emp,
            v_numrun,
            v_dvrun,
            v_pnombre || ' ' || v_apaterno,
            v_usuario,
            v_clave
        );

        /* =======================
           INSERT PROY_MOVILIZACION (CUMPLIMIENTO f)
           ======================= */
        INSERT INTO PROY_MOVILIZACION
        VALUES (
            v_anno_proceso,
            v_id_emp,
            v_numrun,
            v_dvrun,
            v_pnombre || ' ' || v_apaterno,
            v_comuna,
            v_sueldo,
            0,  -- PORC_MOVIL_NORMAL
            0,  -- VALOR_MOVIL_NORMAL
            0,  -- VALOR_MOVIL_EXTRA
            0   -- VALOR_TOTAL_MOVIL
        );

        v_contador := v_contador + 1;

    END LOOP;

    /* ======================================================
       CONTROL TRANSACCIONAL
       ====================================================== */
    IF v_contador = v_total_emp THEN
        COMMIT;
    ELSE
        ROLLBACK;
    END IF;

END;
/


SELECT * FROM USUARIO_CLAVE ORDER BY ID_EMP;
