SET SERVEROUTPUT ON;

/*
ANÁLISIS OPERACIONAL:
*/
DECLARE

    /*Periodo del análisis*/
    v_periodo_inicio DATE := DATE '2024-01-01';
    v_periodo_fin    DATE := DATE '2026-12-31';

    TYPE r_ruta IS RECORD
    (
        id_ruta        RUTA.id_ruta%TYPE,
        fecha_ruta     RUTA.fecha_ruta%TYPE,
        id_repartidor  RUTA.id_repartidor%TYPE,
        id_vehiculo    RUTA.id_vehiculo%TYPE
    );

    v_ruta r_ruta;

    TYPE r_pedido IS RECORD
    (
        id_pedido          PEDIDO.id_pedido%TYPE,
        estado              ESTADO_PEDIDO.estado%TYPE,
        fecha_comprometida  PEDIDO.fecha_comprometida%TYPE,
        fecha_entrega       PEDIDO.fecha_entrega%TYPE
    );

    v_pedido r_pedido;

    /*Rutas del periodo*/
    CURSOR c_rutas(p_inicio DATE, p_fin DATE) IS
    SELECT
        id_ruta,
        fecha_ruta,
        id_repartidor,
        id_vehiculo
    FROM RUTA
    WHERE fecha_ruta BETWEEN p_inicio AND p_fin
    ORDER BY fecha_ruta, id_ruta;


    /*Pedido x Ruta*/
    CURSOR c_pedidos(p_id_ruta NUMBER) IS
    SELECT
        p.id_pedido,
        ep.estado,
        p.fecha_comprometida,
        p.fecha_entrega
    FROM PEDIDO p
    JOIN ESTADO_PEDIDO ep
        ON ep.id_estado = p.id_estado
    WHERE p.id_ruta = p_id_ruta
    ORDER BY p.id_pedido;


    /*Acumuladores*/
    v_cantidad_pedidos    NUMBER;
    v_entregados          NUMBER;
    v_fallidos            NUMBER;
    v_cancelados          NUMBER;
    v_atrasados           NUMBER;
    v_pendientes          NUMBER;

    v_porcentaje_exito    NUMBER;
    v_carga_operacional   VARCHAR2(20);

BEGIN

    EXECUTE IMMEDIATE 'TRUNCATE TABLE ANA_B1_OPERACIONAL';

    /*Comenzar recorrido por las rutas*/
    OPEN c_rutas(v_periodo_inicio, v_periodo_fin);
    LOOP

        FETCH c_rutas INTO v_ruta;
        EXIT WHEN c_rutas%NOTFOUND;

        /*Reiniciar acumuladores para la ruta actual*/
        v_cantidad_pedidos := 0;
        v_entregados       := 0;
        v_fallidos         := 0;
        v_cancelados       := 0;
        v_atrasados        := 0;
        v_pendientes       := 0;

        /*Comenzar recorrido por los pedidos de la ruta actual*/
        OPEN c_pedidos(v_ruta.id_ruta);
        LOOP

            FETCH c_pedidos INTO v_pedido;
            EXIT WHEN c_pedidos%NOTFOUND;

            v_cantidad_pedidos := v_cantidad_pedidos + 1;

            /*Clasificación del estado del pedido*/
            CASE v_pedido.estado

                WHEN 'Entregado' THEN
                    v_entregados := v_entregados + 1;

                WHEN 'Entrega fallida' THEN
                    v_fallidos := v_fallidos + 1;

                WHEN 'Cancelado' THEN
                    v_cancelados := v_cancelados + 1;

                WHEN 'Rechazado' THEN
                    v_fallidos := v_fallidos + 1;

                ELSE
                    v_pendientes := v_pendientes + 1;

            END CASE;


            /*Detectar atraso*/
            IF v_pedido.fecha_entrega IS NOT NULL THEN

                IF TRUNC(v_pedido.fecha_entrega) > TRUNC(v_pedido.fecha_comprometida)
                THEN
                    v_atrasados := v_atrasados + 1;
                END IF;

            ELSE

                IF TRUNC(SYSDATE) > TRUNC(v_pedido.fecha_comprometida)
                THEN
                    v_atrasados := v_atrasados + 1;
                END IF;

            END IF;

        END LOOP;
        CLOSE c_pedidos;
        /*Información procesada de los pedidos de la ruta actual capturada*/

        /*Calcular porcentaje de éxito*/
        IF v_cantidad_pedidos > 0 THEN

            v_porcentaje_exito := ROUND((v_entregados / v_cantidad_pedidos) * 100, 2);

        ELSE

            v_porcentaje_exito := 0;

        END IF;


        /*Clasificar carga operacional*/
        IF v_cantidad_pedidos <= 5 THEN

            v_carga_operacional := 'BAJA';

        ELSIF v_cantidad_pedidos <= 10 THEN

            v_carga_operacional := 'MEDIA';

        ELSE

            v_carga_operacional := 'ALTA';

        END IF;


        /*Guardar solo la información procesada*/
        INSERT INTO ANA_B1_OPERACIONAL
        (
            fecha_analisis,
            periodo_inicio,
            periodo_fin,
            id_ruta,

            cantidad_pedidos,
            pedidos_entregados,
            pedidos_fallidos,
            pedidos_cancelados,

            pedidos_atrasados,
            pedidos_pendientes,

            porcentaje_exito,
            carga_operacional
        )
        VALUES
        (
            SYSDATE,
            v_periodo_inicio,
            v_periodo_fin,
            v_ruta.id_ruta,

            v_cantidad_pedidos,
            v_entregados,
            v_fallidos,
            v_cancelados,

            v_atrasados,
            v_pendientes,

            v_porcentaje_exito,
            v_carga_operacional
        );

    END LOOP;
    CLOSE c_rutas;
    /*Información procesada de las rutas capturada*/

    COMMIT;

EXCEPTION

    WHEN OTHERS THEN

        IF c_pedidos%ISOPEN THEN
            CLOSE c_pedidos;
        END IF;

        IF c_rutas%ISOPEN THEN
            CLOSE c_rutas;
        END IF;

        ROLLBACK;

        DBMS_OUTPUT.PUT_LINE(
            'ERROR BLOQUE 1: '
            || SQLCODE
            || ' - '
            || SQLERRM
        );

END;
/





/*
ANÁLISIS CLIENTE_PRODUCTO:
Clientes, pedidos y productos.
*/

/*
ANÁLISIS RETRASO_ANOMALIA:
Retrasos, fechas, estados e inconsistencias.
*/

/*
ANÁLISIS VALIDACIÓN_RUTA:
Validación de repartidor, vehículo y operación.
*/