# RecipeBox API contract


| Method and path | Request | Success |
| --- | --- | --- |
| `GET /health` | None. This route is public. | `200 OK` |
| `POST /recipes` | A title, optional servings, ingredients with name, quantity, and unit, and ordered step descriptions | `201 Created` with the recipe ID and categorization status |
| `GET /recipes` | Optional `q`, `cuisine`, `difficulty`, `maxMinutes`, and pagination `cursor` | `200 OK` with the current user's recipes and a cursor when another page is available |
| `GET /recipes/{id}` | Recipe ID from the list or create response | `200 OK` with the full recipe and categorization status |
| `DELETE /recipes/{id}` | None | `204 No Content` |
| `POST /recipes/{id}/categorize` | None. Retry after a `FAILED` categorization. | `202 Accepted`, status goes back to `PENDING` |
| `POST /recipes/{id}/assistant` | `question` and `history` (see below) | `200 OK` with `answer` |

## Recipe list response

```json
{
  "recipes": [
    {
      "recipeId": "rec_123",
      "title": "Lemon chickpea stew"
    }
  ],
  "nextCursor": null
}
```

An empty library returns `"recipes": []`. On the last page, `nextCursor` is `null`.
When it is a string, pass it unchanged in the `cursor` query parameter to get the next page.

## Search recipes

`GET /recipes` accepts an optional `q` query parameter. Match the search text
against any part of a recipe title or ingredient name, ignoring case. For example,
`GET /recipes?q=chickpea` matches “Lemon chickpea stew”.

Filters combine: `cuisine` (one of the cuisines below, case-insensitive), `difficulty` (`Easy`, `Medium`, `Hard`),
and `maxMinutes` (a whole number; matches recipes with `totalMinutes` at or below it). Recipes that are not
categorized yet never match a cuisine, difficulty, or time filter. Each list item has `recipeId`, `title`,
`cuisine`, `difficulty`, `totalMinutes`, `summary`, `categorizationStatus`, and `createdAt`
(the categorized fields are `null` until `categorizationStatus` is `CATEGORIZED`).

The backend currently returns every match in one response, so `nextCursor` is always `null`.

Omit `q` to list all recipes owned by the signed-in user. Send the same `q` with
the returned `cursor` when fetching another page of search results.

## Create a recipe

`POST /recipes` accepts a JSON body:

```json
{
  "title": "Lemon chickpea stew",
  "servings": 4,
  "ingredients": [
    { "name": "chickpeas", "quantity": "2", "unit": "cans" }
  ],
  "steps": [
    { "description": "Drain and rinse the chickpeas." }
  ]
}
```

`servings` is optional. On success, return `201 Created` with `recipeId` and
`categorizationStatus`. The frontend uses the returned ID to open the saved
recipe. If categorization could not be queued, return `FAILED` as the
categorization status and keep the recipe saved.

## Recipe detail response

`GET /recipes/{id}` returns the recipe:

```json
{
  "recipeId": "rec_123",
  "title": "Lemon chickpea stew",
  "servings": 4,
  "ingredients": [
    { "name": "chickpeas", "quantity": "2", "unit": "cans" }
  ],
  "steps": [
    { "description": "Drain and rinse the chickpeas." }
  ],
  "categorizationStatus": "PENDING"
}
```

`servings` can be omitted. `quantity` is a string so fractions such as `"1/2"`
can be preserved. The order of the `steps` array determines instruction numbering.

When categorization succeeds, `categorizationStatus` is `CATEGORIZED` and the
recipe can include `cuisine`, `difficulty`, `totalMinutes`, and `summary`:

```json
{
  "categorizationStatus": "CATEGORIZED",
  "cuisine": "Mediterranean",
  "difficulty": "Easy",
  "totalMinutes": 35,
  "summary": "A lemony chickpea stew made in one pot."
}
```

## Ask about a recipe

`POST /recipes/{id}/assistant` accepts a question and up to six previous messages
in `history`. Each history message has a `role` of `user` or `assistant` and a
string `content`. The backend keeps the last six, and rejects a `question` over 1000 characters. Send an empty history for the first question.

```json
{
  "question": "What can I use instead of lemon?",
  "history": []
}
```

On success, return `200 OK` with an answer:

```json
{
  "answer": "Try a small splash of white wine vinegar, then adjust to taste."
}
```

The backend uses the recipe ID in the URL to load the recipe. The frontend keeps
the conversation in memory and clears it when the user leaves the recipe.

## Cuisines

American, Chinese, French, Greek, Indian, Italian, Japanese, Korean, Mediterranean, Mexican,
Middle Eastern, Spanish, Thai, Vietnamese, Other.

## Limits and errors

Title up to 120 characters, 1 to 50 ingredients, 1 to 50 steps (each up to 1000 characters), about 20 KB per recipe.
Errors are `{ "error": "<code>" }`.

| Status | Meaning |
| --- | --- |
| `400` | Invalid body or filter (`invalid_title`, `invalid_ingredients`, `invalid_steps`, `invalid_servings`, `recipe_too_large`, `invalid_cuisine`, `invalid_difficulty`, `invalid_maxMinutes`, `invalid_message`) |
| `401` | Missing or invalid token (returned by API Gateway) |
| `404` | `not_found`: the recipe does not exist or belongs to someone else |
| `429` | `daily_limit_reached` (assistant cap, 30 messages per user per day) or API Gateway throttling |
| `502` | `event_publish_failed`, `empty_answer` |

## Authentication and ownership

API Gateway's Cognito authorizer verifies the token. The backend derives the owner from the verified `sub` claim.

Sign-up, login, refresh, and logout are Cognito's own endpoints, called by the frontend through the Amplify library.

Return `404 Not Found` when a recipe does not exist or belongs to another account.