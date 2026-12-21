#!/usr/bin/env python3
"""Builds Shared/Foods/foods.json, the bundled food list: TACO (+1 TBCA bean) and the branded foods the user eats.

Usage: python3 scripts/foods.py [~/personal/lift]
Output is a JSON array of Core's `Food`, as Swift's Codable encodes it (nil optionals left out).
"""
import json, os, re, sys, unicodedata

ROOT = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/personal/lift")
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Shared", "Foods", "foods.json")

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

# Branded foods: mfp-foods.json index (the same picks as foods/marcas.py) -> brand, name, grams of the first
# serving (None: read from the serving text), household portions (usual first). Drinks: ml counted as g.
# Guessed weights, where MyFitnessPal gives no grams:
#   13 mortadela "1 peace" = 15 g (one thin slice; 41 kcal fits ~270 kcal/100 g)
#   19 Nescau "2 cl" = 20 g (2 colheres de sopa, as on the Nescau label)
#   21 Vigor requeijão "1 c de sopa" = 30 g
#   33 Val ketchup "1 colher de sopa" = 15 g
#   43 Sadia peito de peru "3 Fatias" = 40 g
#   68 Big Mac "1 Container" = 219 g (McDonald's nutrition table)
#   89 Nescafé "1 vaso peq." = 100 ml of prepared coffee
#   103 Panco bisnaguinha "2.5 un" = 50 g (20 g each, the Panco label)
# Portions also guessed from the usual package: Pão de forma Premium 25 g a slice, a can of soda 350 ml.
BRANDS = [
    (2, "Yoki", "Farofa pronta", None, []),
    (5, "Hellmann's", "Maionese", None, P(("1 colher de sopa", 12))),
    (6, "Panco", "Pão de forma Premium", None, P(("1 fatia", 25))),
    (8, "Growth", "Whey concentrado chocolate", None, P(("1 scoop", 30))),
    (13, "Sauels", "Mortadela", 15, P(("1 fatia", 15))),
    (14, "Glória", "Leite em pó desnatado instantâneo", None, []),
    (18, "Italac", "Leite integral", None, P(("1 copo (200 ml)", 200))),
    (19, "Nestlé", "Nescau", 20, P(("1 colher de sopa", 10))),
    (21, "Vigor", "Requeijão", 30, P(("1 colher de sopa", 30))),
    (23, "Bem Brasil", "Batata pré-frita tradicional", None, P(("12 unidades", 85))),
    (25, "Seara", "Presunto Levíssimo", None, []),
    (31, "Elma Chips", "Ovinhos de amendoim", None, []),
    (33, "Val", "Ketchup", 15, P(("1 colher de sopa", 15))),
    (37, "Vigor", "Iogurte grego tradicional", None, P(("1 pote", 100))),
    (39, "Vigor", "Iogurte grego zero gordura", None, P(("1 pote", 100))),
    (41, "Parmézzo", "Queijo ralado", None, []),
    (43, "Sadia", "Peito de peru defumado", 40, P(("1 fatia", 13))),
    (44, "Pepsi", "Pepsi", None, P(("1 lata", 350))),
    (45, "Coca-Cola", "Coca-Cola", None, P(("1 copo", 250), ("1 lata", 350))),
    (51, "Sadia", "Lasanha à bolonhesa", None, P(("1 embalagem", 600))),
    (58, "Qualitá", "Pão de queijo coquetel", None, P(("1 unidade", 16.7))),
    (61, "Aurora", "Hambúrguer Faroeste", None, []),
    (62, "Aurora", "Presunto", None, P(("1 fatia", 20))),
    (63, "Aurora", "Hambúrguer", None, P(("1 unidade", 80))),
    (65, "Poços de Caldas", "Requeijão cremoso tradicional", None, P(("1 colher de sopa", 30))),
    (68, "McDonald's", "Big Mac", 219, P(("1 sanduíche", 219))),
    (70, "Santa Helena", "Paçoquita mini", None, P(("1 unidade", 15))),
    (71, "Seara", "Filé de peito de frango", None, []),
    (75, "Perdigão", "Peito de peru defumado light", None, P(("1 fatia", 25))),
    (76, "Mayara", "Pizza dois queijos", None, []),
    (84, "Kisabor", "Farofa pronta de mandioca temperada", None, P(("1 colher de sopa", 35))),
    (88, "Carrefour Viver", "Aveia em flocos", None, []),
    (89, "Nescafé", "Café solúvel preparado", 100, P(("1 xícara pequena", 100))),
    (90, "BetterPB", "Pasta de amendoim em pó", None, []),
    (92, "Panco", "Ziss biscoito recheado de chocolate", None, P(("1 unidade", 10))),
    (97, "Italac", "Leite UHT desnatado", None, P(("1 copo (200 ml)", 200))),
    (99, "Nestlé", "Nescau em pó", None, P(("1 colher de sopa", 10))),
    (102, "Lacta", "Ovo de Páscoa Bis", None, []),
    (103, "Panco", "Bisnaguinha", 50, P(("1 unidade", 20))),
    (108, "Lobitos", "Salgadinho", None, []),
    (114, "Catupiry", "Requeijão light", None, P(("1 colher de sopa", 30))),
    (115, "Galvani", "Paçoca de amendoim", None, []),
]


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

mfp = json.load(open(os.path.join(ROOT, "mfp-export-2026-12-21", "mfp-foods.json")))
brands = []
for index, brand, name, grams, portions in BRANDS:
    o = mfp[index]
    grams = grams or serving_grams(o["base_serving"])
    assert grams, f"no grams for {o['name']!r} ({o['base_serving']})"
    brands.append(food(f"mfp:{o['mfp_id']}", name, "label",
                       macros(o["kcal"], o["protein"], o["carbs"], o["fat"], 100 / grams), portions, brand))

foods = taco + brands
used = {k for k in HOUSEHOLD} - {f["name"] for f in taco} - {f["id"] for f in taco}
assert not used, f"household portions for unknown foods: {used}"
assert len(taco) == 545 and len(brands) == 42, (len(taco), len(brands))
assert len({f["id"] for f in foods}) == len(foods), "duplicate ids"

odd = []
for f in foods:
    n = f["per100g"]
    assert n["kcal"] >= 0 and min(n["protein"], n["carbs"], n["fat"]) >= 0, f
    atwater = 4 * n["protein"] + 4 * n["carbs"] + 9 * n["fat"]
    if n["kcal"] > 20 and abs(atwater - n["kcal"]) / n["kcal"] > 0.35:
        odd.append(f"  {f['id']:45} {f['name'][:45]:45} {n['kcal']:7.1f} kcal vs macros {atwater:6.1f}")

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w") as out:
    json.dump(foods, out, ensure_ascii=False, indent=1)
    out.write("\n")
print(f"{len(foods)} foods: {len(taco)} table, {len(brands)} label; "
      f"{sum(1 for f in foods if f['portions'])} with household portions -> {os.path.normpath(OUT)}")
print(f"{len(odd)} with kcal far from 4P+4C+9F (alcohol, fiber, rounding):", *odd, sep="\n")
