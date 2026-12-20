/** Fails fast at boot when required environment variables are missing or weak. */
export function validateEnv(env: Record<string, unknown>): Record<string, unknown> {
  const errors: string[] = [];
  const required = ['DATABASE_URL', 'JWT_ACCESS_SECRET'];
  for (const key of required) if (!env[key]) errors.push(`${key} is required`);
  const secret = String(env.JWT_ACCESS_SECRET ?? '');
  if (secret && (secret.length < 32 || secret.includes('CHANGE_ME')))
    errors.push('JWT_ACCESS_SECRET must be a random value of at least 32 characters');
  if (errors.length) throw new Error(`Invalid environment configuration:\n - ${errors.join('\n - ')}`);
  return env;
}
