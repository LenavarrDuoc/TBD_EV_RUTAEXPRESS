SET SERVEROUTPUT ON;

/*
ANÁLISIS OPERACIONAL:
*/
DECLARE

    /*Periodo del análisis*/
    v_periodo_inicio DATE := DATE '2024-01-01';
    v_periodo_fin    DATE := DATE '2026-12-31';

    /*Record RUTA*/
    TYPE r_ruta IS RECORD
    (
        id_ruta        RUTA.id_ruta%TYPE,
        fecha_ruta     RUTA.fecha_ruta%TYPE,
        id_repartidor  RUTA.id_repartidor%TYPE,
        id_vehiculo    RUTA.id_vehiculo%TYPE
    );

    v_ruta r_ruta;

    /*Record PEDIDO*/
    TYPE r_pedido IS RECORD
    (
        id_pedido           PEDIDO.id_pedido%TYPE,
        estado              ESTADO_PEDIDO.estado%TYPE,
        fecha_comprometida  PEDIDO.fecha_comprometida%TYPE,
        fecha_entrega       PEDIDO.fecha_entrega%TYPE
    );

    v_pedido r_pedido;

    /*Rutas del período*/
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
    v_cantidad_pedidos  NUMBER;
    v_entregados        NUMBER;
    v_fallidos          NUMBER;
    v_cancelados        NUMBER;
    v_atrasados         NUMBER;
    v_pendientes        NUMBER;

    v_porcentaje_exito   NUMBER;
    v_carga_operacional  VARCHAR2(20);

BEGIN

    /*Limpiar tabla de almacenamiento aislada*/
    EXECUTE IMMEDIATE 'TRUNCATE TABLE ANA_B1_OPERACIONAL';

    /*Rutas dentro del período establecido*/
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

        /*Pedidos de la ruta actual*/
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
DECLARE

    /*Periodo del análisis*/
    v_periodo_inicio DATE := DATE '2024-01-01';
    v_periodo_fin    DATE := DATE '2026-12-31';


    /*VARRAY de productos*/
    TYPE varray_productos IS
        VARRAY(1000) OF NUMBER;

    v_productos  varray_productos := varray_productos();

    TYPE varray_cantidades IS
        VARRAY(1000) OF NUMBER;

    v_cantidades varray_cantidades := varray_cantidades();


    /*Record CLIENTE*/
    TYPE r_cliente IS RECORD
    (
        id_cliente CLIENTE.id_cliente%TYPE
    );

    v_cliente r_cliente;


    /*Record DETALLE_PEDIDO*/
    TYPE r_detalle_pedido IS RECORD
    (
        id_producto PRODUCTO.id_producto%TYPE,
        cantidad    DETALLE_PEDIDO.cantidad%TYPE
    );

    v_detalle r_detalle_pedido;

    /*Clientes que realizaron pedidos durante el período*/
    CURSOR c_clientes (p_inicio DATE, p_fin DATE) IS
    SELECT DISTINCT
        c.id_cliente
    FROM CLIENTE c
    JOIN PEDIDO p
        ON p.id_cliente = c.id_cliente
    WHERE p.fecha_recepcion
            BETWEEN p_inicio AND p_fin
    ORDER BY c.id_cliente;


    /*Pedidos X Cliente*/
    CURSOR c_pedidos(p_id_cliente NUMBER) IS
    SELECT
        id_pedido
    FROM PEDIDO
    WHERE id_cliente = p_id_cliente
    AND fecha_recepcion
        BETWEEN v_periodo_inicio
            AND v_periodo_fin
    ORDER BY id_pedido;


    /*Detalle X Pedido*/
    CURSOR c_detalles(p_id_pedido NUMBER) IS
    SELECT
        id_producto,
        cantidad
    FROM DETALLE_PEDIDO
    WHERE id_pedido = p_id_pedido;


    /*Acumuladores*/
    v_cantidad_pedidos     NUMBER;
    v_unidades_totales     NUMBER;
    v_productos_distintos  NUMBER;

    v_indice      NUMBER;
    v_encontrado  BOOLEAN;

    v_producto_mas_frecuente  NUMBER;
    v_mayor_cantidad          NUMBER;


BEGIN

    /*Limpiar tabla de almacenamiento aislada*/
    EXECUTE IMMEDIATE 'TRUNCATE TABLE ANA_B2_CLIENTE_PRODUCTO';

     /*Comenzar recorrido por los clientes dentro del período establecido*/
    OPEN c_clientes(v_periodo_inicio, v_periodo_fin);
    LOOP

        FETCH c_clientes INTO v_cliente;
        EXIT WHEN c_clientes%NOTFOUND;

        /*Reiniciar acumuladores para el cliente actual*/
        v_productos := varray_productos();

        v_cantidades := varray_cantidades();

        v_cantidad_pedidos    := 0;
        v_unidades_totales    := 0;
        v_productos_distintos := 0;

        /*Comenzar recorrido por los pedidos del cliente actual*/
        FOR r_pedido IN c_pedidos(v_cliente.id_cliente)
        LOOP

            v_cantidad_pedidos := v_cantidad_pedidos + 1;

            /*Comenzar recorrido por los detalles del pedido*/
            FOR r_detalle IN c_detalles(r_pedido.id_pedido)
            LOOP

                v_unidades_totales := v_unidades_totales + r_detalle.cantidad;

                v_encontrado := FALSE;

                /*Buscar producto dentro del VARRAY*/
                IF v_productos.COUNT > 0 THEN

                    FOR i IN 1 .. v_productos.COUNT
                    LOOP

                        IF v_productos(i) = r_detalle.id_producto THEN

                            v_cantidades(i) := v_cantidades(i) + r_detalle.cantidad;

                            v_encontrado := TRUE;

                            EXIT;

                        END IF;

                    END LOOP;

                END IF;

                /*Producto nuevo*/
                IF NOT v_encontrado THEN

                    v_productos.EXTEND;
                    v_cantidades.EXTEND;

                    v_productos(v_productos.COUNT) := r_detalle.id_producto;

                    v_cantidades(v_cantidades.COUNT) := r_detalle.cantidad;

                    v_productos_distintos := v_productos_distintos + 1;

                END IF;

            END LOOP;

        END LOOP;

        /*Determinar producto más frecuente*/
        v_producto_mas_frecuente := NULL;
        v_mayor_cantidad := 0;

        IF v_productos.COUNT > 0 THEN

            FOR i IN 1 .. v_productos.COUNT
            LOOP

                IF v_cantidades(i) > v_mayor_cantidad THEN

                    v_mayor_cantidad := v_cantidades(i);

                    v_producto_mas_frecuente := v_productos(i);

                END IF;

            END LOOP;

        END IF;

        /*Guardar solo la información procesada*/
        INSERT INTO ANA_B2_CLIENTE_PRODUCTO
        (
            fecha_analisis,
            periodo_inicio,
            periodo_fin,

            id_cliente,

            cantidad_pedidos,
            cantidad_productos_distintos,
            unidades_totales,

            producto_mas_frecuente
        )
        VALUES
        (
            SYSDATE,
            v_periodo_inicio,
            v_periodo_fin,

            v_cliente.id_cliente,

            v_cantidad_pedidos,
            v_productos_distintos,
            v_unidades_totales,

            v_producto_mas_frecuente
        );

    END LOOP;
    CLOSE c_clientes;
    /*Información procesada de los clientes capturada*/

    COMMIT;

EXCEPTION

    WHEN OTHERS THEN

        IF c_clientes%ISOPEN THEN
            CLOSE c_clientes;
        END IF;

        ROLLBACK;

        DBMS_OUTPUT.PUT_LINE('ERROR BLOQUE 2: '||SQLCODE||' - '||SQLERRM);

END;
/





/*
ANÁLISIS RETRASO_ANOMALIA:
Retrasos, fechas, estados e inconsistencias.
*/





/*
ANÁLISIS VALIDACIÓN_RUTA:
Validación de repartidor, vehículo y operación.
*/
DECLARE

    /*Periodo del análisis*/
    v_periodo_inicio DATE := DATE '2024-01-01';
    v_periodo_fin    DATE := DATE '2026-12-31';


    /*Record RUTA*/
    TYPE r_ruta IS RECORD
    (
        id_ruta       RUTA.id_ruta%TYPE,
        id_repartidor RUTA.id_repartidor%TYPE,
        id_vehiculo   RUTA.id_vehiculo%TYPE
    );

    v_ruta r_ruta;


    /*Rutas del período*/
    CURSOR c_rutas(p_inicio DATE, p_fin DATE) IS
    SELECT
        id_ruta,
        id_repartidor,
        id_vehiculo
    FROM RUTA
    WHERE fecha_ruta BETWEEN p_inicio AND p_fin
    ORDER BY id_ruta;


    /*Variables*/
    v_estado_repartidor ESTADO_REPARTIDOR.estado%TYPE;
    v_estado_vehiculo   ESTADO_VEHICULO.estado%TYPE;

    v_repartidor_habilitado CHAR(2);
    v_vehiculo_disponible   CHAR(2);
    v_ruta_valida           CHAR(2);

    v_cantidad_pedidos NUMBER;

    v_inconsistencia VARCHAR2(150);
    v_observacion    VARCHAR2(500);


BEGIN

    /*Limpiar tabla de almacenamiento aislada*/
    EXECUTE IMMEDIATE 'TRUNCATE TABLE ANA_B4_VALIDACION_RUTA';


    /*Rutas dentro del período establecido*/
    OPEN c_rutas(v_periodo_inicio, v_periodo_fin);
    LOOP

        FETCH c_rutas INTO v_ruta;
        EXIT WHEN c_rutas%NOTFOUND;


        /*Reiniciar variables para la ruta actual*/
        v_inconsistencia := NULL;
        v_observacion    := NULL;

        v_ruta_valida := 'SI';


        /*Obtener estado del repartidor*/
        SELECT er.estado
        INTO v_estado_repartidor
        FROM REPARTIDOR r
        JOIN ESTADO_REPARTIDOR er
            ON er.id_estado = r.id_estado
        WHERE r.id_repartidor = v_ruta.id_repartidor;


        /*Validar estado del repartidor*/
        IF v_estado_repartidor
           IN ('Disponible', 'En ruta')
        THEN

            v_repartidor_habilitado := 'SI';

        ELSE

            v_repartidor_habilitado := 'NO';
            v_ruta_valida := 'NO';

            v_inconsistencia := 'REPARTIDOR NO HABILITADO';

            v_observacion := 'El repartidor posee estado: '||v_estado_repartidor;

        END IF;


        /*Obtener estado del vehículo*/
        SELECT ev.estado
        INTO v_estado_vehiculo
        FROM VEHICULO v
        JOIN ESTADO_VEHICULO ev
            ON ev.id_estado = v.id_estado
        WHERE v.id_vehiculo = v_ruta.id_vehiculo;


        /*Validar disponibilidad del vehículo*/
        IF UPPER(v_estado_vehiculo)
           LIKE '%DISPONIBLE%'
        THEN

            v_vehiculo_disponible := 'SI';

        ELSE

            v_vehiculo_disponible := 'NO';
            v_ruta_valida := 'NO';

            IF v_inconsistencia IS NULL THEN

                v_inconsistencia := 'VEHÍCULO NO DISPONIBLE';

                v_observacion := 'El vehículo posee estado: '||v_estado_vehiculo;

            ELSE

                v_inconsistencia := 'REPARTIDOR Y VEHÍCULO NO VÁLIDOS';

                v_observacion := 'El repartidor y el vehículo presentan estados incompatibles con la operación.';

            END IF;

        END IF;


        /*Contar pedidos asociados a la ruta*/
        SELECT COUNT(*)
        INTO v_cantidad_pedidos
        FROM PEDIDO
        WHERE id_ruta = v_ruta.id_ruta;


        /*Validar existencia de pedidos*/
        IF v_cantidad_pedidos = 0 THEN

            v_ruta_valida := 'NO';

            IF v_inconsistencia IS NULL THEN

                v_inconsistencia := 'RUTA SIN PEDIDOS';

                v_observacion := 'La ruta no posee pedidos asociados.';

            ELSE

                v_inconsistencia := v_inconsistencia||'; RUTA SIN PEDIDOS';

            END IF;

        END IF;


        /*Guardar información procesada*/
        INSERT INTO ANA_B4_VALIDACION_RUTA
        (
            fecha_analisis,
            periodo_inicio,
            periodo_fin,

            id_ruta,

            repartidor_habilitado,
            vehiculo_disponible,

            cantidad_pedidos,

            ruta_valida,

            tipo_inconsistencia,
            observacion
        )
        VALUES
        (
            SYSDATE,
            v_periodo_inicio,
            v_periodo_fin,

            v_ruta.id_ruta,

            v_repartidor_habilitado,
            v_vehiculo_disponible,

            v_cantidad_pedidos,

            v_ruta_valida,

            v_inconsistencia,
            v_observacion
        );

    END LOOP;

    CLOSE c_rutas;
    /*Información procesada de las rutas capturada*/

    COMMIT;


EXCEPTION

    WHEN OTHERS THEN

        IF c_rutas%ISOPEN THEN
            CLOSE c_rutas;
        END IF;

        ROLLBACK;

        DBMS_OUTPUT.PUT_LINE(
            'ERROR BLOQUE 4: '
            || SQLCODE
            || ' - '
            || SQLERRM
        );

END;
/