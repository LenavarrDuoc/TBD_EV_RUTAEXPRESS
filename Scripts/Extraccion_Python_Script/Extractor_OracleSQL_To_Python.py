import pandas as pd
from sqlalchemy import create_engine
from pymongo import MongoClient

# ==========================================
# 1. EXTRACCIÓN (Conexión a Oracle en Docker)
# ==========================================
# Usuario: system | Pass: DuocAdmin2026 | Puerto: 1521 | Servicio: XEPDB1
engine = create_engine('oracle+oracledb://system:DuocAdmin2026@localhost:1521/?service_name=XEPDB1')

# Extraemos el contenido de las tablas generadas por tus procedures
query_entregados = "SELECT * FROM REP_PEDIDOS_ENTREGADOS"
query_cancelados = "SELECT * FROM REP_PEDIDOS_CANCELADOS"
query_rechazados = "SELECT * FROM REP_PEDIDOS_RECHAZADOS"

# Leemos los datos hacia DataFrames de Pandas
df_entregados = pd.read_sql(query_entregados, con=engine)
df_cancelados = pd.read_sql(query_cancelados, con=engine)
df_rechazados = pd.read_sql(query_rechazados, con=engine)

# ==========================================
# 2. TRANSFORMACIÓN (Unión y Nuevos Atributos)
# ==========================================
# Agregamos el origen para identificar de dónde vino la data
df_entregados['estado_final'] = 'ENTREGADO'
df_cancelados['estado_final'] = 'CANCELADO'
df_rechazados['estado_final'] = 'RECHAZADO'

# Concatenamos (apilamos) los 3 DataFrames uno debajo del otro.
# Ignore_index=True es un atributo propio de la función .concat de Pandas para ignorar el index que cada dato trae y reindexar nuevamente en secuencia los datos del DataFrame resultante.
df_consolidado = pd.concat([df_entregados, df_cancelados, df_rechazados], ignore_index=True)

# Agregamos el atributo adicional
df_consolidado['analizado'] = False  

# Construimos la lista de documentos excluyendo las llaves con valores nulos (NaN)
datos_mongo = []
for registro in df_consolidado.to_dict(orient='records'): #orient='records' es opción de atributo de .to_dict que genera una lista de diccionarios, donde cada diccionario representa un registro del DataFrame.
    # Conserva la llave solo si el valor no es nulo, demostrando el esquema dinámico
    documento_limpio = {llave: valor for llave, valor in registro.items() if pd.notnull(valor)}
    datos_mongo.append(documento_limpio)

# ==========================================
# 3. CARGA (Conexión a MongoDB en Docker)
# ==========================================
# Conexión directa al puerto 27017 (sin auth según la configuración de tu contenedor)
mongo_client = MongoClient('mongodb://localhost:27017/')
mongo_db = mongo_client['logistica_db'] # Nombre de la base de datos a discreción.
coleccion_destino = mongo_db['cierre_mensual_pedidos'] # Nombre de la colección a discreción.

# Inserción de los documentos
if datos_mongo:
    resultado = coleccion_destino.insert_many(datos_mongo)
    print(f"Éxito: Se consolidaron {len(resultado.inserted_ids)} pedidos en MongoDB.")
else:
    print("Las tablas de reportes de Oracle están vacías. No hay datos para consolidar.")