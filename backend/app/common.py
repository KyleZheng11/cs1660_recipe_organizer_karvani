"""Shared helpers for the RecipeBox Lambda functions."""
import base64
import hashlib
import json
import os
import time
import traceback
import uuid
from decimal import Decimal

CUISINES = [
    "American", "Chinese", "French", "Greek", "Indian", "Italian", "Japanese",
    "Korean", "Mediterranean", "Mexican", "Middle Eastern", "Spanish", "Thai",
    "Vietnamese", "Other",
]
DIFFICULTIES = ["Easy", "Medium", "Hard"]
MAX_ITEMS = 50 # max ingredients and steps 
MAX_RECIPE_BYTES = 20_000
SUMMARY_MAX_CHARS = 300

_clients = {} # AWS clients and resouces


# ---------------------------------------------------------------- AWS clients
# simplifies boto3 setup for other files to call 
def _aws(kind, name):
    import boto3  # imported lazily so the unit tests run without boto3

    key = (kind, name)
    if key not in _clients:            # check whether AWS connection already created 
        factory = boto3.resource if kind == "resource" else boto3.client
        _clients[key] = factory(name)  # create the AWS connection and save in the dict
    return _clients[key]               # reuse cached connection 


def table(): # connect to table as specified in env vars
    return _aws("resource", "dynamodb").Table(os.environ["TABLE_NAME"])


def s3():
    return _aws("client", "s3")


def events():
    return _aws("client", "events")


def bedrock():
    return _aws("client", "bedrock-runtime")


def error_code(exc): # extract AWS error code from exception
    return getattr(exc, "response", {}).get("Error", {}).get("Code")


# ------------------------------------------------------------ HTTP / errors
class ApiError(Exception):            # for consistent HTTP error reporting
    def __init__(self, status, code): #  handle funct can turn this into HTTP response
        super().__init__(code)
        self.status = status
        self.code = code


# handling Decimals from DynamoDB, similar to assignment 3
def _json_default(value):
    if isinstance(value, Decimal):
        return int(value) if value == value.to_integral_value() else float(value)
    raise TypeError(f"not serializable: {type(value)}")


# create HTTP response that Lambda function returns to API Gateway
def respond(status, body=None): # optional body
    response = {"statusCode": status, "headers": {"Content-Type": "application/json"}}
    if body is not None:
        response["body"] = json.dumps(body, default=_json_default)
    return response


def handle(func):
    """Run a route function and turn errors into JSON responses."""
    try:
        return func()        # attempt to execute function 
    except ApiError as err:  # if function raises ApiError, catch
        return respond(err.status, {"error": err.code})
    except Exception:        # avoiding exposing internal details 
        log("unhandled_error", trace=traceback.format_exc()) # record detailed stack trace
        return respond(500, {"error": "internal_error"})


def get_claims(event):
    """JWT claims that API Gateway already verified. HTTP API payload 2.0 puts them
    under authorizer.jwt.claims; REST API / payload 1.0 (week 9) under authorizer.claims."""
    # fallback on empty dicts, safer version of week 9 examples 
    authorizer = (event.get("requestContext") or {}).get("authorizer") or {}
    return (authorizer.get("jwt") or {}).get("claims") or authorizer.get("claims") or {}


def get_user_id(event):
    """The user ID always comes from the verified token (the `sub` claim, stable per
    user, week 9), never from the request body or path."""
    sub = get_claims(event).get("sub")
    if not sub:
        raise ApiError(401, "unauthorized")
    return sub


def route_key(event):
    """'GET /recipes/{id}' for either API Gateway event format."""
    if event.get("routeKey"):
        return event["routeKey"]
    return f"{event.get('httpMethod')} {event.get('resource')}"


def parse_body(event):
    raw = event.get("body") or ""
    if event.get("isBase64Encoded"):
        raw = base64.b64decode(raw).decode("utf-8")
    try:
        data = json.loads(raw)
    except ValueError:
        raise ApiError(400, "invalid_json")
    if not isinstance(data, dict):
        raise ApiError(400, "invalid_json")
    return data


def log(message, **fields):
    print(json.dumps({"message": message, **fields}, default=_json_default))


def hash_user(user_id):
    return hashlib.sha256(user_id.encode("utf-8")).hexdigest()[:12]


def emit_metric(function, name, value):
    """CloudWatch Embedded Metric Format: a log line that becomes a metric.
    Needs no extra IAM permission."""
    print(json.dumps({
        "_aws": {
            "Timestamp": int(time.time() * 1000),
            "CloudWatchMetrics": [{
                "Namespace": "RecipeBox",
                "Dimensions": [["Function"]],
                "Metrics": [{"Name": name, "Unit": "Count"}],
            }],
        },
        "Function": function,
        name: value,
    }))


# --------------------------------------------------------------------- keys
def now_iso():
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def new_recipe_id():
    # Millisecond timestamp first, so IDs sort by creation time.
    return f"{int(time.time() * 1000):013d}{uuid.uuid4().hex[:10]}"


def recipe_sk(recipe_id):
    return f"RECIPE#{recipe_id}"


def recipe_key(user_id, recipe_id):
    return f"users/{user_id}/recipes/{recipe_id}.json"


def item_key(user_id, recipe_id):
    return {"userId": user_id, "sk": recipe_sk(recipe_id)}


def get_item_or_404(user_id, recipe_id):
    """Looks only inside this user's partition, so someone else's recipe is a 404."""
    item = table().get_item(Key=item_key(user_id, recipe_id)).get("Item")
    if not item:
        raise ApiError(404, "not_found")
    return item


def load_recipe_doc(user_id, recipe_id):
    try:
        obj = s3().get_object(Bucket=os.environ["BUCKET_NAME"], Key=recipe_key(user_id, recipe_id))
    except Exception as err:
        if error_code(err) in ("NoSuchKey", "404"):
            raise ApiError(404, "not_found")
        raise
    return json.loads(obj["Body"].read())


def save_recipe_doc(user_id, recipe_id, doc):
    s3().put_object(Bucket=os.environ["BUCKET_NAME"], Key=recipe_key(user_id, recipe_id),
                    Body=json.dumps(doc).encode("utf-8"), ContentType="application/json")


def set_status(user_id, recipe_id, status):
    table().update_item(
        Key=item_key(user_id, recipe_id),
        UpdateExpression="SET #s = :s, updatedAt = :u",
        ConditionExpression="attribute_exists(sk)",
        ExpressionAttributeNames={"#s": "status"},
        ExpressionAttributeValues={":s": status, ":u": now_iso()},
    )


def publish_recipe_saved(user_id, recipe_id):
    result = events().put_events(Entries=[{
        "EventBusName": os.environ["EVENT_BUS_NAME"],
        "Source": "recipebox.recipes-api",
        "DetailType": "RecipeSaved",
        "Detail": json.dumps({"userId": user_id, "recipeId": recipe_id}),
    }])
    if result.get("FailedEntryCount", 0):
        raise RuntimeError("put_events failed")


# --------------------------------------------------------------- validation
def _text(value, field, max_len):
    if not isinstance(value, str):
        raise ApiError(400, f"invalid_{field}")
    value = value.strip()
    if not value or len(value) > max_len:
        raise ApiError(400, f"invalid_{field}")
    return value


def validate_recipe(body):
    """Returns the cleaned recipe fields, or raises a 400."""
    title = _text(body.get("title"), "title", 120)

    raw_ingredients = body.get("ingredients")
    if not isinstance(raw_ingredients, list) or not 1 <= len(raw_ingredients) <= MAX_ITEMS:
        raise ApiError(400, "invalid_ingredients")
    ingredients = []
    for item in raw_ingredients:
        if isinstance(item, str):
            item = {"name": item}
        if not isinstance(item, dict):
            raise ApiError(400, "invalid_ingredients")
        ingredient = {"name": _text(item.get("name"), "ingredients", 200)}
        quantity = item.get("quantity")
        if quantity not in (None, ""):
            if isinstance(quantity, bool) or not isinstance(quantity, (int, float, str)):
                raise ApiError(400, "invalid_ingredients")
            # a string, so fractions like "1/2" survive (the frontend contract)
            quantity = str(quantity).strip()
            if len(quantity) > 30:
                raise ApiError(400, "invalid_ingredients")
            if quantity:
                ingredient["quantity"] = quantity
        if item.get("unit"):
            ingredient["unit"] = _text(item.get("unit"), "ingredients", 30)
        ingredients.append(ingredient)

    raw_steps = body.get("steps")
    if not isinstance(raw_steps, list) or not 1 <= len(raw_steps) <= MAX_ITEMS:
        raise ApiError(400, "invalid_steps")
    steps = []
    for number, step in enumerate(raw_steps, start=1):
        if isinstance(step, dict):
            step = step.get("description", step.get("text"))
        steps.append({"order": number, "description": _text(step, "steps", 1000)})

    fields = {"title": title, "ingredients": ingredients, "steps": steps}

    description = body.get("description")
    if description not in (None, ""):
        fields["description"] = _text(description, "description", 500)

    servings = body.get("servings")
    if servings not in (None, ""):
        if isinstance(servings, bool) or not isinstance(servings, int) or not 1 <= servings <= 100:
            raise ApiError(400, "invalid_servings")
        fields["servings"] = servings
    return fields


def search_text(fields):
    names = [i["name"] for i in fields["ingredients"]]
    return " ".join([fields["title"], *names]).lower()


def parse_filters(params):
    params = params or {}
    result = {"cuisine": None, "difficulty": None, "maxMinutes": None,
              "q": (params.get("q") or "").strip().lower()[:100]}

    cuisine = (params.get("cuisine") or "").strip().lower()
    if cuisine:
        match = {x.lower(): x for x in CUISINES}.get(cuisine)
        if not match:
            raise ApiError(400, "invalid_cuisine")
        result["cuisine"] = match

    difficulty = (params.get("difficulty") or "").strip().lower()
    if difficulty:
        match = {x.lower(): x for x in DIFFICULTIES}.get(difficulty)
        if not match:
            raise ApiError(400, "invalid_difficulty")
        result["difficulty"] = match

    max_minutes = params.get("maxMinutes")
    if max_minutes not in (None, ""):
        try:
            minutes = int(max_minutes)
        except (TypeError, ValueError):
            raise ApiError(400, "invalid_maxMinutes")
        if not 1 <= minutes <= 1440:
            raise ApiError(400, "invalid_maxMinutes")
        result["maxMinutes"] = minutes
    return result


# ------------------------------------------------------------------ Bedrock
def format_recipe_text(doc):
    lines = [f"Title: {doc.get('title', '')}"]
    if doc.get("servings"):
        lines.append(f"Servings: {doc['servings']}")
    if doc.get("description"):
        lines.append(f"Description: {doc['description']}")
    lines.append("Ingredients:")
    for item in doc.get("ingredients", []):
        parts = [str(item.get("quantity", "")), item.get("unit", ""), item.get("name", "")]
        lines.append("- " + " ".join(p for p in parts if p))
    lines.append("Steps:")
    for step in doc.get("steps", []):
        lines.append(f"{step.get('order')}. {step.get('description') or step.get('text')}")
    return "\n".join(lines)


def converse(function, system, messages, max_tokens, temperature):
    """One Bedrock call through the Converse API. Records token usage metrics."""
    response = bedrock().converse(
        modelId=os.environ["BEDROCK_MODEL_ID"],
        system=[{"text": system}],
        messages=messages,
        inferenceConfig={"maxTokens": max_tokens, "temperature": temperature},
    )
    usage = response.get("usage", {})
    emit_metric(function, "InputTokens", usage.get("inputTokens", 0))
    emit_metric(function, "OutputTokens", usage.get("outputTokens", 0))
    blocks = response.get("output", {}).get("message", {}).get("content", [])
    return "".join(block.get("text", "") for block in blocks).strip()


def extract_json_object(text):
    start, end = text.find("{"), text.rfind("}")
    if start == -1 or end <= start:
        raise ValueError("no_json_object")
    data = json.loads(text[start:end + 1])
    if not isinstance(data, dict):
        raise ValueError("not_an_object")
    return data


def validate_ai_labels(data):
    cuisine = {x.lower(): x for x in CUISINES}.get(str(data.get("cuisine", "")).strip().lower())
    difficulty = {x.lower(): x for x in DIFFICULTIES}.get(str(data.get("difficulty", "")).strip().lower())
    if not cuisine:
        raise ValueError("bad_cuisine")
    if not difficulty:
        raise ValueError("bad_difficulty")
    try:
        minutes = int(float(data.get("totalMinutes")))
    except (TypeError, ValueError):
        raise ValueError("bad_totalMinutes")
    if not 1 <= minutes <= 1440:
        raise ValueError("bad_totalMinutes")
    summary = str(data.get("summary", "")).strip()
    if not summary:
        raise ValueError("bad_summary")
    return {"cuisine": cuisine, "difficulty": difficulty, "totalMinutes": minutes,
            "summary": summary[:SUMMARY_MAX_CHARS]}
