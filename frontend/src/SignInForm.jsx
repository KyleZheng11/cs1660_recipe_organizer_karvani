import React, { useState } from 'react';
import { signIn } from 'aws-amplify/auth';

export default function SignInForm({ onSignedIn }) {
  const [pending, setPending] = useState(false);
  const [message, setMessage] = useState('');

  async function handleSubmit(event) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    setPending(true);
    setMessage('');

    try {
      const result = await signIn({
        username: fields.get('email').trim(),
        password: fields.get('password'),
      });

      if (result.isSignedIn) {
        onSignedIn();
      } else if (result.nextStep.signInStep === 'CONFIRM_SIGN_UP') {
        setMessage('Verify your email before signing in.');
      } else {
        setMessage('Cognito requires another step to complete sign-in.');
      }
    } catch {
      setMessage('Could not sign in. Check your email and password and try again.');
    } finally {
      setPending(false);
    }
  }

  return (
    <form onSubmit={handleSubmit}>
      <h2>Sign in</h2>
      <label>
        Email
        <input name="email" type="email" autoComplete="username" required />
      </label>
      <label>
        Password
        <input name="password" type="password" autoComplete="current-password" required />
      </label>
      <button disabled={pending}>{pending ? 'Signing in…' : 'Sign in'}</button>
      <p role="status">{message}</p>
    </form>
  );
}
