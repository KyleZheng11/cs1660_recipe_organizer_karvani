"""recipes-api Lambda: create, list, get, delete, and re-categorize recipes."""
import json

from boto3.dynamodb.conditions import Key
from botocore.exceptions import ClientError

from app import common as c


def create_recipe(event, user_id):
    fields = c.validate_recipe(c.parse_body(event))
    recipe_id = c.new_recipe_id()
    now = c.now_iso()
    doc = {"schemaVersion": 1, "recipeId": recipe_id, **fields, "createdAt": now, "updatedAt": now}
    if len(json.dumps(doc).encode("utf-8")) > c.MAX_RECIPE_BYTES:
        raise c.ApiError(400, "recipe_too_large")

    key = c.recipe_key(user_id, recipe_id)
    c.save_recipe_doc(user_id, recipe_id, doc)
    try:
        c.table.put_item(Item={
            **c.item_key(user_id, recipe_id),
            "recipeId": recipe_id,
            "title": fields["title"],
            "searchText": c.search_text(fields),
            "status": "PENDING",
            "s3Key": key,
            "createdAt": now,
            "updatedAt": now,
        })
    except Exception:
        c.s3.delete_object(Bucket=c.BUCKET_NAME, Key=key)
        raise

    status = "PENDING"
    try:
        c.publish_recipe_saved(user_id, recipe_id)
    except Exception:
        c.log("publish_failed", user=c.hash_user(user_id), recipeId=recipe_id)
        c.set_status(user_id, recipe_id, "FAILED")
        status = "FAILED"
    c.log("recipe_created", user=c.hash_user(user_id), recipeId=recipe_id)
    return c.respond(201, {"recipeId": recipe_id, "categorizationStatus": status})


def _query_all(**kwargs):
    items = []
    while True:
        page = c.table.query(**kwargs)
        items.extend(page.get("Items", []))
        if not page.get("LastEvaluatedKey"):
            return items
        kwargs["ExclusiveStartKey"] = page["LastEvaluatedKey"]


def list_recipes(event, user_id):
    f = c.parse_filters(event.get("queryStringParameters"))
    mine = Key("userId").eq(user_id)

    # Start from the most selective index, then apply the remaining filters here.
    if f["cuisine"]:
        items = _query_all(IndexName="by-cuisine",
                           KeyConditionExpression=mine & Key("cuisine").eq(f["cuisine"]))
    elif f["difficulty"]:
        items = _query_all(IndexName="by-difficulty",
                           KeyConditionExpression=mine & Key("difficulty").eq(f["difficulty"]))
    elif f["maxMinutes"] is not None:
        items = _query_all(IndexName="by-time",
                           KeyConditionExpression=mine & Key("totalMinutes").lte(f["maxMinutes"]))
    else:
        items = _query_all(KeyConditionExpression=mine & Key("sk").begins_with("RECIPE#"))

    def keep(item):
        if f["cuisine"] and item.get("cuisine") != f["cuisine"]:
            return False
        if f["difficulty"] and item.get("difficulty") != f["difficulty"]:
            return False
        if f["maxMinutes"] is not None:
            minutes = item.get("totalMinutes")
            if minutes is None or minutes > f["maxMinutes"]:
                return False
        if f["q"] and f["q"] not in item.get("searchText", ""):
            return False
        return True

    items = sorted((i for i in items if keep(i)), key=lambda i: i["sk"], reverse=True)
    recipes = [{
        "recipeId": i["recipeId"], "title": i.get("title"), "cuisine": i.get("cuisine"),
        "difficulty": i.get("difficulty"), "totalMinutes": i.get("totalMinutes"),
        "summary": i.get("summary"), "categorizationStatus": i.get("status"),
        "createdAt": i.get("createdAt"),
    } for i in items]
    # No pagination yet: every match comes back at once, so there is never a next page.
    return c.respond(200, {"recipes": recipes, "nextCursor": None})


def get_recipe(event, user_id):
    recipe_id = event["pathParameters"]["id"]
    item = c.get_item_or_404(user_id, recipe_id)
    body = c.load_recipe_doc(user_id, recipe_id)
    body["categorizationStatus"] = item.get("status")
    for key in ("cuisine", "difficulty", "totalMinutes", "summary"):
        if key in item:
            body[key] = item[key]
    return c.respond(200, body)


def delete_recipe(event, user_id):
    recipe_id = event["pathParameters"]["id"]
    try:
        c.table.delete_item(Key=c.item_key(user_id, recipe_id),
                              ConditionExpression="attribute_exists(sk)")
    except ClientError as err:
        if err.response["Error"]["Code"] == "ConditionalCheckFailedException":
            raise c.ApiError(404, "not_found")
        raise
    # Index entry first, file second: a failure here leaves an unreachable
    # file, never a listed recipe with no content.
    try:
        c.s3.delete_object(Bucket=c.BUCKET_NAME, Key=c.recipe_key(user_id, recipe_id))
    except Exception:
        c.log("s3_delete_failed", user=c.hash_user(user_id), recipeId=recipe_id)
    c.log("recipe_deleted", user=c.hash_user(user_id), recipeId=recipe_id)
    return c.respond(204)


def recategorize(event, user_id):
    recipe_id = event["pathParameters"]["id"]
    c.get_item_or_404(user_id, recipe_id)
    c.set_status(user_id, recipe_id, "PENDING")
    try:
        c.publish_recipe_saved(user_id, recipe_id)
    except Exception:
        c.set_status(user_id, recipe_id, "FAILED")
        raise c.ApiError(502, "event_publish_failed")
    return c.respond(202, {"recipeId": recipe_id, "categorizationStatus": "PENDING"})


ROUTES = {
    "POST /recipes": create_recipe,
    "GET /recipes": list_recipes,
    "GET /recipes/{id}": get_recipe,
    "DELETE /recipes/{id}": delete_recipe,
    "POST /recipes/{id}/categorize": recategorize,
}


def handler(event, context):
    route = c.route_key(event)
    if route == "GET /health":
        return c.respond(200, {"status": "ok"})

    def run():
        user_id = c.get_user_id(event)
        func = ROUTES.get(route)
        if not func:
            raise c.ApiError(404, "not_found")
        return func(event, user_id)

    return c.handle(run)
