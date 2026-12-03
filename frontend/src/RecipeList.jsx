import React, { useEffect, useState } from 'react';
import { listRecipes } from './recipes-api.js';

export default function RecipeList() {
  const [request, setRequest] = useState({ q: '' });
  const [page, setPage] = useState(null);
  const [error, setError] = useState('');

  useEffect(() => {
    const controller = new AbortController();
    listRecipes({ ...request, signal: controller.signal })
      .then((result) => {
        if (!controller.signal.aborted) setPage(result);
      })
      .catch((error) => {
        if (!controller.signal.aborted) setError(error.message);
      });
    return () => controller.abort();
  }, [request]);

  function loadPage(q, cursor) {
    setPage(null);
    setError('');
    setRequest({ q, cursor });
  }

  function handleSearch(event) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    loadPage(fields.get('query').trim());
  }

  return (
    <section>
      <form onSubmit={handleSearch}>
        <label>
          Search by title or ingredient
          <input name="query" type="search" />
        </label>
        <button type="submit">Search</button>
      </form>

      {error && <p role="alert">{error}</p>}
      {!page && !error && <p role="status">Loading recipes…</p>}
      {page && (
        <>
          {page.recipes.length === 0 ? (
            <p>No recipes found.</p>
          ) : (
            <ul>
              {page.recipes.map((recipe) => (
                <li key={recipe.recipeId}>
                  <a href={`#${new URLSearchParams({ recipe: recipe.recipeId })}`}>
                    {recipe.title}
                  </a>
                </li>
              ))}
            </ul>
          )}
          {page.nextCursor && (
            <button onClick={() => loadPage(request.q, page.nextCursor)}>
              Next page
            </button>
          )}
        </>
      )}
    </section>
  );
}
