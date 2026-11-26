"""Valida preguntas_prueba.jsonl contra filtros.schema.json y vocabulario_canonico.json.

Uso:
    pip install jsonschema
    python validar_dataset.py [preguntas_prueba.jsonl]

Úsalo cada vez que agregues o edites preguntas para no meter errores en el set de prueba.
"""
import json
import sys
from collections import Counter
from pathlib import Path

from jsonschema import Draft202012Validator

AQUI = Path(__file__).parent
dataset = Path(sys.argv[1]) if len(sys.argv) > 1 else AQUI / "preguntas_prueba.jsonl"

schema = json.loads((AQUI / "filtros.schema.json").read_text(encoding="utf-8"))
vocab = json.loads((AQUI / "vocabulario_canonico.json").read_text(encoding="utf-8"))
validador = Draft202012Validator(schema)

permitidos = {
    "categoria": set(vocab["categorias"]),
    "marca": set(vocab["marcas"]),
    "color": set(vocab["colores"]),
    "deporte": set(vocab["deportes"]),
    "talla": {t for k, v in vocab["tallas"].items() if not k.startswith("_") and isinstance(v, list) for t in v},
}
generos_ok = set(vocab["generos"]) | {None}

errores = []
ids = set()
tipos = Counter()

for n, linea in enumerate(dataset.read_text(encoding="utf-8").splitlines(), 1):
    if not linea.strip():
        continue
    item = json.loads(linea)
    pid = item.get("id", f"línea {n}")
    if pid in ids:
        errores.append(f"{pid}: id duplicado")
    ids.add(pid)
    tipos[item.get("tipo", "?")] += 1

    esp = item["esperado"]
    for e in validador.iter_errors(esp):
        errores.append(f"{pid}: schema -> {e.json_path}: {e.message}")

    for campo, valores_ok in permitidos.items():
        valores = list(esp.get(campo, []))
        if campo in esp.get("excluir", {}):
            valores += esp["excluir"][campo]
        for v in valores:
            if v not in valores_ok:
                errores.append(f"{pid}: '{v}' no está en el vocabulario de '{campo}'")

    if esp.get("genero") not in generos_ok:
        errores.append(f"{pid}: género '{esp.get('genero')}' no está en el vocabulario")

    if esp.get("intencion") == "fuera_de_alcance":
        vacio = all(not esp[c] for c in ("categoria", "marca", "color", "talla", "deporte", "texto_libre",
                                          "genero", "precio_min", "precio_max", "orden", "limite"))
        if not vacio:
            errores.append(f"{pid}: fuera_de_alcance debe tener todos los filtros vacíos")

    if esp.get("precio_min") is not None and esp.get("precio_max") is not None:
        if esp["precio_min"] > esp["precio_max"]:
            errores.append(f"{pid}: precio_min > precio_max")

print(f"Preguntas: {len(ids)}")
for t, c in sorted(tipos.items(), key=lambda x: -x[1]):
    print(f"  {t:<24}{c}")

if errores:
    print(f"\n{len(errores)} error(es):")
    for e in errores:
        print("  -", e)
    sys.exit(1)
print("\nOK: todo valida.")
