/*Para asegurar que "Historial" se actualice mediante agregar una nueva fila y no a modificar la fila (para mantener un historial de sucesos),
se debe implementar un trigger en Pedido. Con esto, se cumple con el informe y con la justificación del uso de Trigger.*/

--El trigger para pedido sería:
--El trigger ingresa o actualiza datos de sobre la tabla Historial luego de identificar un cambio en id_estado dentro de la tabla Pedido.

CREATE OR REPLACE TRIGGER trg_registra_historial_pedido
AFTER INSERT OR UPDATE OF id_estado ON PEDIDO
FOR EACH ROW
DECLARE
    v_nombre_estado ESTADO_PEDIDO.estado%TYPE; --variable para asignar la etiqueta de estado correspondiente al id_estado
BEGIN
    IF INSERTING THEN
        INSERT INTO HISTORIAL (id_pedido, id_estado, fecha, operacion)
        VALUES (:NEW.id_pedido, :NEW.id_estado, SYSDATE, 'Creación inicial del pedido');
    ELSIF UPDATING THEN
        -- Select para tomar el nombre del nuevo estado según id_estado
        SELECT estado INTO v_nombre_estado
        FROM ESTADO_PEDIDO
        WHERE id_estado = :NEW.id_estado;
        INSERT INTO HISTORIAL (id_pedido, id_estado, fecha, operacion)
        VALUES (:NEW.id_pedido, :NEW.id_estado, SYSDATE, 'Actualización de estado a ' || v_nombre_estado);
    END IF;
END;
/ 

--El trigger genera acciones para dos condiciones: crear/insertar(inserting) y actualizar(updating).
--No se genera condición para borrar ya que la finalidad del historial es mantener registro de todo cambio.

--Se corroboró la inserción de un pedido y la activación del trigger que registra el pedido y su estado en tabla HISTORIAL.
/* INSERT INTO PEDIDO (id_estado, id_cliente, id_destinatario, id_ruta, fecha_recepcion, fecha_comprometida, fecha_entrega) 
VALUES (
    (SELECT id_estado FROM ESTADO_PEDIDO WHERE id_estado = 1), -- Ejemplo: 1 = Ingresado
    (SELECT id_cliente FROM CLIENTE WHERE ROWNUM = 1),
    (SELECT id_destinatario FROM DESTINATARIO WHERE ROWNUM = 1),
    NULL,
    TO_DATE('2026-03-16', 'YYYY-MM-DD'),
    TO_DATE('2026-03-20', 'YYYY-MM-DD'),
    NULL
);
commit; */

/* UPDATE PEDIDO 
SET id_estado = (SELECT id_estado FROM ESTADO_PEDIDO WHERE estado = 'En preparación')
WHERE id_pedido = 2;
COMMIT;

UPDATE PEDIDO 
SET id_estado = (SELECT id_estado FROM ESTADO_PEDIDO WHERE estado = 'Preparado')
WHERE id_pedido = 2;
COMMIT;

UPDATE PEDIDO 
SET id_estado = (SELECT id_estado FROM ESTADO_PEDIDO WHERE estado = 'Asignado')
WHERE id_pedido = 2;
COMMIT;

UPDATE PEDIDO 
SET id_estado = (SELECT id_estado FROM ESTADO_PEDIDO WHERE estado = 'En reparto')
WHERE id_pedido = 2;
COMMIT;

UPDATE PEDIDO 
SET id_estado = (SELECT id_estado FROM ESTADO_PEDIDO WHERE estado = 'Entrega fallida')
WHERE id_pedido = 2;
COMMIT;

UPDATE PEDIDO 
SET id_estado = (SELECT id_estado FROM ESTADO_PEDIDO WHERE estado = 'Entregado')
WHERE id_pedido = 2;
COMMIT;

UPDATE PEDIDO 
SET id_estado = (SELECT id_estado FROM ESTADO_PEDIDO WHERE estado = 'Cancelado')
WHERE id_pedido = 1;
COMMIT; */