"""POST /<secret>/food/estimate: Claude looks at a photo or a description of a meal and says what it is and how much.

The bundled food list (Shared/Foods/foods.json), plus the owner's own foods when the server has them, goes along as a
catalog; when Claude names a catalog id, the server puts the catalog's numbers in place of Claude's. Only the standard library.
"""

import base64
import binascii
import json
import os
import urllib.error
import urllib.request

API = "https://api.anthropic.com/v1/messages"
# Opus 5.5 reads photos well even at low effort, which keeps it quick; FOOD_MODEL overrides it.
DEFAULT_MODEL = "claude-opus-5-5"
MAX_IMAGE = 5_000_000  # base64 characters, about 3.7 MB of JPEG; the API takes up to 5 MB per image
MAX_REQUEST = 6_000_000
TIMEOUT = 30
NUTRIENTS = ("kcal", "protein", "carbs", "fat")
MEALS = {"breakfast": "café da manhã", "lunch": "almoço", "snack": "lanche", "dinner": "jantar"}
DEFAULT_FOODS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Shared", "Foods", "foods.json")

INSTRUCTIONS = """Você estima refeições para um app de contagem de calorias de um brasileiro.
Recebe uma foto de prato e/ou uma descrição. Identifique cada alimento como é comido no Brasil e estime quantos gramas foram comidos, usando medidas caseiras (concha, colher de servir, colher de sopa, unidade, fatia, copo) e o tamanho do prato e dos talheres na foto.

O estilo do usuário é comida caseira: arroz branco, feijão preto com caldo feito com óleo, frango grelhado, farofa Yoki, pão francês, ovos, whey.

Regras:
- Um item por alimento. Nomes em português, curtos: "Feijão preto com caldo", "Arroz branco".
- `match`: o id do catálogo abaixo quando for o mesmo alimento. Prefira os itens de marca do usuário (ids "mfp:") e, para feijão caseiro, "taco:feijao-preto-caseiro". Só use ids que existem no catálogo; sem item equivalente, deixe sem `match`.
- `per100g`: kcal, proteína, carboidrato e gordura por 100 g. Com `match`, pode copiar os números do catálogo; sem `match`, estime pelos valores da TACO para o alimento como foi preparado.
- `portion`: a medida caseira que você viu ou que foi descrita ("1 concha", "2 colheres de servir"), quando houver.
- `confidence`: de 0 a 1, o quanto você tem certeza do alimento e da quantidade.
- `note`: uma frase curta só quando algo importa para o total (óleo ou manteiga escondidos, porção incerta, item coberto). Senão, omita.
- Se a descrição der quantidades, use-as."""

SCHEMA = {
    "type": "object",
    "properties": {
        "items": {"type": "array", "items": {
            "type": "object",
            "properties": {
                "name": {"type": "string"},
                "grams": {"type": "number"},
                "portion": {"type": "string"},
                "per100g": {"type": "object", "properties": {k: {"type": "number"} for k in NUTRIENTS},
                            "required": list(NUTRIENTS), "additionalProperties": False},
                "match": {"type": "string"},
                "confidence": {"type": "number"},
            },
            "required": ["name", "grams", "per100g", "confidence"],
            "additionalProperties": False}},
        "note": {"type": "string"},
    },
    "required": ["items"],
    "additionalProperties": False,
}


def load_foods(path):
    """{id: food} from the bundled list; empty when the file isn't there yet."""
    try:
        with open(path, encoding="utf-8") as f:
            return {food["id"]: food for food in json.load(f)}
    except FileNotFoundError:
        print("no food list at", path, flush=True)
        return {}


def catalog(foods):
    """One line per food, sorted so the cached prefix never changes between requests."""
    def number(x):
        return f"{x:.1f}".removesuffix(".0")

    lines = ["id | nome | marca | kcal/P/C/G por 100 g | porções"]
    for id_, food in sorted(foods.items()):
        per = food["per100g"]
        portions = "; ".join(f"{p['label']}={number(p['grams'])}g" for p in food.get("portions", []))
        lines.append(f"{id_} | {food['name']} | {food.get('brand') or '-'} | "
                     f"{'/'.join(number(per[k]) for k in NUTRIENTS)} | {portions or '-'}")
    return "\n".join(lines)


def request(model, catalog_text, text, image, meal):
    """The Messages API body."""
    content = []
    if image:
        content.append({"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": image}})
    words = [f"Refeição: {MEALS[meal]}." if meal else "", f"Descrição: {text}" if text else "Estime o que há no prato."]
    content.append({"type": "text", "text": "\n".join(w for w in words if w)})
    body = {
        "model": model,
        "max_tokens": 16000,
        "system": [{"type": "text", "text": INSTRUCTIONS},
                   {"type": "text", "text": "Catálogo:\n" + catalog_text, "cache_control": {"type": "ephemeral"}}],
        "messages": [{"role": "user", "content": content}],
        "output_config": {"effort": "low", "format": {"type": "json_schema", "schema": SCHEMA}},
    }
    if model == DEFAULT_MODEL:
        body["fallbacks"] = "default"  # a false refusal is retried on another model instead of failing
    return body


def post(body, key):
    """Calls the API; raises OSError or ValueError when it fails."""
    headers = {"content-type": "application/json", "x-api-key": key, "anthropic-version": "2026-10-21"}
    if "fallbacks" in body:
        headers["anthropic-beta"] = "server-side-fallback-2026-07-01"
    req = urllib.request.Request(API, json.dumps(body).encode(), headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as response:
            return json.load(response)
    except urllib.error.HTTPError as e:
        print("food estimate: API answered", e.code, e.read(500).decode(errors="replace"), flush=True)
        raise


def clamp(x, low, high):
    return min(max(float(x), low), high)


def clean(answer, foods):
    """The model's answer as a FoodEstimate: catalog numbers win, unknown ids go, numbers kept in range."""
    items = []
    for item in answer["items"]:
        food = foods.get(item.get("match"))
        per = (food or item)["per100g"]
        out = {"name": str(item["name"]), "grams": clamp(item["grams"], 1, 3000),
               "per100g": {k: max(float(per[k]), 0.0) for k in NUTRIENTS},
               "confidence": clamp(item["confidence"], 0, 1)}
        if item.get("portion"):
            out["portion"] = str(item["portion"])
        if food:
            out["match"] = item["match"]
        items.append(out)
    result = {"items": items}
    if answer.get("note"):
        result["note"] = str(answer["note"])
    return result


def make_estimator(foods, key, model=DEFAULT_MODEL, call=post):
    """estimate(body bytes, the owner's foods by id) -> (HTTP status, JSON object)."""
    def estimate(raw, mine={}):
        if not key:
            return 503, {"error": "ANTHROPIC_API_KEY is not set"}
        try:
            data = json.loads(raw)
        except ValueError:
            return 400, {"error": "not JSON"}
        if not isinstance(data, dict):
            return 400, {"error": "not an object"}
        text, image, meal = data.get("text"), data.get("image"), data.get("meal")
        text = text.strip() if isinstance(text, str) else text
        if text is not None and not isinstance(text, str) or image is not None and not isinstance(image, str):
            return 400, {"error": "text and image must be strings"}
        if not text and not image:
            return 400, {"error": "send text or image"}
        if meal is not None and meal not in MEALS:
            return 400, {"error": "meal must be breakfast, lunch, snack or dinner"}
        if image:
            if len(image) > MAX_IMAGE:
                return 400, {"error": "image over 5 MB"}
            try:
                if not base64.b64decode(image[:8], validate=True).startswith(b"\xff\xd8"):
                    return 400, {"error": "image must be a JPEG"}
                base64.b64decode(image, validate=True)
            except (binascii.Error, ValueError):
                return 400, {"error": "image must be base64"}
        known = {**foods, **mine}
        try:
            response = call(request(model, catalog(known), text, image, meal), key)
            if response.get("stop_reason") != "end_turn":
                print("food estimate: stopped by", response.get("stop_reason"), flush=True)
                return 502, {"error": "no estimate"}
            answer = json.loads(next(b["text"] for b in response["content"] if b["type"] == "text"))
            return 200, clean(answer, known)
        except (OSError, ValueError, KeyError, TypeError, StopIteration) as e:
            print("food estimate failed:", type(e).__name__, flush=True)
            return 502, {"error": "estimate failed"}

    return estimate
