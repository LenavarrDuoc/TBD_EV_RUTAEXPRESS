/* Se generan procedimientos para generar los reportes de pedidos entregados, cancelados y rechazados del mes.*/


--PROCEDIMIENTO PARA REPORTES DE PEDIDOS ENTREGADOS:
CREATE OR REPLACE PROCEDURE prc_generar_rep_entregados IS
BEGIN
    INSERT INTO REP_PEDIDOS_ENTREGADOS (
        id_pedido,
        fecha_recepcion,
        fecha_comprometida,
        fecha_entrega,
        recibido_por,
        conformidad,
        observacion
    )
    SELECT 
        p.id_pedido,
        p.fecha_recepcion,
        p.fecha_comprometida,
        NVL(p.fecha_entrega, SYSDATE),
        NVL(d.pnombre || ' ' || d.appaterno, 'Destinatario Registrado'),
        'SI',
        'Entrega conformada correctamente'
    FROM PEDIDO p
    LEFT JOIN DESTINATARIO d ON p.id_destinatario = d.id_destinatario
    WHERE p.id_estado = 6 -- Estado: Entregado
      AND p.fecha_recepcion >= TRUNC(ADD_MONTHS(SYSDATE, -1), 'MM')
      AND p.fecha_recepcion <  TRUNC(SYSDATE, 'MM')
      AND NOT EXISTS (
          SELECT 1 FROM REP_PEDIDOS_ENTREGADOS r WHERE r.id_pedido = p.id_pedido
      );

    COMMIT;
END prc_generar_rep_entregados;
/


--PROCEDIMIENTO PARA REPORTES DE PEDIDOS CANCELADOS:
CREATE OR REPLACE PROCEDURE prc_generar_rep_cancelados IS
BEGIN
    INSERT INTO REP_PEDIDOS_CANCELADOS (
        id_pedido,
        fecha_recepcion,
        fecha_comprometida,
        fecha_entrega,
        fecha_cancelacion,
        motivo_cancelacion,
        cancelado_por,
        observacion
    )
    SELECT 
        p.id_pedido,
        p.fecha_recepcion,
        p.fecha_comprometida,
        p.fecha_entrega,
        NVL(h.fecha_cancelacion, SYSDATE),
        'Cancelación de orden solicitada',
        'Cliente / Sistema',
        'Pedido anulado en el ciclo operativo'
    FROM PEDIDO p
    LEFT JOIN (
        SELECT id_pedido, MAX(fecha) AS fecha_cancelacion 
        FROM HISTORIAL 
        WHERE id_estado = 8 -- Estado: Cancelado
        GROUP BY id_pedido
    ) h ON p.id_pedido = h.id_pedido
    WHERE p.id_estado = 8
      AND p.fecha_recepcion >= TRUNC(ADD_MONTHS(SYSDATE, -1), 'MM')
      AND p.fecha_recepcion <  TRUNC(SYSDATE, 'MM')
      AND NOT EXISTS (
          SELECT 1 FROM REP_PEDIDOS_CANCELADOS r WHERE r.id_pedido = p.id_pedido
      );

    COMMIT;
END prc_generar_rep_cancelados;
/


--PROCEDIMIENTO PARA REPORTES DE PEDIDOS RECHAZADOS:
CREATE OR REPLACE PROCEDURE prc_generar_rep_rechazados IS
BEGIN
    INSERT INTO REP_PEDIDOS_RECHAZADOS (
        id_pedido,
        fecha_recepcion,
        fecha_comprometida,
        fecha_entrega,
        motivo_rechazo,
        observacion
    )
    SELECT 
        p.id_pedido,
        p.fecha_recepcion,
        p.fecha_comprometida,
        p.fecha_entrega,
        'Rechazado en domicilio / punto de entrega',
        'El destinatario o cliente no aceptó la recepción del paquete'
    FROM PEDIDO p
    WHERE p.id_estado = 9 -- Estado: Rechazado
      AND p.fecha_recepcion >= TRUNC(ADD_MONTHS(SYSDATE, -1), 'MM')
      AND p.fecha_recepcion <  TRUNC(SYSDATE, 'MM')
      AND NOT EXISTS (
          SELECT 1 FROM REP_PEDIDOS_RECHAZADOS r WHERE r.id_pedido = p.id_pedido
      );

    COMMIT;
END prc_generar_rep_rechazados;
/

--PROCEDIMIENTO PRINCIPAL PARA EJECUTAR TODOS LOS REPORTES:
CREATE OR REPLACE PROCEDURE prc_ejecutar_cierre_mensual IS
BEGIN
    prc_generar_rep_entregados;
    prc_generar_rep_cancelados;
    prc_generar_rep_rechazados;
END prc_ejecutar_cierre_mensual;
/


--DBMS Job de automatización de ejecución de procedures para generación de reportes:
--NOTA: REQUIERE EJECUTARSE CON PERMISO DE CREATE JOB. Cambiar permisos de Desarrollador con el usuario Admin.

/* Todos están configurados para realizarse cada primer día de un mes, a las 00:05 horas, considerando los estados de pedidos del mes anterior hasta ese momento.
Se dejan 5 minutos para terminar posibles transacciones que se hayan estado en ejecución justo antes de las 00:00. */

BEGIN
  DBMS_SCHEDULER.CREATE_JOB (
    job_name        => 'JOB_CIERRE_MENSUAL_PEDIDOS',
    job_type        => 'STORED_PROCEDURE',
    job_action      => 'PRC_EJECUTAR_CIERRE_MENSUAL',
    start_date      => SYSDATE,
    repeat_interval => 'FREQ=MONTHLY; BYMONTHDAY=1; BYHOUR=0; BYMINUTE=5; BYSECOND=0',
    enabled         => TRUE,
    comments        => 'Ejecuta el consolidado mensual el día 1 de cada mes a las 00:05'
  );
END;
/