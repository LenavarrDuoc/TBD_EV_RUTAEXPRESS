import json
import os
import pandas as pd
from datetime import datetime, timezone
from pymongo import MongoClient
from fpdf import FPDF

# ==============================================================================
# CONEXIÓN EN MODO SOLO LECTURA A REPORTES GENERADOS EN MONGODB
# ==============================================================================
client = MongoClient("mongodb://localhost:27017/")
db = client["logistica_db"]

# Detección dinámica del periodo analizado (YYYY_MM)
muestra = db["cierre_mensual_pedidos"].find_one({}, {"fecha_recepcion": 1})
if muestra and "fecha_recepcion" in muestra:
    mes_analizado = muestra["fecha_recepcion"].strftime("%Y_%m")
else:
    cols = sorted([
        c for c in db.list_collection_names()
        if c.startswith("analisis_mensual_") or c.startswith("analisis_entregas_exitosas_")
    ])
    if not cols:
        raise ValueError("No se encontraron datos ni reportes generados en 'logistica_db'.")
    mes_analizado = "_".join(cols[-1].split("_")[-2:])

col_incidencias = db[f"analisis_mensual_{mes_analizado}"]
col_exitosas = db[f"analisis_entregas_exitosas_{mes_analizado}"]

# Extraer los documentos ya procesados por tus comandos de mongosh
registros_incidencias = list(col_incidencias.find({}, {"_id": 0}))
registros_exitosos = list(col_exitosas.find({}, {"_id": 0}))

if not registros_incidencias and not registros_exitosos:
    raise ValueError(
        "Ambas colecciones de reporte están vacías. "
        "Ejecuta primero tu script CRUD en mongosh para generar los reportes."
    )

# Calcular métricas resumen directamente desde los reportes consolidados
total_exitosos = len(registros_exitosos)
total_incidencias = len(registros_incidencias)
total_general = total_exitosos + total_incidencias

conteo_atrasados = sum(1 for d in registros_incidencias if d.get("estado_final") == "ENTREGADO")
conteo_cancelados = sum(1 for d in registros_incidencias if d.get("estado_final") == "CANCELADO")
conteo_rechazados = sum(1 for d in registros_incidencias if d.get("estado_final") == "RECHAZADO")
total_entregados = total_exitosos + conteo_atrasados

pct_entregados = round((total_entregados / total_general) * 100, 2) if total_general else 0
pct_cancelados = round((conteo_cancelados / total_general) * 100, 2) if total_general else 0
pct_rechazados = round((conteo_rechazados / total_general) * 100, 2) if total_general else 0

fecha_generacion = datetime.now(timezone.utc)
carpeta_salida = os.path.join(os.path.dirname(os.path.abspath(__file__)), "reportes")
os.makedirs(carpeta_salida, exist_ok=True)


def exportar_reporte(registros, prefijo_archivo, titulo_pdf, incluir_resumen_global=False):
    # 1. Exportar a JSON
    ruta_json = os.path.join(carpeta_salida, f"{prefijo_archivo}_{mes_analizado}.json")
    with open(ruta_json, "w", encoding="utf-8") as f:
        json.dump(registros, f, indent=4, default=str, ensure_ascii=False)

    # 2. Exportar a CSV
    ruta_csv = os.path.join(carpeta_salida, f"{prefijo_archivo}_{mes_analizado}.csv")
    pd.DataFrame(registros).to_csv(ruta_csv, index=False, encoding="utf-8-sig")

    # 3. Exportar a PDF
    ruta_pdf = os.path.join(carpeta_salida, f"{prefijo_archivo}_{mes_analizado}.pdf")
    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 15)
    pdf.cell(0, 10, f"{titulo_pdf} ({mes_analizado})", new_x="LMARGIN", new_y="NEXT")

    pdf.set_font("Helvetica", "", 10)
    pdf.cell(0, 6, f"Fecha de exportacion: {fecha_generacion.strftime('%Y-%m-%d %H:%M:%S UTC')}", new_x="LMARGIN", new_y="NEXT")
    pdf.cell(0, 6, f"Registros incluidos en este reporte: {len(registros)}", new_x="LMARGIN", new_y="NEXT")
    pdf.ln(4)

    if incluir_resumen_global:
        pdf.set_font("Helvetica", "B", 11)
        pdf.cell(0, 7, "Resumen Ejecutivo Consolidado:", new_x="LMARGIN", new_y="NEXT")
        pdf.set_font("Helvetica", "", 10)
        pdf.cell(
            0, 6,
            f"- Total Pedidos Evaluados: {total_general} | Entregados: {total_entregados} ({pct_entregados}%) | "
            f"Cancelados: {conteo_cancelados} ({pct_cancelados}%) | Rechazados: {conteo_rechazados} ({pct_rechazados}%)",
            new_x="LMARGIN", new_y="NEXT"
        )
        pdf.cell(
            0, 6,
            f"- Desglose Entregados -> Exitosos (Tempranos/A tiempo): {total_exitosos} | Con Atraso: {conteo_atrasados}",
            new_x="LMARGIN", new_y="NEXT"
        )
        pdf.ln(4)

    pdf.set_font("Helvetica", "B", 11)
    pdf.cell(0, 7, "Detalle de Documentos:", new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", "B", 9)
    pdf.cell(25, 7, "ID Pedido", border=1)
    pdf.cell(35, 7, "Estado", border=1)
    pdf.cell(30, 7, "Analizado", border=1)
    pdf.cell(100, 7, "Detalle / Motivo / Receptor", border=1, new_x="LMARGIN", new_y="NEXT")

    pdf.set_font("Helvetica", "", 8)
    for doc in registros:
        detalle = (
            doc.get("motivo_rechazo")
            or doc.get("motivo_cancelacion")
            or f"Recibido por: {doc.get('recibido_por', 'N/A')}"
        )
        pdf.cell(25, 6, str(doc.get("id_pedido", "")), border=1)
        pdf.cell(35, 6, str(doc.get("estado_final", "")), border=1)
        pdf.cell(30, 6, str(doc.get("analizado", "")), border=1)
        pdf.cell(100, 6, str(detalle)[:55], border=1, new_x="LMARGIN", new_y="NEXT")

    pdf.output(ruta_pdf)
    print(f"Exportado '{titulo_pdf}' ({len(registros)} registros) en carpeta 'reportes/'.")


exportar_reporte(
    registros_incidencias,
    "reporte_incidencias_y_atrasos",
    "Reporte Mensual de Incidencias y Atrasos",
    incluir_resumen_global=True
)

exportar_reporte(
    registros_exitosos,
    "reporte_entregas_exitosas",
    "Reporte Mensual de Entregas Exitosas",
    incluir_resumen_global=False
)