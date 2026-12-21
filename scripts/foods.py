#!/usr/bin/env python3
"""Builds Shared/Foods/foods.json, the bundled food list: TACO (+1 TBCA bean). With --personal, builds instead the
owner's branded foods, which stay out of the repository (server/README.md).

Usage: python3 scripts/foods.py [~/personal/lift] [--personal OUT.json]
--personal reads ROOT/mfp-export-2026-12-21/mfp-foods.json and the picks in ROOT/foods/brands.json, a list of
{"index": <in the export>, "brand", "name", "grams": <first serving, or null to read it>, "portions"}.
Output is a JSON array of Core's `Food`, as Swift's Codable encodes it (nil optionals left out).
"""
import argparse, json, os, re, unicodedata

REPO = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
OUT = os.path.join(REPO, "Shared", "Foods", "foods.json")

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("root", nargs="?", default="~/personal/lift")
parser.add_argument("--personal", metavar="OUT.json", help="write the personal foods there, outside the repository")
args = parser.parse_args()
ROOT = os.path.expanduser(args.root)
if args.personal:
    args.personal = os.path.realpath(os.path.expanduser(args.personal))
    if os.path.commonpath([REPO, args.personal]) == REPO:
        parser.error("--personal must be outside the repository")

TBCA_BEAN = "Feijão, preto, cozido (50% grão e 50% caldo), com óleo e cebola e alho, com sal"

# Household measures, most used first. Source: Pinheiro ABV et al., "Tabela para Avaliação de Consumo Alimentar
# em Medidas Caseiras", 5ª ed., 2004 (rounded). Keys are TACO names, or the bean's id.
P = lambda *pairs: [{"label": l, "grams": g} for l, g in pairs]
RICE = P(("1 colher de servir", 45), ("1 colher de sopa cheia", 25))
BEAN = P(("1 concha média", 140), ("1 colher de sopa", 17))
MILK = P(("1 copo (200 ml)", 200), ("1 xícara (240 ml)", 240))
EGG = P(("1 unidade", 50))
STEAK = P(("1 bife médio", 100))
HOUSEHOLD = {
    "Arroz, tipo 1, cozido": RICE, "Arroz, tipo 2, cozido": RICE, "Arroz, integral, cozido": RICE,
    "taco:feijao-preto-caseiro": BEAN, "Feijão, preto, cozido": BEAN, "Feijão, carioca, cozido": BEAN,
    "Pão, trigo, francês": P(("1 unidade", 50)),
    "Pão, trigo, forma, integral": P(("1 fatia", 25)),
    "Pão, de queijo, assado": P(("1 unidade média", 20)),
    "Ovo, de galinha, inteiro, cozido/10minutos": EGG, "Ovo, de galinha, inteiro, frito": EGG,
    "Ovo, de galinha, inteiro, cru": EGG,
    "Frango, peito, sem pele, grelhado": P(("1 filé médio", 100)),
    "Carne bovina, acém, moído, cozido": P(("1 colher de sopa cheia", 25)),
    "Carne bovina, contra-filé, sem gordura, grelhado": STEAK, "Carne bovina, patinho, sem gordura, grelhado": STEAK,
    "Batata, inglesa, cozida": P(("1 unidade média", 140)),
    "Batata, doce, cozida": P(("1 unidade média", 150)),
    "Banana, prata, crua": P(("1 unidade média", 55)),
    "Banana, nanica, crua": P(("1 unidade média", 85)),
    "Maçã, Fuji, com casca, crua": P(("1 unidade média", 130)),
    "Laranja, pêra, crua": P(("1 unidade média", 140)),
    "Mamão, Papaia, cru": P(("1/2 unidade", 150)),
    "Leite, de vaca, integral": MILK, "Leite, de vaca, desnatado, UHT": MILK,
    "Café, infusão 10%": P(("1 xícara de cafezinho", 50), ("1 xícara de chá", 180)),
    "Açúcar, refinado": P(("1 colher de chá", 5), ("1 colher de sopa", 15)),
    "Açúcar, cristal": P(("1 colher de chá", 5), ("1 colher de sopa", 15)),
    "Manteiga, com sal": P(("1 ponta de faca", 5), ("1 colher de sopa", 20)),
    "Margarina, com óleo hidrogenado, com sal (65% de lipídeos)": P(("1 ponta de faca", 5), ("1 colher de sopa", 20)),
    "Queijo, minas, frescal": P(("1 fatia média", 30)),
    "Queijo, mozarela": P(("1 fatia", 15)),
    "Queijo, prato": P(("1 fatia", 15)),
    "Queijo, requeijão, cremoso": P(("1 colher de sopa", 30)),
    "Queijo, parmesão": P(("1 colher de sopa (ralado)", 5)),
    "Presunto, sem capa de gordura": P(("1 fatia", 15)),
    "Farinha, de mandioca, torrada": P(("1 colher de sopa", 15)),
    "Alface, crespa, crua": P(("1 folha média", 10)), "Alface, lisa, crua": P(("1 folha média", 10)),
    "Tomate, com semente, cru": P(("1 fatia média", 15), ("1 unidade média", 100)),
    "Óleo, de soja": P(("1 colher de sopa", 8)),
    "Azeite, de oliva, extra virgem": P(("1 colher de sopa", 8)),
    "Aveia, flocos, crua": P(("1 colher de sopa", 15)),
    "Iogurte, natural": P(("1 pote", 170)),
}

def slug(name):
    ascii = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]+", "-", ascii).strip("-")


def macros(kcal, protein, carbs, fat, scale=1.0):
    return {k: round((v or 0) * scale, 1) for k, v in dict(kcal=kcal, protein=protein, carbs=carbs, fat=fat).items()}


def food(id, name, source, per100g, portions, brand=None):
    f = {"id": id, "name": name, "source": source, "per100g": per100g, "portions": portions}
    if brand:
        f["brand"] = brand
    return f


def serving_grams(text):
    """Grams (or ml) in a serving text: "50 gramas", "3 un (50g)", "12 g (1 colher de sopa)", "100 gram 1 pote"."""
    m = re.search(r"([\d.]+)\s*(g|gr|gram|grama|gramas|grams|ml)\b", text, re.I)
    return float(m.group(1)) if m else None


def table_foods():
    taco, seen = [], set()
    for row in json.load(open(os.path.join(ROOT, "foods", "taco.json"))):
        if row["kcal"] is None:
            continue
        if row["name"] == TBCA_BEAN:
            id, name = "taco:feijao-preto-caseiro", "Feijão preto caseiro (com caldo e óleo)"
        else:
            id, name = "taco:" + slug(row["name"]), row["name"]
        if id in seen:  # TACO lists "Batata, baroa, cozida" twice
            continue
        seen.add(id)
        portions = HOUSEHOLD.get(id) or HOUSEHOLD.get(row["name"]) or []
        taco.append(food(id, name, "table", macros(row["kcal"], row["protein"], row["carbs"], row["fat"]), portions))
    used = {k for k in HOUSEHOLD} - {f["name"] for f in taco} - {f["id"] for f in taco}
    assert not used, f"household portions for unknown foods: {used}"
    assert len(taco) == 545, len(taco)
    return taco


def personal_foods():
    mfp = json.load(open(os.path.join(ROOT, "mfp-export-2026-12-21", "mfp-foods.json")))
    brands = []
    for pick in json.load(open(os.path.join(ROOT, "foods", "brands.json"))):
        o = mfp[pick["index"]]
        grams = pick["grams"] or serving_grams(o["base_serving"])
        assert grams, f"no grams for {o['name']!r} ({o['base_serving']})"
        brands.append(food(f"mfp:{o['mfp_id']}", pick["name"], "label",
                           macros(o["kcal"], o["protein"], o["carbs"], o["fat"], 100 / grams), pick["portions"], pick["brand"]))
    return brands


foods = personal_foods() if args.personal else table_foods()
out_path = args.personal or OUT
assert len({f["id"] for f in foods}) == len(foods), "duplicate ids"

odd = []
for f in foods:
    n = f["per100g"]
    assert n["kcal"] >= 0 and min(n["protein"], n["carbs"], n["fat"]) >= 0, f
    atwater = 4 * n["protein"] + 4 * n["carbs"] + 9 * n["fat"]
    if n["kcal"] > 20 and abs(atwater - n["kcal"]) / n["kcal"] > 0.35:
        odd.append(f"  {f['id']:45} {f['name'][:45]:45} {n['kcal']:7.1f} kcal vs macros {atwater:6.1f}")

os.makedirs(os.path.dirname(out_path), exist_ok=True)
with open(out_path, "w") as out:
    json.dump(foods, out, ensure_ascii=False, indent=1)
    out.write("\n")
print(f"{len(foods)} foods; {sum(1 for f in foods if f['portions'])} with household portions -> {out_path}")
print(f"{len(odd)} with kcal far from 4P+4C+9F (alcohol, fiber, rounding):", *odd, sep="\n")
