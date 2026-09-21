--TRIGGER que controla reglas de negocio requeridas de:
--  1. impedir que estados finales "entregado", "cancelado" y "rechazado" sean cambiados.
--  2.  Impedir que fechas de entrega sean anteriores a fechas de recepción.
CREATE OR REPLACE TRIGGER trg_valida_reglas_pedido
BEFORE INSERT OR UPDATE ON PEDIDO
FOR EACH ROW
BEGIN
    -- RN 1: No modificar pedidos en estados finales (6=Entregado, 8=Cancelado, 9=Rechazado)
    IF INSERTING AND :NEW.id_estado IN (6, 8, 9) THEN
        RAISE_APPLICATION_ERROR(-20001,'Error: No se puede registrar un pedido directamente en un estado final (Entregado, Cancelado o Rechazado).');
    END IF;
    IF UPDATING THEN --Dejamos abierto el bloque IF UPDATING por si es requerido agregar a futuro otra reglas de actualización de datos.
        IF :OLD.id_estado IN (6, 8, 9) THEN
        --en lista, si  id anterior está entre valores 6, 8 o 9 (correspondientes a los estados finales según orden de creación de estados),
        -- y se intenta cambiar, se levanta error artificial: 
            RAISE_APPLICATION_ERROR(-20002, 'Error: No se pueden realizar cambios en un pedido con estado final (Entregado, Cancelado o Rechazado).');
        END IF;
    END IF;

    -- RN 2: Coherencia temporal de fechas
        -- Si fecha de recepción a bodega es menor a la fecha comprometida de entrega al destinatario, se levanta error artificial:
    IF :NEW.fecha_comprometida < :NEW.fecha_recepcion THEN
        RAISE_APPLICATION_ERROR(-20003, 'Error: La fecha comprometida no puede ser anterior a la fecha de recepción.');
    END IF;

        --la fecha de entrega efectiva no puede ser inferior a la fecha de recepción en bodega, o se levanta error artificial:
    IF :NEW.fecha_entrega IS NOT NULL AND :NEW.fecha_entrega < :NEW.fecha_recepcion THEN
        RAISE_APPLICATION_ERROR(-20004, 'Error: La fecha de entrega efectiva no puede ser anterior a la fecha de recepción.');
    END IF;

        --la fecha de entrega efectiva no puede ser superior a la fecha de la operación, o se levanta error artificial:
    IF :NEW.fecha_entrega IS NOT NULL AND :NEW.fecha_entrega > SYSDATE THEN
        RAISE_APPLICATION_ERROR(-20005, 'Error: La fecha de entrega efectiva no puede ser una fecha futura.');
    END IF;

        --Autocompleta fecha de entrega al momento de la transacción:
    IF :NEW.id_estado = 6 AND :NEW.fecha_entrega IS NULL THEN
        :NEW.fecha_entrega := SYSDATE;
    END IF;

        --Si fecha de recepción es mayor a la fecha actual, se levanta error artificial:
    IF :NEW.fecha_recepcion > SYSDATE THEN
        RAISE_APPLICATION_ERROR(-20006, 'Error: La fecha de recepción no puede ser mayor a la fecha actual.');
    END IF;

        --Restringe completar columna fecha de entrega si se encuentra en otro estado distinto a 6 (si algún otro proceso intenta rellenarlo)
    IF :NEW.fecha_entrega IS NOT NULL AND :NEW.id_estado <> 6 THEN
        RAISE_APPLICATION_ERROR(-20007, 'Error: No se puede registrar fecha de entrega en un pedido que no esté en estado Entregado.');
    END IF;
END;
/



--PRUEBAS DE TRIGGER:
--creación de un dato y actualizaciones legales:
/* INSERT INTO PEDIDO (
    id_estado, id_cliente, id_destinatario, fecha_recepcion, fecha_comprometida, fecha_entrega
) VALUES (
    1, 1, 1, SYSDATE - 2, SYSDATE + 3, NULL
);

UPDATE PEDIDO 
SET id_estado = 2 
WHERE id_pedido = (SELECT MAX(id_pedido) FROM PEDIDO);

UPDATE PEDIDO 
SET id_estado = 6, fecha_entrega = SYSDATE 
WHERE id_pedido = (SELECT MAX(id_pedido) FROM PEDIDO);
COMMIT;

--actualizaciones ilegales para activar trigger:
    --prueba con fecha comprometida inferior a fecha de recepción:
INSERT INTO PEDIDO (
    id_estado, id_cliente, id_destinatario, fecha_recepcion, fecha_comprometida, fecha_entrega
) VALUES (
    1, 1, 1, TRUNC(SYSDATE), TRUNC(SYSDATE) - 5, NULL
);

    --fecha de entrega efectiva inferior a fecha de recepción:
INSERT INTO PEDIDO (
    id_estado, id_cliente, id_destinatario, fecha_recepcion, fecha_comprometida, fecha_entrega
) VALUES (
    6, 1, 1, TRUNC(SYSDATE) - 2, TRUNC(SYSDATE) + 2, TRUNC(SYSDATE) - 5
);

    --Fecha de entrega efectiva es superior a fecha actual de operación:
INSERT INTO PEDIDO (
    id_estado, id_cliente, id_destinatario, fecha_recepcion, fecha_comprometida, fecha_entrega
) VALUES (
    6, 1, 1, TRUNC(SYSDATE) - 1, TRUNC(SYSDATE) + 102, TRUNC(SYSDATE) + 105
);

    --crear intentando asignar un estado final de pedido:
INSERT INTO PEDIDO (
    id_estado, id_cliente, id_destinatario, fecha_recepcion, fecha_comprometida, fecha_entrega
) VALUES (
    8, 1, 1, SYSDATE - 5, SYSDATE + 1, NULL
);

    --Intentar modificar un pedido con estado final:
UPDATE PEDIDO 
SET id_estado = 1 
WHERE id_pedido = (SELECT MAX(id_pedido) FROM PEDIDO);

SELECT 
    id_historial,
    id_pedido,
    id_estado,
    TO_CHAR(fecha, 'DD/MM/YYYY HH24:MI:SS') AS fecha_registro,
    operacion
FROM HISTORIAL
ORDER BY id_historial ASC;
    --probar autocompletado de fecha de entrega al cambiar id_estado = 6 =  entregado
INSERT INTO PEDIDO (
    id_estado, 
    id_cliente, 
    id_destinatario, 
    fecha_recepcion, 
    fecha_comprometida, 
    fecha_entrega
) VALUES (
    1,                  -- Estado inicial
    1,                  -- ID de cliente de prueba
    1,                  -- ID de destinatario de prueba
    SYSDATE - 2,        -- Recepción hace 2 días
    SYSDATE + 1,        -- Promesa para mañana
    NULL                -- Nula inicialmente
);

UPDATE PEDIDO 
SET id_estado = 6 
WHERE id_pedido = (SELECT MAX(id_pedido) FROM PEDIDO);

COMMIT;

SELECT 
    id_pedido, 
    id_estado, 
    TO_CHAR(fecha_recepcion, 'DD/MM/YYYY HH24:MI:SS') AS fecha_recepcion,
    TO_CHAR(fecha_entrega, 'DD/MM/YYYY HH24:MI:SS')   AS fecha_entrega_test_autofill
FROM PEDIDO 
WHERE id_pedido = (SELECT MAX(id_pedido) FROM PEDIDO);
    --Probar restricción ingresando una fecha_recepcion mayor a fecha actual de sistema al momento de ejecutar la operación:
INSERT INTO PEDIDO (
    id_estado, 
    id_cliente, 
    id_destinatario, 
    fecha_recepcion, 
    fecha_comprometida, 
    fecha_entrega
) VALUES (
    1,                  -- Estado: Recibido
    1, 
    1, 
    SYSDATE + 1,        -- Error: Recepción mañana
    SYSDATE + 3, 
    NULL
);

    --Probar modificación de fecha_entrega cuando id_estado es distinto a 6 = Entregado:
INSERT INTO PEDIDO (
    id_estado, 
    id_cliente, 
    id_destinatario, 
    fecha_recepcion, 
    fecha_comprometida, 
    fecha_entrega
) VALUES (
    1,                  -- Estado: Recibido
    1, 
    1, 
    SYSDATE - 1, 
    SYSDATE + 2, 
    SYSDATE             -- Error: Asignar fecha_entrega si id_estado != 6
);
*/
