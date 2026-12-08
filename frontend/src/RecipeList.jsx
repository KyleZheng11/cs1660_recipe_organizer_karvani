import React, { useEffect, useState } from 'react';
import { listRecipes } from './recipes-api.js';

const CUISINES = [
  'American', 'Chinese', 'French', 'Greek', 'Indian', 'Italian', 'Japanese', 'Korean',
  'Mediterranean', 'Mexican', 'Middle Eastern', 'Spanish', 'Thai', 'Vietnamese', 'Other',
];
const DIFFICULTIES = ['Easy', 'Medium', 'Hard'];

export default function RecipeList() {
  const [request, setRequest] = useState({ q: '', cuisine: '', difficulty: '', maxMinutes: '' });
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

  function loadPage(nextRequest) {
    setPage(null);
    setError('');
    setRequest(nextRequest);
  }

  function handleSearch(event) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    loadPage({
      q: fields.get('query').trim(),
      cuisine: fields.get('cuisine'),
      difficulty: fields.get('difficulty'),
      maxMinutes: fields.get('maxMinutes').trim(),
    });
  }

  return (
    <section>
      <form className="filter-bar" onSubmit={handleSearch}>
        <label>
          Search by title or ingredient
          <input name="query" type="search" placeholder="e.g. tomato" />
        </label>
        <label>
          Cuisine
          <select name="cuisine" defaultValue="">
            <option value="">Any</option>
            {CUISINES.map((cuisine) => <option key={cuisine}>{cuisine}</option>)}
          </select>
        </label>
        <label>
          Difficulty
          <select name="difficulty" defaultValue="">
            <option value="">Any</option>
            {DIFFICULTIES.map((difficulty) => <option key={difficulty}>{difficulty}</option>)}
          </select>
        </label>
        <label>
          Max minutes
          <input name="maxMinutes" type="number" min="1" step="1" />
        </label>
        <button type="submit">Search</button>
      </form>

      {error && <p role="alert">{error}</p>}
      {!page && !error && <p role="status">Loading recipes…</p>}
      {page && (
        <>
          {page.recipes.length === 0 ? (
            <p className="empty-state">No recipes found.</p>
          ) : (
            <ul className="recipe-grid">
              {page.recipes.map((recipe) => {
                const labels = [
                  recipe.cuisine,
                  recipe.difficulty,
                  recipe.totalMinutes != null && `${recipe.totalMinutes} min`,
                ].filter(Boolean);
                return (
                  <li key={recipe.recipeId} className="recipe-card">
                    <a href={`#${new URLSearchParams({ recipe: recipe.recipeId })}`}>
                      {recipe.title}
                    </a>
                    {labels.length > 0 && <p className="recipe-meta">{labels.join(' · ')}</p>}
                    {recipe.categorizationStatus === 'PENDING' && <p className="recipe-meta">Categorizing…</p>}
                    {recipe.summary && <p>{recipe.summary}</p>}
                  </li>
                );
              })}
            </ul>
          )}
          {page.nextCursor && (
            <button onClick={() => loadPage({ ...request, cursor: page.nextCursor })}>
              Next page
            </button>
          )}
        </>
      )}
    </section>
  );
}
