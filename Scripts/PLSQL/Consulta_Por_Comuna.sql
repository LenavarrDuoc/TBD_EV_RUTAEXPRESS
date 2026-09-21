SET SERVEROUTPUT ON;

DECLARE
    TYPE t_reporte IS RECORD (
        nombre_comuna          COMUNA.NOMBRE%TYPE,
        pedidos_por_comuna     NUMBER(9),
        id_ruta                RUTA.ID_RUTA%TYPE,
        nombre_repartidor      VARCHAR2(200 CHAR),
        patente_vehiculo       VEHICULO.PATENTE%TYPE,
        pedidos_por_ruta       NUMBER(9),
        pedidos_entregados     NUMBER(9),
        pedidos_con_problemas  NUMBER(9)
    );

    v_reporte t_reporte;
BEGIN
    /* EXECUTE IMMEDIATE 'TRUNCATE TABLE ' */
    DBMS_OUTPUT.PUT_LINE('¡Hola mundo!');



    /*REPORTE*/
    /*
    DBMS_OUTPUT.PUT_LINE('COMUNA: '             ||v_reporte.nombre_comuna);
    DBMS_OUTPUT.PUT_LINE('PEDIDOS PROCESADOS: ' ||v_reporte.pedidos_por_comuna);

    DBMS_OUTPUT.PUT_LINE('RUTA: '          ||v_reporte.id_ruta);
    DBMS_OUTPUT.PUT_LINE('REPARTIDOR: '    ||v_reporte.nombre_repartidor);
    DBMS_OUTPUT.PUT_LINE('VEHÍCULO: '      ||v_reporte.patente_vehiculo);
    DBMS_OUTPUT.PUT_LINE('PEDIDOS: '       ||v_reporte.pedidos_por_ruta);
    DBMS_OUTPUT.PUT_LINE('ENTREGADOS: '    ||v_reporte.pedidos_entregados);
    DBMS_OUTPUT.PUT_LINE('CON PROBLEMAS: ' ||v_reporte.pedidos_con_problemas);
    */
END;
/