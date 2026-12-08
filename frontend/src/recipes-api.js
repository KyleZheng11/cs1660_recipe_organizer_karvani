import { fetchAuthSession } from 'aws-amplify/auth';

async function fetchRecipeJson(path, {
  method = 'GET', query, body, signal, expectJson = true,
  action = method === 'POST' ? 'save recipe' : 'load recipe data',
} = {}) {
  const apiUrl = import.meta.env.VITE_RECIPE_API_URL?.replace(/\/+$/, '');
  if (!apiUrl) {
    throw new Error('The RecipeBox API URL is missing.');
  }

  const { tokens } = await fetchAuthSession();
  const idToken = tokens?.idToken;
  if (!idToken) {
    throw new Error('Please sign in to view your recipes.');
  }

  const url = new URL(`${apiUrl}${path}`);
  if (query) url.search = query.toString();

  const request = (token) => fetch(url, {
    method,
    headers: {
      Authorization: token.toString(),
      ...(body === undefined ? {} : { 'Content-Type': 'application/json' }),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal,
  });

  let response = await request(idToken);
  if (response.status === 401) {
    const refreshedSession = await fetchAuthSession({ forceRefresh: true }).catch(() => null);
    const refreshedToken = refreshedSession?.tokens?.idToken;
    if (refreshedToken) response = await request(refreshedToken);
    if (response.status === 401) {
      throw new Error('Your session is no longer authorized. Please sign out and sign back in.');
    }
  }

  if (response.status === 404 && path !== '/recipes') {
    throw new Error('Recipe not found.');
  }
  if (!response.ok) {
    throw new Error(`Could not ${action} (HTTP ${response.status}).`);
  }

  if (!expectJson || response.status === 204) return;
  return response.json();
}

export function listRecipes({
  q = '', cuisine = '', difficulty = '', maxMinutes = '', cursor, signal,
} = {}) {
  const query = new URLSearchParams();
  if (q.trim()) query.set('q', q.trim());
  if (cuisine) query.set('cuisine', cuisine);
  if (difficulty) query.set('difficulty', difficulty);
  if (maxMinutes) query.set('maxMinutes', String(maxMinutes));
  if (cursor) query.set('cursor', cursor);
  return fetchRecipeJson('/recipes', { query, signal });
}

export function getRecipe(recipeId, { signal } = {}) {
  return fetchRecipeJson(`/recipes/${encodeURIComponent(recipeId)}`, { signal });
}

export function createRecipe(recipe, { signal } = {}) {
  return fetchRecipeJson('/recipes', { method: 'POST', body: recipe, signal });
}

export function deleteRecipe(recipeId, { signal } = {}) {
  return fetchRecipeJson(`/recipes/${encodeURIComponent(recipeId)}`, {
    method: 'DELETE',
    signal,
  });
}

export function retryCategorization(recipeId, { signal } = {}) {
  return fetchRecipeJson(`/recipes/${encodeURIComponent(recipeId)}/categorize`, {
    method: 'POST',
    signal,
    expectJson: false,
    action: 'retry categorization',
  });
}

export function askRecipeAssistant(recipeId, { question, history = [], signal }) {
  return fetchRecipeJson(`/recipes/${encodeURIComponent(recipeId)}/assistant`, {
    method: 'POST',
    body: {
      question: question.trim(),
      history: history.slice(-6),
    },
    signal,
    action: 'get an answer from the recipe assistant',
  });
}
