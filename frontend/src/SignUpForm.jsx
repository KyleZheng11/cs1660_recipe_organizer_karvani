import React, { useState } from 'react';
import { confirmSignUp, signUp } from 'aws-amplify/auth';

export default function SignUpForm() {
  const [emailToVerify, setEmailToVerify] = useState('');
  const [verified, setVerified] = useState(false);
  const [pending, setPending] = useState(false);
  const [message, setMessage] = useState('');

  async function handleSubmit(event) {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    setPending(true);
    setMessage('');

    try {
      if (emailToVerify) {
        const result = await confirmSignUp({
          username: emailToVerify,
          confirmationCode: fields.get('code').trim(),
        });
        setVerified(result.isSignUpComplete);
        setMessage(result.isSignUpComplete
          ? 'Email verified. You can now sign in.'
          : 'Account setup requires another step.');
      } else {
        const email = fields.get('email').trim();
        const result = await signUp({
          username: email,
          password: fields.get('password'),
          options: { userAttributes: { email } },
        });
        setVerified(result.isSignUpComplete);
        if (result.nextStep.signUpStep === 'CONFIRM_SIGN_UP') {
          setEmailToVerify(email);
          setMessage('Check your email for a verification code.');
        } else {
          setMessage(result.isSignUpComplete
            ? 'Account created. You can now sign in.'
            : 'Account setup requires another step.');
        }
      }
    } catch {
      setMessage(emailToVerify
        ? 'Could not verify your email. Check the code and try again.'
        : 'Could not create your account. Check your email and password and try again.');
    } finally {
      setPending(false);
    }
  }

  if (verified) return <p role="status">{message}</p>;

  return (
    <form onSubmit={handleSubmit}>
      <h2>{emailToVerify ? 'Verify your email' : 'Create an account'}</h2>
      {emailToVerify ? (
        <label>
          Code sent to {emailToVerify}
          <input name="code" autoComplete="one-time-code" inputMode="numeric" required />
        </label>
      ) : (
        <>
          <label>
            Email
            <input name="email" type="email" autoComplete="username" required />
          </label>
          <label>
            Password
            <input name="password" type="password" autoComplete="new-password" required />
          </label>
        </>
      )}
      <button disabled={pending}>{emailToVerify ? 'Verify email' : 'Create account'}</button>
      <p role="status">{message}</p>
    </form>
  );
}
