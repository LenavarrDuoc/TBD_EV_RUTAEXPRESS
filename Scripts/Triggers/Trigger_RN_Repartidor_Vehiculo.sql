-- TRIGGER para restricción de asignación a ruta de repartidores y vehículos no compatibles con servicio activo o disponibilidad:
--Se entiende que un repartidor y un vehículo debe estar disponible en cuanto a servicio, así como también a fechas a futuro distinta a la presente y anteriores.

CREATE OR REPLACE TRIGGER trg_valida_asignacion_ruta
BEFORE INSERT OR UPDATE OF id_repartidor, id_vehiculo, fecha_ruta ON RUTA
FOR EACH ROW
DECLARE
    v_id_estado_rep NUMBER(3); --variable auxiliar para rescatar estado de repartidor a asignar a ruta.
    v_id_estado_veh NUMBER(3); --variable auxiliar para rescatar estado de vehículo a asignar a ruta.
BEGIN
    -- VALIDACIÓN DE REPARTIDOR:
    IF :NEW.id_repartidor IS NOT NULL AND
        -- Al generar ruta, se verifica id_estado de repartidor (sea nueva asignación, o cambio en la asignación de repartidor y/o fecha_ruta).
        -- Cada vez que se agrega o cambia id_repartidor, o que cambia la fecha_ruta, se verifica que el id_estado de repartidor sea compatible.
       (INSERTING OR :OLD.id_repartidor IS NULL OR :NEW.id_repartidor <> :OLD.id_repartidor OR :NEW.fecha_ruta <> :OLD.fecha_ruta) THEN
        
        -- se selecciona del id_estado de repartidor:
        SELECT id_estado 
        INTO v_id_estado_rep --se inserta estado en variable auxiliar v_id_estado_rep.
        FROM REPARTIDOR
        WHERE id_repartidor = :NEW.id_repartidor;

        -- En caso de:id_estado = Suspendido (4) o No disponible (3) => Bloqueo total para asignación a ruta y se levanta error artificial.
        IF v_id_estado_rep IN (3, 4) THEN
            RAISE_APPLICATION_ERROR(-20011,'Error: No se puede asignar el repartidor porque se encuentra Suspendido o No Disponible.');
        END IF;

        -- En caso de: id_estado = En ruta (2), solo se acepta si la fecha es distinta y superior a la actual de la operación y anterior (el "hoy" y hacia atrás).
        -- Caso contrario, se bloquea la asignación a ruta y se levanta error artificial. Una ruta para cada día.
        IF v_id_estado_rep = 2 AND TRUNC(:NEW.fecha_ruta) <= TRUNC(SYSDATE) THEN --se truncan fechas para igualar horas a 00 y comparar solo fecha, evitando transformaciones a char que pueden dar pié a errores de sintáxis y/o de formato local.
            RAISE_APPLICATION_ERROR(-20012,'Error: El repartidor está actualmente en ruta. Solo puede asignársele rutas para fechas futuras.');
        END IF;
    END IF;

    -- VALIDACIÓN DE VEHÍCULO:
    IF :NEW.id_vehiculo IS NOT NULL AND 
        -- Al generar ruta, se verifica id_estado de vehículo (sea nueva asignación, o cambio en la asignación de vehículo y/o fecha_ruta).
        -- Cada vez que se agrega o cambia id_vehiculo, o que cambia la fecha_ruta, se verifica que el id_estado de vehículo sea compatible.
       (INSERTING OR :OLD.id_vehiculo IS NULL OR :NEW.id_vehiculo <> :OLD.id_vehiculo OR :NEW.fecha_ruta <> :OLD.fecha_ruta) THEN
        
        -- se selecciona del id_estado de vehículo:
        SELECT id_estado 
        INTO v_id_estado_veh
        FROM VEHICULO
        WHERE id_vehiculo = :NEW.id_vehiculo;

        -- En caso de: id_estado = Mantenimiento (3), Taller/Reparación (4), Fuera de Servicio (5), Regularización (6) => Bloqueo total para asignación a ruta y se levanta error artificial.
        IF v_id_estado_veh IN (3, 4, 5, 6) THEN
            RAISE_APPLICATION_ERROR(-20013, 
                'Error: No se puede asignar el vehículo porque se encuentra en Mantenimiento, Taller, Fuera de Servicio o Regularización.');
        END IF;

        -- En caso de: id_estado =  En ruta (2), se asigna a ruta solo si la fecha es distinta y mayor a la de la operación y anterior (el "HOY" y hacia atrás).
        -- Caso contrario, se bloquea la asignación de ruta y se levanta error artificial. Una ruta para cada día
        IF v_id_estado_veh = 2 AND TRUNC(:NEW.fecha_ruta) <= TRUNC(SYSDATE) THEN --se truncan fechas para igualar horas a 00 y comparar solo fecha, evitando transformaciones a char que pueden dar pié a errores de sintáxis y/o de formato local.
            RAISE_APPLICATION_ERROR(-20014, 
                'Error: El vehículo está actualmente en ruta. Solo puede asignarse a rutas para fechas futuras.');
        END IF;
    END IF;
END;
/

--SOLUCIÓN DE ÍNDICES ÚNICOS PARA EVITAR ASIGNACIONES A DISTINTAS RUTAS EN UN MISMO DÍA  FUTURO A UN MISMO REPARTIDOR Y/O A UN MISMO VEHÍCULO:

-- Índice único que restringe a un repartidor de tener más de una ruta en la misma fecha de calendario.
CREATE UNIQUE INDEX uk_ruta_repartidor_dia 
ON RUTA (id_repartidor, TRUNC(fecha_ruta));

-- índice único que restringe a un vehículo de tener más de una ruta en la misma fecha de calendario.
CREATE UNIQUE INDEX uk_ruta_vehiculo_dia 
ON RUTA (id_vehiculo, TRUNC(fecha_ruta));

-- Ambos unique index lanzan error ORA-00001 de unique constraint violado.
-- Se pueden capturar estos errores en el procedimiento o bloque de creación de rutas
-- y configurar mensaje personalizado con raise_application_error.

--SCRIPTS DE TESTEO DE TRIGGER Y UNIQUE INDEX:

/* -- Setting de prueba para estados de repartidores:
UPDATE REPARTIDOR SET id_estado = 1 WHERE id_repartidor = 1; -- Disponible
UPDATE REPARTIDOR SET id_estado = 2 WHERE id_repartidor = 2; -- En Ruta
UPDATE REPARTIDOR SET id_estado = 4 WHERE id_repartidor = 3; -- Suspendido

-- Setting de prueba para estados de vehículos:
UPDATE VEHICULO SET id_estado = 1 WHERE id_vehiculo = 1; -- Disponible
UPDATE VEHICULO SET id_estado = 2 WHERE id_vehiculo = 2; -- En Ruta
UPDATE VEHICULO SET id_estado = 4 WHERE id_vehiculo = 3; -- En Reparación / Taller
COMMIT;

--Inserción manual de ruta con repartidor y vehículo válidos disponibles y fecha válida:
INSERT INTO RUTA (id_repartidor, id_vehiculo, fecha_ruta)
VALUES (1, 1, SYSDATE);

--Inserción manual de ruta con repartidor y vehículo válidos disponibles y fecha válida a futuro:
INSERT INTO RUTA (id_repartidor, id_vehiculo, fecha_ruta)
VALUES (2, 2, SYSDATE + 1);

--Prueba de error por asignación de repartidor en estado no válido (Suspendido):
INSERT INTO RUTA (id_repartidor, id_vehiculo, fecha_ruta)
VALUES (3, 1, SYSDATE + 2);

--Prueba de error por asignación de repartidor ya en ruta para la misma fecha de hoy:
INSERT INTO RUTA (id_repartidor, id_vehiculo, fecha_ruta)
VALUES (2, 1, SYSDATE);

--Prueba de error por asignación de vehículo en estado no válido (En mantenimiento):
INSERT INTO RUTA (id_repartidor, id_vehiculo, fecha_ruta)
VALUES (1, 3, SYSDATE + 2);

--Prueba de error por asignación de vehículo ya en ruta para la misma fecha de hoy:
INSERT INTO RUTA (id_repartidor, id_vehiculo, fecha_ruta)
VALUES (1, 2, SYSDATE);

--Prueba de error por asignación de repartidor con fecha a futuro ya asignada al mismo repartidor en otra ruta (ORA00001):
INSERT INTO RUTA (id_repartidor, id_vehiculo, fecha_ruta)
VALUES (1, 2, SYSDATE + 1);

--Prueba de error por asignación de vehículo con fecha a futuro ya asignada al mismo vehículo en otra ruta (ORA00001):
INSERT INTO RUTA (id_repartidor, id_vehiculo, fecha_ruta)
VALUES (1, 2, SYSDATE + 1);

--Actualización de fecha de ruta verificando que repartidor y ruta sigan siendo válidos en estado y en fecha:
UPDATE RUTA 
SET fecha_ruta = SYSDATE + 3 
WHERE id_repartidor = 1 AND TRUNC(fecha_ruta) = TRUNC(SYSDATE);

--Prueba de error al reasignar un repartidor en estado no válido (Suspendido) a una ruta ya existente:
UPDATE RUTA 
SET id_repartidor = 3 
WHERE id_repartidor = 1;

--Prueba de error al cambiar de fecha y de repartidor para una ruta ya existente, con una fecha ya asignada al nuevo repartidor para otra ruta (ORA00001):
UPDATE RUTA 
SET fecha_ruta = SYSDATE + 3 
WHERE id_repartidor = 2;

--Prueba de error al asignar a repartidor a un mismo día que ya tiene asignado previamente a otra ruta (ORA00001):
UPDATE RUTA 
SET id_repartidor = 1 
WHERE id_repartidor = 2; */