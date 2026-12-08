import React, { useRef, useState } from 'react';
import { createRecipe } from './recipes-api.js';

export default function RecipeForm() {
  const nextRowId = useRef(2);
  const [ingredients, setIngredients] = useState([0]);
  const [steps, setSteps] = useState([1]);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  async function handleSubmit(event) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    const servings = fields.get('servings').trim();

    const recipe = {
      title: fields.get('title').trim(),
      ...(servings ? { servings: Number(servings) } : {}),
      ingredients: fields.getAll('ingredientName').map((name, index) => ({
        name: name.trim(),
        quantity: fields.getAll('ingredientQuantity')[index].trim(),
        unit: fields.getAll('ingredientUnit')[index].trim(),
      })),
      steps: fields.getAll('step').map((description) => ({
        description: description.trim(),
      })),
    };

    if (!recipe.title || recipe.ingredients.some(({ name }) => !name)
      || recipe.steps.some(({ description }) => !description)) {
      setError('Enter a title, a name for each ingredient, and text for each step.');
      return;
    }

    setSaving(true);
    setError('');
    try {
      const { recipeId } = await createRecipe(recipe);
      window.location.hash = new URLSearchParams({ recipe: recipeId }).toString();
    } catch (error) {
      setError(error.message);
    } finally {
      setSaving(false);
    }
  }

  return (
    <form className="recipe-form panel" onSubmit={handleSubmit}>
      <h1>Add a recipe</h1>
      <fieldset disabled={saving}>
        <legend>Recipe details</legend>
        <label>
          Title
          <input name="title" required />
        </label>
        <label>
          Servings (optional)
          <input name="servings" type="number" min="1" step="1" />
        </label>
      </fieldset>

      <fieldset disabled={saving}>
        <legend>Ingredients</legend>
        {ingredients.map((id, index) => (
          <div className="ingredient-row" key={id}>
            <label>
              Ingredient {index + 1}
              <input name="ingredientName" required />
            </label>
            <label>
              Quantity
              <input name="ingredientQuantity" />
            </label>
            <label>
              Unit
              <input name="ingredientUnit" />
            </label>
            <button type="button" className="button-secondary" disabled={ingredients.length === 1}
              onClick={() => setIngredients(ingredients.filter((rowId) => rowId !== id))}>
              Remove ingredient {index + 1}
            </button>
          </div>
        ))}
        <button type="button" className="button-secondary" disabled={ingredients.length >= 50}
          onClick={() => setIngredients([...ingredients, nextRowId.current++])}>
          Add ingredient
        </button>
      </fieldset>

      <fieldset disabled={saving}>
        <legend>Instructions</legend>
        {steps.map((id, index) => (
          <div className="step-row" key={id}>
            <label>
              Step {index + 1}
              <textarea name="step" required />
            </label>
            <button type="button" className="button-secondary" disabled={steps.length === 1}
              onClick={() => setSteps(steps.filter((rowId) => rowId !== id))}>
              Remove step {index + 1}
            </button>
          </div>
        ))}
        <button type="button" className="button-secondary" disabled={steps.length >= 50}
          onClick={() => setSteps([...steps, nextRowId.current++])}>
          Add step
        </button>
      </fieldset>

      <button type="submit" disabled={saving}>
        {saving ? 'Saving…' : 'Save recipe'}
      </button>
      {error && <p role="alert">{error}</p>}
    </form>
  );
}
