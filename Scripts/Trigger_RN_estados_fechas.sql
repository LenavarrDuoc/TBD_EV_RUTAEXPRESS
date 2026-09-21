--TRIGGER que controla reglas de negocio requeridas de:
--  1. impedir que estados finales "entregado", "cancelado" y "rechazado" sean cambiados.
--  2.  Impedir que fechas de entrega sean anteriores a fechas de recepción.
CREATE OR REPLACE TRIGGER trg_valida_reglas_pedido
BEFORE INSERT OR UPDATE ON PEDIDO
FOR EACH ROW
BEGIN
    -- RN 1: No modificar pedidos en estados finales (6=Entregado, 8=Cancelado, 9=Rechazado)
    IF UPDATING THEN
        IF :OLD.id_estado IN (6, 8, 9) THEN
        --en lista, si  id anterior está entre valores 6, 8 o 9 (correspondientes a los estados finales según orden de creación de estados),
        -- y se intenta cambiar, se levanta error artificial: 
            RAISE_APPLICATION_ERROR(-20001, 'Error: No se pueden realizar cambios en un pedido con estado final (Entregado, Cancelado o Rechazado).');
        END IF;
    END IF;
    -- RN 2: Coherencia temporal de fechas
    IF :NEW.fecha_comprometida < :NEW.fecha_recepcion THEN
        -- Si fecha de recepción a bodega es menor a la fecha comprometida de entrega al destinatario, se levanta error artificial:
        RAISE_APPLICATION_ERROR(-20002, 'Error: La fecha comprometida no puede ser anterior a la fecha de recepción.');
    END IF;

    IF :NEW.fecha_entrega IS NOT NULL AND :NEW.fecha_entrega < :NEW.fecha_recepcion THEN
        --la fecha de entrega efectiva no puede ser inferior a la fecha de recepción en bodega, o se levanta error artificial:
        RAISE_APPLICATION_ERROR(-20003, 'Error de Negocio: La fecha de entrega efectiva no puede ser anterior a la fecha de recepción.');
    END IF;

    IF :NEW.fecha_entrega IS NOT NULL AND :NEW.fecha_entrega > SYSDATE THEN
        --la fecha de entrega efectiva no puede ser superior a la fecha de la operación, o se levanta error artificial:
        RAISE_APPLICATION_ERROR(-20004, 'Error de Negocio: La fecha de entrega efectiva no puede ser una fecha futura.');
    END IF;
END;
/