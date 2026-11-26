#Extractor de reporte de análisis de entregas exitosas y con atraso, a partir de la colección "cierre_mensual_pedidos" y "entregas_exitosas" en MongoDB.
#EL script extrae en .pdf, en .csv y en .json los reportes de entregas exitosas y con atraso, para el mes analizado.

import json
import pandas as pd
from datetime import datetime, timezone
from pymongo import MongoClient
from fpdf import FPDF

# ==============================================================================
# CONFIGURACIÓN DE CONEXIÓN Y COLECCIONES
# ==============================================================================
client = MongoClient("mongodb://localhost:27017/")
db = client["logistica_db"]
col_operativa = db["cierre_mensual_pedidos"]

# Determinar dinámicamente el mes analizado a partir del primer documento
muestra = col_operativa.find_one()
if not muestra:
    raise ValueError("La colección 'cierre_mensual_pedidos' está vacía. Ejecuta primero el ETL desde Oracle.")

mes_analizado = muestra["fecha_recepcion"].strftime("%Y_%m")

# Colección 1: Incidencias (Entregados con atraso + Cancelados + Rechazados)
nombre_col_incidencias = f"analisis_mensual_{mes_analizado}"
col_incidencias = db[nombre_col_incidencias]
col_incidencias.delete_many({})

# Colección 2: Entregas exitosas (Entregados tempranos o a tiempo)
nombre_col_exitosas = f"analisis_entregas_exitosas_{mes_analizado}"
col_exitosas = db[nombre_col_exitosas]
col_exitosas.delete_many({})

# ==============================================================================
# PASO 1 y 2: Contabilizar estados y calcular porcentajes sobre el total
# ==============================================================================
total_pedidos = col_operativa.count_documents({})
conteo_entregados = col_operativa.count_documents({"estado_final": "ENTREGADO"})
conteo_cancelados = col_operativa.count_documents({"estado_final": "CANCELADO"})
conteo_rechazados = col_operativa.count_documents({"estado_final": "RECHAZADO"})

pct_entregados = round((conteo_entregados / total_pedidos) * 100, 2) if total_pedidos else 0
pct_cancelados = round((conteo_cancelados / total_pedidos) * 100, 2) if total_pedidos else 0
pct_rechazados = round((conteo_rechazados / total_pedidos) * 100, 2) if total_pedidos else 0

print(f"=== RESUMEN GENERAL ({mes_analizado}) ===")
print(f"Total: {total_pedidos} | Entregados: {conteo_entregados} ({pct_entregados}%) | "
      f"Cancelados: {conteo_cancelados} ({pct_cancelados}%) | Rechazados: {conteo_rechazados} ({pct_rechazados}%)")

# ==============================================================================
# PASO 3: Analizar fechas de entrega (Tempranas, A tiempo, Tardías)
# ==============================================================================
entregas_tempranas = col_operativa.count_documents({
    "estado_final": "ENTREGADO",
    "$expr": {"$lt": ["$fecha_entrega", "$fecha_comprometida"]}
})
entregas_a_tiempo = col_operativa.count_documents({
    "estado_final": "ENTREGADO",
    "$expr": {"$eq": ["$fecha_entrega", "$fecha_comprometida"]}
})
entregas_tardias = col_operativa.count_documents({
    "estado_final": "ENTREGADO",
    "$expr": {"$gt": ["$fecha_entrega", "$fecha_comprometida"]}
})

print(f"Entregas -> Tempranas: {entregas_tempranas} | A tiempo: {entregas_a_tiempo} | Tardías: {entregas_tardias}")

# ==============================================================================
# PASO 4: Update analizado=True a ENTREGADO y bifurcar hacia los 2 reportes
# ==============================================================================
fecha_analisis_actual = datetime.now(timezone.utc)

col_operativa.update_many(
    {"estado_final": "ENTREGADO", "analizado": False},
    {"$set": {"analizado": True, "fecha_analisis": fecha_analisis_actual}}
)

# 4.1 Entregados CON ATRASO -> van al reporte principal de incidencias
docs_entregados_atrasados = list(col_operativa.find({
    "estado_final": "ENTREGADO",
    "analizado": True,
    "$expr": {"$gt": ["$fecha_entrega", "$fecha_comprometida"]}
}, {"_id": 0}))

if docs_entregados_atrasados:
    col_incidencias.insert_many(docs_entregados_atrasados)

# 4.2 Entregados TEMPRANOS O A TIEMPO -> van al reporte de entregas exitosas
docs_entregados_exitosos = list(col_operativa.find({
    "estado_final": "ENTREGADO",
    "analizado": True,
    "$expr": {"$lte": ["$fecha_entrega", "$fecha_comprometida"]}
}, {"_id": 0}))

if docs_entregados_exitosos:
    col_exitosas.insert_many(docs_entregados_exitosos)

print(f"Bifurcación -> {len(docs_entregados_atrasados)} atrasados a '{nombre_col_incidencias}' | "
      f"{len(docs_entregados_exitosos)} exitosos a '{nombre_col_exitosas}'.")

# ==============================================================================
# PASO 5: Eliminar los pedidos ENTREGADO ya analizados de la colección operativa
# ==============================================================================
res_delete = col_operativa.delete_many({"estado_final": "ENTREGADO", "analizado": True})
print(f"Depuración: Se eliminaron {res_delete.deleted_count} pedidos ENTREGADO de la colección operativa.")

# ==============================================================================
# PASO 6: Analizar frecuencia de motivos de rechazo y cancelación (data reducida)
# ==============================================================================
pipeline_incidencias = [
    {"$match": {"estado_final": {"$in": ["CANCELADO", "RECHAZADO"]}}},
    {"$group": {
        "_id": {
            "estado": "$estado_final",
            "motivo": {"$ifNull": ["$motivo_rechazo", "$motivo_cancelacion"]}
        },
        "cantidad": {"$sum": 1}
    }}
]
incidencias = list(col_operativa.aggregate(pipeline_incidencias))

print("\n=== FRECUENCIA DE INCIDENCIAS ===")
for inc in incidencias:
    print(f"Estado: {inc['_id']['estado']} | Motivo: {inc['_id']['motivo']} | Cantidad: {inc['cantidad']}")

# ==============================================================================
# PASO 7: Update analizado=True a CANCELADO y RECHAZADO y agregar al reporte
# ==============================================================================
col_operativa.update_many(
    {"estado_final": {"$in": ["CANCELADO", "RECHAZADO"]}, "analizado": False},
    {"$set": {"analizado": True, "fecha_analisis": fecha_analisis_actual}}
)

docs_incidencias = list(col_operativa.find(
    {"estado_final": {"$in": ["CANCELADO", "RECHAZADO"]}, "analizado": True},
    {"_id": 0}
))
if docs_incidencias:
    col_incidencias.insert_many(docs_incidencias)

print(f"\nTotales finales en MongoDB:")
print(f" - {nombre_col_incidencias}: {col_incidencias.count_documents({})} registros.")
print(f" - {nombre_col_exitosas}: {col_exitosas.count_documents({})} registros.")

# ==============================================================================
# PASO 8: Exportar AMBOS reportes mensuales a .JSON, .CSV y .PDF
# ==============================================================================
def exportar_reporte_completo(registros, prefijo_archivo, titulo_pdf, incluir_metricas_generales=False):
    # 8.1 Exportar a JSON
    archivo_json = f"{prefijo_archivo}_{mes_analizado}.json"
    with open(archivo_json, "w", encoding="utf-8") as f:
        json.dump(registros, f, indent=4, default=str, ensure_ascii=False)

    # 8.2 Exportar a CSV
    archivo_csv = f"{prefijo_archivo}_{mes_analizado}.csv"
    df_temp = pd.DataFrame(registros)
    df_temp.to_csv(archivo_csv, index=False, encoding="utf-8-sig")

    # 8.3 Exportar a PDF
    archivo_pdf = f"{prefijo_archivo}_{mes_analizado}.pdf"
    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 15)
    pdf.cell(0, 10, f"{titulo_pdf} ({mes_analizado})", new_x="LMARGIN", new_y="NEXT")

    pdf.set_font("Helvetica", "", 10)
    pdf.cell(0, 6, f"Fecha de generacion: {fecha_analisis_actual.strftime('%Y-%m-%d %H:%M:%S UTC')}", new_x="LMARGIN", new_y="NEXT")
    pdf.cell(0, 6, f"Total registros en este reporte: {len(registros)}", new_x="LMARGIN", new_y="NEXT")
    pdf.ln(4)

    if incluir_metricas_generales:
        pdf.set_font("Helvetica", "B", 11)
        pdf.cell(0, 7, "Resumen Global del Periodo:", new_x="LMARGIN", new_y="NEXT")
        pdf.set_font("Helvetica", "", 10)
        pdf.cell(0, 6, f"- Total Evaluados: {total_pedidos} | Entregados: {conteo_entregados} ({pct_entregados}%) | "
                       f"Cancelados: {conteo_cancelados} ({pct_cancelados}%) | Rechazados: {conteo_rechazados} ({pct_rechazados}%)",
                 new_x="LMARGIN", new_y="NEXT")
        pdf.cell(0, 6, f"- Cumplimiento Entregados -> Tempranas: {entregas_tempranas} | A tiempo: {entregas_a_tiempo} | Tardias: {entregas_tardias}",
                 new_x="LMARGIN", new_y="NEXT")
        for inc in incidencias:
            pdf.cell(0, 6, f"- Incidencia [{inc['_id']['estado']}]: {inc['_id']['motivo']} ({inc['cantidad']} casos)",
                     new_x="LMARGIN", new_y="NEXT")
        pdf.ln(4)

    # Tabla de registros
    pdf.set_font("Helvetica", "B", 11)
    pdf.cell(0, 7, "Detalle de Pedidos:", new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", "B", 9)
    pdf.cell(25, 7, "ID Pedido", border=1)
    pdf.cell(35, 7, "Estado", border=1)
    pdf.cell(30, 7, "Analizado", border=1)
    pdf.cell(100, 7, "Detalle / Motivo / Receptor", border=1, new_x="LMARGIN", new_y="NEXT")

    pdf.set_font("Helvetica", "", 8)
    for doc in registros:
        detalle = (doc.get("motivo_rechazo")
                   or doc.get("motivo_cancelacion")
                   or f"Recibido por: {doc.get('recibido_por', 'N/A')}")
        pdf.cell(25, 6, str(doc.get("id_pedido", "")), border=1)
        pdf.cell(35, 6, str(doc.get("estado_final", "")), border=1)
        pdf.cell(30, 6, str(doc.get("analizado", "")), border=1)
        pdf.cell(100, 6, str(detalle)[:55], border=1, new_x="LMARGIN", new_y="NEXT")

    pdf.output(archivo_pdf)
    print(f"\nArchivos exportados para '{titulo_pdf}':\n - {archivo_json}\n - {archivo_csv}\n - {archivo_pdf}")

# Ejecutar exportación para ambos reportes
registros_incidencias = list(col_incidencias.find({}, {"_id": 0}))
registros_exitosos = list(col_exitosas.find({}, {"_id": 0}))

exportar_reporte_completo(
    registros_incidencias,
    "reporte_incidencias_y_atrasos",
    "Reporte Mensual de Incidencias y Atrasos",
    incluir_metricas_generales=True
)

exportar_reporte_completo(
    registros_exitosos,
    "reporte_entregas_exitosas",
    "Reporte Mensual de Entregas Exitosas",
    incluir_metricas_generales=False
)