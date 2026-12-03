import React, { useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { fetchAuthSession, signOut } from 'aws-amplify/auth';
import './auth-config.js';
import SignInForm from './SignInForm.jsx';
import SignUpForm from './SignUpForm.jsx';
import RecipeList from './RecipeList.jsx';
import RecipeView from './RecipeView.jsx';
import RecipeForm from './RecipeForm.jsx';

function readLocation() {
  return window.location.hash.slice(1);
}

function App() {
  const [signedIn, setSignedIn] = useState(null);
  const [location, setLocation] = useState(readLocation);
  const addingRecipe = location === 'new-recipe';
  const recipeId = new URLSearchParams(location).get('recipe');
  const [message, setMessage] = useState('');
  const [signingOut, setSigningOut] = useState(false);

  useEffect(() => {
    function handleHashChange() {
      setLocation(readLocation());
    }

    window.addEventListener('hashchange', handleHashChange);
    return () => window.removeEventListener('hashchange', handleHashChange);
  }, []);

  useEffect(() => {
    fetchAuthSession()
      .then(({ tokens }) => setSignedIn(Boolean(tokens?.accessToken)))
      .catch(() => {
        setSignedIn(false);
        setMessage('Could not restore your session. Please sign in again.');
      });
  }, []);

  async function handleSignOut() {
    setSigningOut(true);
    setMessage('');

    try {
      await signOut({ global: true });
      setSignedIn(false);
    } catch {
      setMessage('Could not sign out. Please try again.');
    } finally {
      setSigningOut(false);
    }
  }

  return (
    <main>
      <h1>RecipeBox</h1>
      {signedIn === null && <p role="status">Checking your session…</p>}
      {signedIn === false && (
        <>
          <SignInForm onSignedIn={() => {
            setMessage('');
            setSignedIn(true);
          }} />
          <SignUpForm />
        </>
      )}
      {signedIn === true && (
        <>
          {recipeId && (
            <RecipeView key={recipeId} recipeId={recipeId} />
          )}
          {addingRecipe && (
            <>
              <a href="#">Back to recipes</a>
              <RecipeForm />
            </>
          )}
          {!recipeId && !addingRecipe && (
            <>
              <h2>Your recipes</h2>
              <a href="#new-recipe">Add a recipe</a>
              <RecipeList />
            </>
          )}
          <button onClick={handleSignOut} disabled={signingOut}>
            {signingOut ? 'Signing out…' : 'Sign out'}
          </button>
        </>
      )}
      {message && <p role="status">{message}</p>}
    </main>
  );
}

createRoot(document.getElementById('root')).render(<App />);
