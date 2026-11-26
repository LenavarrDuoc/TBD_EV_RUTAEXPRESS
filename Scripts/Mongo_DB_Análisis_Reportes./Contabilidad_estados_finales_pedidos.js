//Utilización de MongoDB para analizar los estados finales de los pedidos en la colección "cierre_mensual_pedidos" y generar reportes de análisis mensual, incluyendo entregas exitosas y con atraso, así como incidencias de cancelaciones y rechazos.


//*** ANÁLISIS GENERAL INICIAL ***/

/*Estrategia:
- Se cuenta la cantidad de pedidos en cada estado final (Entregado, Cancelado, Rechazado) para tener una visión general del reporte mensual.
- Se calcula el porcentaje de cada estado respecto al total de pedidos para tener una visual general del reporte mensual.
*/

//De toda la colección, cuenta todos los pedidos en estados "Entregados", "Cancelados" y "Rechazados".
//Función utilizada: countDocuments() para contar documentos que cumplan con la condición de estado_final.
db.cierre_mensual_pedidos.countDocuments({ estado_final: "ENTREGADO" });
db.cierre_mensual_pedidos.countDocuments({ estado_final: "CANCELADO" });
db.cierre_mensual_pedidos.countDocuments({ estado_final: "RECHAZADO" });


//En base a la contabilización anterior, se calcula porcentajes de cada estado encontrado para tener una visual general del reporte mensual.
//Función utilizada: aggregate() para agrupar documentos por estado_final, contar la cantidad de cada estado y calcular el porcentaje respecto al total.
db.cierre_mensual_pedidos.aggregate([
  {
    $group: {
      _id: "$estado_final",
      cantidad: { $sum: 1 }
    }
  },
  {
    $setWindowFields: {
      output: {
        total_general: { $sum: "$cantidad" }
      }
    }
  },
  {
    $project: {
      _id: 0,
      estado_final: "$_id",
      cantidad: 1,
      porcentaje: {
        $round: [
          { $multiply: [{ $divide: ["$cantidad", "$total_general"] }, 100] },
          2
        ]
      }
    }
  }
]);


//*** ANÁLISIS DE PEDIDOS ENTREGADOS ***/

/*Estrategia:
- Se analizan los pedidos entregados para determinar cuáles fueron entregados antes de tiempo, a tiempo y con atraso.
- Se actualiza el estado de análisis de los pedidos entregados para evitar duplicación en futuros análisis.
- Se generan reportes separados para entregas exitosas (tempranas o a tiempo) y para incidencias (entregas con atraso).
- Se eliminan los pedidos entregados ya analizados para agilizar el análisis posterior de los pedidos cancelados y rechazados.
*/


//De los pedidos entregados, se analizan los que fueron entregados antes de tiempo y los que fueron entregados con atraso:

// Entregas anticipadas:
// Función utilizada: find() para buscar documentos que cumplan con la condición de estado_final y comparar las fechas de entrega y comprometida.
db.cierre_mensual_pedidos.find({
  estado_final: "ENTREGADO",
  $expr: { $lt: ["$fecha_entrega", "$fecha_comprometida"] }
});

// Entregas a tiempo:
// Función utilizada: find() para buscar documentos que cumplan con la condición de estado_final y comparar las fechas de entrega y comprometida.
db.cierre_mensual_pedidos.find({
  estado_final: "ENTREGADO",
  $expr: { $eq: ["$fecha_entrega", "$fecha_comprometida"] }
});

// Entregas atrasadas:
// Función utilizada: find() para buscar documentos que cumplan con la condición de estado_final y comparar las fechas de entrega y comprometida.
db.cierre_mensual_pedidos.find({
  estado_final: "ENTREGADO",
  $expr: { $gt: ["$fecha_entrega", "$fecha_comprometida"] }
});


// Actualización de pedidos en estado entregados ya analizados:
// Función utilizada: updateMany() para actualizar todos los documentos que cumplan con la condición de estado_final y analizado en false, estableciendo analizado en true y agregando la fecha de análisis.
db.cierre_mensual_pedidos.updateMany(
  { estado_final: "ENTREGADO", analizado: false },
  { $set: { analizado: true, fecha_analisis: new Date() } }
);


// Se agregan los pedidos entregados en forma temprana o a tiempo a un reporte de análisis de entregas exitosas (para análisis de casos de éxitos):
// Función utilizada: aggregate() con $match para filtrar los documentos entregados y analizados, $project para evitar colisión de _id al mover, y $merge para insertar los documentos en la colección "analisis_entregas_exitosas_2026_10".
db.cierre_mensual_pedidos.aggregate([
  {
    $match: {
      estado_final: "ENTREGADO",
      analizado: true,
      $expr: { $lte: ["$fecha_entrega", "$fecha_comprometida"] }
    }
  },
  { $project: { _id: 0 } },
  { $merge: { into: "analisis_entregas_exitosas_2026_10" } }
]);



// Se agregan los pedidos entregados con atraso al reporte principal de incidencias (para análisis de casos de problemas):
// Función utilizada: aggregate() con $match para filtrar los documentos entregados y analizados, $project para evitar colisión de _id al mover, y $merge para insertar los documentos en la colección "analisis_mensual_2026_10".
db.cierre_mensual_pedidos.aggregate([
  {
    $match: {
      estado_final: "ENTREGADO",
      analizado: true,
      $expr: { $gt: ["$fecha_entrega", "$fecha_comprometida"] }
    }
  },
  { $project: { _id: 0 } },
  { $merge: { into: "analisis_mensual_2026_10" } }
]);


// Se eliminan los datos de pedidos entregados para agilizar el análisis posterior ya que, en adelante, solo se analizarán los pedidos cancelados y rechazados, que son los que generan incidencias y problemas en el proceso de entrega.
// Función utilizada: deleteMany() para eliminar todos los documentos que cumplan con la condición de estado_final y analizado en true.
// Eliminar los entregados ya respaldados para agilizar el resto del análisis
db.cierre_mensual_pedidos.deleteMany({
  estado_final: "ENTREGADO",
  analizado: true
});



//*** ANÁLISIS DE PEDIDOS EN ESTADO DE CANCELADO Y RECHAZADO ***/

/* Estrategia:
- Se analizan los pedidos cancelados y rechazados para determinar las causas de estos estados.
- Se agrupan los motivos de cancelación y rechazo para encontrar incidencias de problemas que generan cancelaciones y rechazos de pedidos.
- Se actualiza el estado de análisis de los pedidos cancelados y rechazados para evitar duplicación en futuros análisis.
- Se agregan los pedidos cancelados y rechazados al mismo reporte mensual, sin borrar los entregados que ya estaban ahí.
*/

// De Cancelados y Rechazados, se colectan las causas de estos estados:
// Se consideran atributos: oculta _id, muestra id_pedido y motivo_rechazo
// Función utilizada: find() para buscar documentos que cumplan con la condición de estado_final y motivo_rechazo existente.
db.cierre_mensual_pedidos.find(
  { estado_final: "RECHAZADO", motivo_rechazo: { $exists: true } },
  { _id: 0, id_pedido: 1, motivo_rechazo: 1, observacion: 1 }
);


// Causas de cancelación:
// Función utilizada: find() para buscar documentos que cumplan con la condición de estado_final y motivo_cancelacion existente.
db.cierre_mensual_pedidos.find(
  { estado_final: "CANCELADO", motivo_cancelacion: { $exists: true } },
  { _id: 0, id_pedido: 1, motivo_cancelacion: 1, cancelado_por: 1 }
);




// Se agrupan los motivos para encontrar incidencias de problemas que generan cancelaciones y rechazos de pedidos:
// Función utilizada: aggregate() con $match para filtrar los documentos cancelados y rechazados, y $group para agrupar por estado_final y motivo, contando la cantidad de incidencias.
db.cierre_mensual_pedidos.aggregate([
  { $match: { estado_final: { $in: ["CANCELADO", "RECHAZADO"] } } },
  {
    $group: {
      _id: {
        estado: "$estado_final",
        motivo: { $ifNull: ["$motivo_rechazo", "$motivo_cancelacion"] }
      },
      total_incidencias: { $sum: 1 }
    }
  }
]);


// Actualizar cancelados y rechazados
// Función utilizada: updateMany() para actualizar todos los documentos que cumplan con la condición de estado_final y analizado en false, estableciendo analizado en true y agregando la fecha de análisis.
db.cierre_mensual_pedidos.updateMany(
  { estado_final: { $in: ["CANCELADO", "RECHAZADO"] }, analizado: false },
  { $set: { analizado: true, fecha_analisis: new Date() } }
);


// Pedidos en estado Cancelado y Rechazado se agregan al mismo reporte mensual (sin borrar los entregados con atrasoque ya estaban ahí)
// Función utilizada: aggregate() con $match para filtrar los documentos cancelados y rechazados y analizados, $project para evitar colisión de _id al mover, y $merge para insertar los documentos en la colección "analisis_mensual_2026_10".
db.cierre_mensual_pedidos.aggregate([
  { $match: { estado_final: { $in: ["CANCELADO", "RECHAZADO"] }, analizado: true } },
  { $project: { _id: 0 } },
  { $merge: { into: "analisis_mensual_2026_10" } }
]);



//*** CONSULTAS DE REPORTES GENERADOS ***/
// 1. Seleccionar la base de datos
//use logistica_db

// 2. Listar todas las colecciones creadas para comprobar sus nombres
//show collections

// 3. Consultar el reporte de incidencias y atrasos
db.analisis_mensual_2026_10.find({}, { _id: 0 }).pretty()

// 4. Contar cuántos casos quedaron en el reporte de incidencias
db.analisis_mensual_2026_10.countDocuments()

// 5. Consultar el reporte de entregas exitosas (tempranas o a tiempo)
db.analisis_entregas_exitosas_2026_10.find({}, { _id: 0 }).pretty()

// 6. Contar cuántas entregas exitosas se registraron
db.analisis_entregas_exitosas_2026_10.countDocuments()