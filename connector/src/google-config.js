export function googleEnabled(env) {
  const { MBG_GOOGLE_CLIENT_ID: id, MBG_GOOGLE_CLIENT_SECRET: secret } = env;
  if (!id && !secret) return false;
  if (!/^[a-zA-Z0-9_-]+\.apps\.googleusercontent\.com$/.test(id) || typeof secret !== 'string' || !/^[\x21-\x7e]{8,512}$/.test(secret)) {
    throw new Error('Incomplete Google login configuration');
  }
  return true;
}
