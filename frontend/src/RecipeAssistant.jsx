import React, { useEffect, useRef, useState } from 'react';
import { askRecipeAssistant } from './recipes-api.js';

export default function RecipeAssistant({ recipeId }) {
  const [messages, setMessages] = useState([]);
  const [question, setQuestion] = useState('');
  const [sending, setSending] = useState(false);
  const [error, setError] = useState('');
  const request = useRef(null);

  useEffect(() => () => request.current?.abort(), []);

  async function handleSubmit(event) {
    event.preventDefault();
    const content = question.trim();
    if (!content || request.current) return;

    const controller = new AbortController();
    request.current = controller;
    setSending(true);
    setError('');

    try {
      const { answer } = await askRecipeAssistant(recipeId, {
        question: content,
        history: messages,
        signal: controller.signal,
      });
      if (controller.signal.aborted) return;

      setMessages([...messages, { role: 'user', content }, { role: 'assistant', content: answer }]);
      setQuestion('');
    } catch (error) {
      if (!controller.signal.aborted) setError(error.message);
    } finally {
      request.current = null;
      if (!controller.signal.aborted) setSending(false);
    }
  }

  return (
    <section className="recipe-assistant panel">
      <h3>Ask about this recipe</h3>
      <ol aria-label="Recipe conversation" aria-live="polite">
        {messages.map(({ role, content }, index) => (
          <li key={index}>
            <strong>{role === 'user' ? 'You' : 'RecipeBox'}:</strong> {content}
          </li>
        ))}
      </ol>
      <form onSubmit={handleSubmit}>
        <label>
          Question
          <textarea
            value={question}
            onChange={(event) => setQuestion(event.target.value)}
            disabled={sending}
            required
          />
        </label>
        <button type="submit" disabled={sending || !question.trim()}>
          {sending ? 'Waiting for an answer…' : 'Ask'}
        </button>
      </form>
      {error && <p role="alert">{error}</p>}
    </section>
  );
}
