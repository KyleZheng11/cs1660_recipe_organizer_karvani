import React from 'react';

export default function RecipeDetail({ recipe }) {
  const categories = [
    recipe.cuisine,
    recipe.difficulty,
    recipe.totalMinutes != null && `${recipe.totalMinutes} min`,
  ].filter(Boolean);

  return (
    <article className="recipe-detail panel">
      <h1>{recipe.title}</h1>
      {recipe.categorizationStatus === 'CATEGORIZED' && (
        <>
          {categories.length > 0 && <p>{categories.join(' · ')}</p>}
          {recipe.summary && <p>{recipe.summary}</p>}
        </>
      )}
      {recipe.servings != null && <p>Servings: {recipe.servings}</p>}
      {recipe.categorizationStatus === 'PENDING' && (
        <p role="status">Categorizing…</p>
      )}
      {recipe.categorizationStatus === 'FAILED' && (
        <p role="status">Couldn’t categorize this recipe. Your recipe is still saved.</p>
      )}

      <h3>Ingredients</h3>
      <ul>
        {recipe.ingredients.map(({ quantity, unit, name }, index) => (
          <li key={index}>{[quantity, unit, name].filter(Boolean).join(' ')}</li>
        ))}
      </ul>

      <h3>Instructions</h3>
      <ol>
        {recipe.steps.map(({ description }, index) => (
          <li key={index}>{description}</li>
        ))}
      </ol>
    </article>
  );
}
