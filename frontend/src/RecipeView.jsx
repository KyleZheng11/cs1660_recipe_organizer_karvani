import React, { useEffect, useState } from 'react';
import RecipeDetail from './RecipeDetail.jsx';
import RecipeAssistant from './RecipeAssistant.jsx';
import { deleteRecipe, getRecipe, retryCategorization } from './recipes-api.js';

export default function RecipeView({ recipeId }) {
  const [recipe, setRecipe] = useState(null);
  const [error, setError] = useState('');
  const [deleting, setDeleting] = useState(false);
  const [deleteError, setDeleteError] = useState('');
  const [retrying, setRetrying] = useState(false);
  const [retryError, setRetryError] = useState('');
  const [refreshVersion, setRefreshVersion] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    let refreshTimer;

    async function loadRecipe() {
      try {
        const result = await getRecipe(recipeId, { signal: controller.signal });
        if (controller.signal.aborted) return;

        setRecipe(result);
        if (result.categorizationStatus === 'PENDING') {
          refreshTimer = window.setTimeout(loadRecipe, 3000);
        }
      } catch (error) {
        if (!controller.signal.aborted) setError(error.message);
      }
    }

    loadRecipe();

    return () => {
      controller.abort();
      window.clearTimeout(refreshTimer);
    };
  }, [recipeId, refreshVersion]);

  async function handleRetry() {
    setRetrying(true);
    setRetryError('');

    try {
      await retryCategorization(recipeId);
      setError('');
      setRecipe((current) => ({ ...current, categorizationStatus: 'PENDING' }));
      setRefreshVersion((version) => version + 1);
    } catch (error) {
      setRetryError(error.message);
    } finally {
      setRetrying(false);
    }
  }

  async function handleDelete() {
    if (!window.confirm(`Delete "${recipe.title}"? This cannot be undone.`)) return;

    const currentHash = window.location.hash;
    setDeleting(true);
    setDeleteError('');

    try {
      await deleteRecipe(recipeId);
      if (window.location.hash === currentHash) window.location.hash = '';
    } catch (error) {
      setDeleteError(error.message);
    } finally {
      setDeleting(false);
    }
  }

  return (
    <div className="recipe-view">
      <a className="back-link" href="#">← Back to recipes</a>
      {error && <p role="alert">{error}</p>}
      {!recipe && !error && <p role="status">Loading recipe…</p>}
      {recipe && (
        <>
          <RecipeDetail recipe={recipe} />
          <RecipeAssistant recipeId={recipeId} />
          {recipe.categorizationStatus === 'FAILED' && (
            <button type="button" onClick={handleRetry} disabled={retrying || deleting}>
              {retrying ? 'Retrying…' : 'Retry categorization'}
            </button>
          )}
          {retryError && <p role="alert">{retryError}</p>}
          <button type="button" className="button-danger" onClick={handleDelete} disabled={deleting || retrying}>
            {deleting ? 'Deleting…' : 'Delete recipe'}
          </button>
          {deleteError && <p role="alert">{deleteError}</p>}
        </>
      )}
    </div>
  );
}
