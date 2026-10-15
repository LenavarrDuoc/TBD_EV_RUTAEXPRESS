CREATE OR REPLACE PACKAGE PKG_ANALISIS AS
    PROCEDURE SP_ANALISIS_OPERACIONAL(
        P_PERIODO_INICIO IN DATE,
        P_PERIODO_FIN    IN DATE DEFAULT NULL
    );

    PROCEDURE SP_ANALISIS_CLIENTE_PRODUCTO(
        P_PERIODO_INICIO IN DATE,
        P_PERIODO_FIN    IN DATE DEFAULT NULL
    );

    PROCEDURE SP_ANALISIS_RETRASO_ANOMALIA(
        P_PERIODO_INICIO IN DATE,
        P_PERIODO_FIN    IN DATE DEFAULT NULL
    );

    PROCEDURE SP_ANALISIS_VALIDACION_RUTA(
        P_PERIODO_INICIO IN DATE,
        P_PERIODO_FIN    IN DATE DEFAULT NULL
    );
END PKG_ANALISIS;
/

CREATE OR REPLACE PACKAGE BODY PKG_ANALISIS AS

    /*
      Validación común de fechas.
      P_FIN_OK queda normalizada al día completo; los cursores usan < P_FIN_OK + 1.
    */
    PROCEDURE VALIDAR_PERIODO(
        P_INICIO    IN DATE,
        P_FIN       IN DATE,
        P_INICIO_OK OUT DATE,
        P_FIN_OK    OUT DATE
    ) IS
    BEGIN
        IF P_INICIO IS NULL THEN
            RAISE_APPLICATION_ERROR(-20031, 'La fecha de inicio es obligatoria.');
        END IF;

        P_INICIO_OK := TRUNC(P_INICIO);
        P_FIN_OK := TRUNC(NVL(P_FIN, SYSDATE));

        IF P_FIN_OK < P_INICIO_OK THEN
            RAISE_APPLICATION_ERROR(-20032, 'La fecha de fin no puede ser anterior a la fecha de inicio.');
        END IF;

        IF P_INICIO_OK > TRUNC(SYSDATE) OR P_FIN_OK > TRUNC(SYSDATE) THEN
            RAISE_APPLICATION_ERROR(-20033, 'El período no puede incluir fechas futuras.');
        END IF;
    END VALIDAR_PERIODO;





    /*


    1. ANÁLISIS OPERACIONAL:


    */
    FUNCTION fn_calcular_porcentaje_exito(
        p_entregados       NUMBER,
        p_cantidad_pedidos NUMBER
    ) RETURN NUMBER IS
    BEGIN
        IF p_cantidad_pedidos > 0 THEN
            RETURN ROUND((p_entregados / p_cantidad_pedidos) * 100, 2);
        ELSE
            RETURN 0;
        END IF;
    END fn_calcular_porcentaje_exito;


    FUNCTION fn_clasificar_carga(
        p_cantidad_pedidos NUMBER
    ) RETURN VARCHAR2 IS
    BEGIN
        IF p_cantidad_pedidos <= 5 THEN
            RETURN 'BAJA';
        ELSIF p_cantidad_pedidos <= 10 THEN
            RETURN 'MEDIA';
        ELSE
            RETURN 'ALTA';
        END IF;
    END fn_clasificar_carga;


    FUNCTION fn_es_pedido_atrasado(
        p_fecha_comprometida DATE,
        p_fecha_entrega      DATE
    ) RETURN BOOLEAN IS
    BEGIN
        IF p_fecha_comprometida IS NULL THEN
            RETURN FALSE;
        END IF;

        IF p_fecha_entrega IS NOT NULL THEN
            RETURN TRUNC(p_fecha_entrega) > TRUNC(p_fecha_comprometida);
        ELSE
            RETURN TRUNC(SYSDATE) > TRUNC(p_fecha_comprometida);
        END IF;
    END fn_es_pedido_atrasado;

    PROCEDURE sp_analisis_operacional(
        p_periodo_inicio DATE,
        p_periodo_fin    DATE
    ) IS
        /*Periodo del análisis*/
        v_periodo_inicio DATE;
        v_periodo_fin    DATE;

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
        WHERE fecha_ruta >= p_inicio AND fecha_ruta < p_fin + 1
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

        /* Validación centralizada del período. */
        VALIDAR_PERIODO(
            P_INICIO    => P_PERIODO_INICIO,
            P_FIN       => P_PERIODO_FIN,
            P_INICIO_OK => V_PERIODO_INICIO,
            P_FIN_OK    => V_PERIODO_FIN
        );

        /*Limpiar tabla de almacenamiento aislada*/
        DELETE FROM ANA_B1_OPERACIONAL;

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
                IF fn_es_pedido_atrasado(
                    v_pedido.fecha_comprometida,
                    v_pedido.fecha_entrega
                ) THEN
                    v_atrasados := v_atrasados + 1;
                END IF;

            END LOOP;
            CLOSE c_pedidos;
            /*Información procesada de los pedidos de la ruta actual capturada*/

            /*Calcular porcentaje de éxito*/
            v_porcentaje_exito := fn_calcular_porcentaje_exito(v_entregados, v_cantidad_pedidos);


            /*Clasificar carga operacional*/
            v_carga_operacional := fn_clasificar_carga(v_cantidad_pedidos);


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
            ROLLBACK;
            RAISE;

    END sp_analisis_operacional;





    /*


    2. ANÁLISIS CLIENTE_PRODUCTO:
    Clientes, pedidos y productos.


    */
    PROCEDURE sp_analisis_cliente_producto(
        p_periodo_inicio DATE,
        p_periodo_fin    DATE
    ) IS

        /*Periodo del análisis*/
        v_periodo_inicio DATE;
        v_periodo_fin    DATE;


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
        WHERE p.fecha_recepcion >= p_inicio AND p.fecha_recepcion < p_fin + 1
        ORDER BY c.id_cliente;


        /*Pedidos X Cliente*/
        CURSOR c_pedidos(p_id_cliente NUMBER) IS
        SELECT
            id_pedido
        FROM PEDIDO
        WHERE id_cliente = p_id_cliente
        AND fecha_recepcion >= v_periodo_inicio
        AND fecha_recepcion < v_periodo_fin + 1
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

        /* Validación centralizada del período. */
        VALIDAR_PERIODO(
            P_INICIO    => P_PERIODO_INICIO,
            P_FIN       => P_PERIODO_FIN,
            P_INICIO_OK => V_PERIODO_INICIO,
            P_FIN_OK    => V_PERIODO_FIN
        );

        /*Limpiar tabla de almacenamiento aislada*/
        DELETE FROM ANA_B2_CLIENTE_PRODUCTO;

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
            ROLLBACK;
            RAISE;

    END sp_analisis_cliente_producto;





    /*


    3. ANÁLISIS RETRASO_ANOMALIA:
    Retrasos, fechas, estados e inconsistencias.


    */
    FUNCTION fn_calcular_dias_atraso(
        p_fecha_comprometida DATE,
        p_fecha_entrega      DATE
    ) RETURN NUMBER IS
    BEGIN
        IF p_fecha_comprometida IS NULL THEN
            RETURN 0;
        END IF;

        IF p_fecha_entrega IS NOT NULL THEN
            RETURN GREATEST(TRUNC(p_fecha_entrega) - TRUNC(p_fecha_comprometida), 0);
        ELSE
            RETURN GREATEST(TRUNC(SYSDATE) - TRUNC(p_fecha_comprometida), 0);
        END IF;
    END fn_calcular_dias_atraso;


    FUNCTION fn_clasificar_atraso(
        p_dias_atraso NUMBER
    ) RETURN VARCHAR2 IS
    BEGIN
        IF p_dias_atraso = 0 THEN
            RETURN 'TEMPESTIVO';
        ELSIF p_dias_atraso BETWEEN 1 AND 3 THEN
            RETURN 'BAJA';
        ELSIF p_dias_atraso BETWEEN 4 AND 7 THEN
            RETURN 'MEDIA';
        ELSE
            RETURN 'ALTA';
        END IF;
    END fn_clasificar_atraso;


    FUNCTION fn_contar_productos_pedido(
        p_id_pedido NUMBER
    ) RETURN NUMBER IS
        v_cantidad NUMBER;
    BEGIN
        SELECT
            COUNT(*)
        INTO v_cantidad
        FROM DETALLE_PEDIDO
        WHERE id_pedido = p_id_pedido;

        RETURN v_cantidad;
    END fn_contar_productos_pedido;

    PROCEDURE sp_analisis_retraso_anomalia(
        p_periodo_inicio DATE,
        p_periodo_fin    DATE
    ) IS

        /*Periodo del análisis*/
        v_periodo_inicio DATE;
        v_periodo_fin    DATE;


        /*Record PEDIDO*/
        TYPE r_pedido IS RECORD
        (
            id_pedido           PEDIDO.id_pedido%TYPE,
            fecha_recepcion     PEDIDO.fecha_recepcion%TYPE,
            fecha_comprometida  PEDIDO.fecha_comprometida%TYPE,
            fecha_entrega       PEDIDO.fecha_entrega%TYPE,
            id_ruta             PEDIDO.id_ruta%TYPE,
            id_estado           PEDIDO.id_estado%TYPE
        );

        v_pedido r_pedido;


        /*Pedidos del período*/
        CURSOR c_pedidos(p_inicio DATE, p_fin DATE) IS
        SELECT
            id_pedido,
            fecha_recepcion,
            fecha_comprometida,
            fecha_entrega,
            id_ruta,
            id_estado
        FROM PEDIDO
        WHERE fecha_recepcion >= p_inicio AND fecha_recepcion < p_fin + 1
        ORDER BY id_pedido;


        /*Variables*/
        v_dias_atraso        NUMBER := 0;
        v_cantidad_productos NUMBER;

        v_tipo_anomalia  VARCHAR2(100);
        v_observacion    VARCHAR2(500);
        v_nivel_anomalia VARCHAR2(20);
        v_estado         VARCHAR2(30);
        e_fecha_incoherente EXCEPTION;

    BEGIN

        /* Validación centralizada del período. */
        VALIDAR_PERIODO(
            P_INICIO    => P_PERIODO_INICIO,
            P_FIN       => P_PERIODO_FIN,
            P_INICIO_OK => V_PERIODO_INICIO,
            P_FIN_OK    => V_PERIODO_FIN
        );

        /*Limpiar tabla de almacenamiento aislada*/
        DELETE FROM ANA_B3_RETRASO_ANOMALIA;

        /*Pedidos dentro del período establecido*/
        OPEN c_pedidos(v_periodo_inicio, v_periodo_fin);
        LOOP

            FETCH c_pedidos INTO v_pedido;
            EXIT WHEN c_pedidos%NOTFOUND;


            /*Procesamiento individual del pedido*/
            BEGIN

                /*Reiniciar variables para el pedido actual*/
                v_tipo_anomalia  := NULL;
                v_observacion    := NULL;
                v_nivel_anomalia := NULL;
                v_dias_atraso    := 0;


                /*Obtener estado del pedido*/
                BEGIN

                    SELECT estado
                    INTO v_estado
                    FROM ESTADO_PEDIDO
                    WHERE id_estado = v_pedido.id_estado;

                EXCEPTION

                    WHEN NO_DATA_FOUND THEN

                        v_tipo_anomalia :=
                            'ESTADO INEXISTENTE';

                        v_observacion :=
                            'El pedido referencia un estado '
                            || 'que no existe en ESTADO_PEDIDO.';

                        v_nivel_anomalia := 'ALTA';

                END;


                /*Validar coherencia de fechas*/
                IF v_pedido.fecha_comprometida
                < v_pedido.fecha_recepcion
                THEN

                    RAISE e_fecha_incoherente;

                END IF;


                IF v_pedido.fecha_entrega IS NOT NULL
                AND v_pedido.fecha_entrega
                    < v_pedido.fecha_recepcion
                THEN

                    RAISE e_fecha_incoherente;

                END IF;


                /*Calcular días de atraso*/
                v_dias_atraso := fn_calcular_dias_atraso(
                    v_pedido.fecha_comprometida,
                    v_pedido.fecha_entrega
                );


                /*Detectar atraso*/
                IF v_dias_atraso > 0 THEN

                    v_tipo_anomalia :=
                        'PEDIDO ATRASADO';

                    v_observacion :=
                        'El pedido supera la fecha comprometida.';

                    v_nivel_anomalia := fn_clasificar_atraso(v_dias_atraso);

                END IF;


                /*Validar asignación de ruta*/
                IF v_pedido.id_ruta IS NULL THEN

                    v_tipo_anomalia :=
                        'PEDIDO SIN RUTA';

                    v_observacion :=
                        'El pedido no tiene una ruta asignada.';

                    v_nivel_anomalia := 'ALTA';

                END IF;


                /*Validar existencia de productos*/
                v_cantidad_productos := fn_contar_productos_pedido(v_pedido.id_pedido);


                IF v_cantidad_productos = 0 THEN

                    v_tipo_anomalia :=
                        'PEDIDO SIN PRODUCTOS';

                    v_observacion :=
                        'El pedido no posee productos asociados.';

                    v_nivel_anomalia := 'ALTA';

                END IF;


                /*Guardar solo la información procesada*/
                IF v_tipo_anomalia IS NOT NULL THEN

                    INSERT INTO ANA_B3_RETRASO_ANOMALIA
                    (
                        fecha_analisis,
                        periodo_inicio,
                        periodo_fin,

                        id_pedido,

                        dias_atraso,

                        tipo_anomalia,
                        nivel_anomalia,

                        observacion
                    )
                    VALUES
                    (
                        SYSDATE,
                        v_periodo_inicio,
                        v_periodo_fin,

                        v_pedido.id_pedido,

                        v_dias_atraso,

                        v_tipo_anomalia,
                        v_nivel_anomalia,

                        v_observacion
                    );

                END IF;


            EXCEPTION

                /*Excepción de fechas incoherentes*/
                WHEN e_fecha_incoherente THEN

                    INSERT INTO ANA_B3_RETRASO_ANOMALIA
                    (
                        fecha_analisis,
                        periodo_inicio,
                        periodo_fin,

                        id_pedido,

                        dias_atraso,

                        tipo_anomalia,
                        nivel_anomalia,

                        observacion
                    )
                    VALUES
                    (
                        SYSDATE,
                        v_periodo_inicio,
                        v_periodo_fin,

                        v_pedido.id_pedido,

                        0,

                        'FECHAS INCOHERENTES',
                        'ALTA',

                        'Las fechas del pedido no respetan '
                        || 'la secuencia cronológica esperada.'
                    );

            END;

        END LOOP;

        CLOSE c_pedidos;
        /*Información procesada de los pedidos capturada*/

        COMMIT;


    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK;
            RAISE;

    END sp_analisis_retraso_anomalia;





    /*


    4. ANÁLISIS VALIDACIÓN_RUTA:
    Validación de repartidor, vehículo y operación.


    */
    FUNCTION fn_obtener_estado_repartidor(
        p_id_repartidor NUMBER
    ) RETURN ESTADO_REPARTIDOR.estado%TYPE IS
        v_estado ESTADO_REPARTIDOR.estado%TYPE;
    BEGIN
        SELECT 
            er.estado
        INTO v_estado
        FROM REPARTIDOR r
        JOIN ESTADO_REPARTIDOR er
            ON er.id_estado = r.id_estado
        WHERE r.id_repartidor = p_id_repartidor;

        RETURN v_estado;
    END fn_obtener_estado_repartidor;


    FUNCTION fn_obtener_estado_vehiculo(
        p_id_vehiculo NUMBER
    ) RETURN ESTADO_VEHICULO.estado%TYPE IS
        v_estado ESTADO_VEHICULO.estado%TYPE;
    BEGIN
        SELECT 
            ev.estado
        INTO v_estado
        FROM VEHICULO v
        JOIN ESTADO_VEHICULO ev
            ON ev.id_estado = v.id_estado
        WHERE v.id_vehiculo = p_id_vehiculo;

        RETURN v_estado;
    END fn_obtener_estado_vehiculo;


    FUNCTION fn_cantidad_pedidos_por_ruta(
        p_id_ruta NUMBER
    ) RETURN NUMBER IS
        v_cantidad_pedidos NUMBER;
    BEGIN
        SELECT
            COUNT(*)
        INTO v_cantidad_pedidos
        FROM PEDIDO
        WHERE id_ruta = p_id_ruta;

        RETURN v_cantidad_pedidos;
    END fn_cantidad_pedidos_por_ruta;

    PROCEDURE sp_analisis_validacion_ruta(
        p_periodo_inicio DATE,
        p_periodo_fin    DATE
    ) IS

        /*Periodo del análisis*/
        v_periodo_inicio DATE;
        v_periodo_fin    DATE;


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
        WHERE fecha_ruta >= p_inicio AND fecha_ruta < p_fin + 1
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

        /* Validación centralizada del período. */
        VALIDAR_PERIODO(
            P_INICIO    => P_PERIODO_INICIO,
            P_FIN       => P_PERIODO_FIN,
            P_INICIO_OK => V_PERIODO_INICIO,
            P_FIN_OK    => V_PERIODO_FIN
        );

        /*Limpiar tabla de almacenamiento aislada*/
        DELETE FROM ANA_B4_VALIDACION_RUTA;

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
            v_estado_repartidor := fn_obtener_estado_repartidor(v_ruta.id_repartidor);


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
            v_estado_vehiculo := fn_obtener_estado_vehiculo(v_ruta.id_vehiculo);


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
            v_cantidad_pedidos := fn_cantidad_pedidos_por_ruta(v_ruta.id_ruta);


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
            ROLLBACK;
            RAISE;

    END sp_analisis_validacion_ruta;

END PKG_ANALISIS;
/