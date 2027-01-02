import { base64url, createRemoteJWKSet, customFetch, jwtVerify } from 'jose';
import { digest } from './members.js';

async function googleFetch(url, options) {
  const result = await fetch(url, { ...options, redirect: 'manual' });
  if (!result.ok || !result.body) throw new Error('Google request failed');
  const bytes = new Uint8Array(65536);
  let size = 0;
  for await (const chunk of result.body) {
    if (size + chunk.length > bytes.length) throw new Error('Google response too large');
    bytes.set(chunk, size);
    size += chunk.length;
  }
  return new Response(bytes.subarray(0, size));
}

const keys = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'), {
  [customFetch]: googleFetch,
});
const callback = env => env.ORIGIN + '/google/callback';
export const randomToken = () => base64url.encode(crypto.getRandomValues(new Uint8Array(32)));

export async function googleAuthorization(env, state, nonce, verifier) {
  const challenge = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
  const params = new URLSearchParams({
    client_id: env.MBG_GOOGLE_CLIENT_ID, redirect_uri: callback(env), response_type: 'code',
    scope: 'openid email', prompt: 'select_account', state, nonce,
    code_challenge_method: 'S256', code_challenge: base64url.encode(new Uint8Array(challenge)),
  });
  return 'https://accounts.google.com/o/oauth2/v2/auth?' + params;
}

// Only the connector exchanges Google's one-use code. No Drive scopes, Google
// access tokens, or refresh tokens are needed by either client.
export async function googleIdentity(env, code, nonce, verifier) {
  const response = await googleFetch('https://oauth2.googleapis.com/token', {
    method: 'POST', signal: AbortSignal.timeout(10000),
    body: new URLSearchParams({
      client_id: env.MBG_GOOGLE_CLIENT_ID, client_secret: env.MBG_GOOGLE_CLIENT_SECRET,
      grant_type: 'authorization_code', redirect_uri: callback(env), code, code_verifier: verifier,
    }),
  });
  const { id_token } = await response.json();
  const { payload } = await jwtVerify(id_token, keys, {
    algorithms: ['RS256'], issuer: ['accounts.google.com', 'https://accounts.google.com'],
    audience: env.MBG_GOOGLE_CLIENT_ID, requiredClaims: ['sub', 'exp', 'iat', 'nonce'],
    maxTokenAge: '10 minutes', clockTolerance: 5,
  });
  if (payload.nonce !== nonce || payload.aud !== env.MBG_GOOGLE_CLIENT_ID ||
      (payload.azp !== undefined && payload.azp !== env.MBG_GOOGLE_CLIENT_ID) ||
      typeof payload.sub !== 'string' || !payload.sub || payload.sub.length > 255 ||
      payload.email_verified !== true || typeof payload.email !== 'string' ||
      !/^[^\s@<>]+@[^\s@<>]+$/.test(payload.email) || payload.email.length > 254) {
    throw new Error('Invalid Google account');
  }
  return { subject: await digest('https://accounts.google.com/' + payload.sub), email: payload.email };
}
