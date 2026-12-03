# RecipeBox API contract

This contract covers the first demo flow: sign in, save a recipe, list the signed-in user's recipes, and open a recipe.

| Method and path | Request | Success |
| --- | --- | --- |
| `GET /health` | None. This route is public. | `200 OK` |
| `POST /recipes` | A title, optional servings, ingredients with name, quantity, and unit, and ordered step descriptions | `201 Created` with the recipe ID and categorization status |
| `GET /recipes` | Optional search query `q` and pagination cursor `cursor` | `200 OK` with the current user's recipes and a cursor when another page is available |
| `GET /recipes/{id}` | Recipe ID from the list or create response | `200 OK` with the full recipe and categorization status |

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
string `content`. Send an empty history for the first question.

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

## Authentication and ownership

Send the Cognito access token as `Authorization: Bearer <access-token>` on every recipe request. API Gateway verifies the token. The backend derives the owner from the verified `sub` claim.

Return `404 Not Found` when a recipe does not exist or belongs to another account. During the demo, sign in with a second account and open a recipe URL copied from the first account to verify this behavior.

Agree on the remaining JSON field names and types before implementing the frontend client and backend handlers.
