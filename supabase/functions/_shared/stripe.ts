const stripeApi = 'https://api.stripe.com';

export function stripeSecretKey(): string {
  const key = Deno.env.get('STRIPE_SECRET_KEY');
  if (!key || !key.startsWith('sk_test_')) {
    throw new Error('Configura STRIPE_SECRET_KEY con una clave sk_test_.');
  }
  return key;
}

export function webAppUrl(query: Record<string, string>): string {
  const configured = Deno.env.get('WEB_APP_URL');
  if (!configured) {
    throw new Error('Falta configurar WEB_APP_URL en Supabase Functions.');
  }
  const url = new URL(configured);
  if (
    url.protocol !== 'https:' &&
    url.hostname !== 'localhost' &&
    url.hostname !== '127.0.0.1'
  ) {
    throw new Error('WEB_APP_URL debe usar HTTPS fuera de localhost.');
  }
  for (const [key, value] of Object.entries(query)) {
    url.searchParams.set(key, value);
  }
  return url.toString();
}

async function stripeFetch<T>(
  path: string,
  init: RequestInit,
  version: string,
  idempotencyKey?: string,
): Promise<T> {
  const headers = new Headers(init.headers);
  headers.set('Authorization', `Bearer ${stripeSecretKey()}`);
  headers.set('Stripe-Version', version);
  if (idempotencyKey) headers.set('Idempotency-Key', idempotencyKey);

  const response = await fetch(`${stripeApi}${path}`, {
    ...init,
    headers,
  });
  const body = await response.text();
  let result: unknown;
  try {
    result = body ? JSON.parse(body) : {};
  } catch {
    throw new Error(`Stripe devolvió una respuesta no válida (${response.status}).`);
  }
  if (!response.ok) {
    const message =
      typeof result === 'object' &&
      result !== null &&
      'error' in result &&
      typeof result.error === 'object' &&
      result.error !== null &&
      'message' in result.error &&
      typeof result.error.message === 'string'
        ? result.error.message
        : `Error de Stripe (${response.status}).`;
    throw new Error(message);
  }
  return result as T;
}

export function stripeV1<T>(
  path: string,
  params?: URLSearchParams,
  idempotencyKey?: string,
): Promise<T> {
  const url = new URL(path, stripeApi);
  const method = params ? 'POST' : 'GET';
  const body = params?.toString();
  return stripeFetch<T>(
    url.pathname + url.search,
    {
      method,
      headers: body
        ? { 'Content-Type': 'application/x-www-form-urlencoded' }
        : undefined,
      body,
    },
    '2026-11-18.endive',
    idempotencyKey,
  );
}

export function stripeV2<T>(
  path: string,
  method: 'GET' | 'POST',
  body?: Record<string, unknown>,
  idempotencyKey?: string,
): Promise<T> {
  return stripeFetch<T>(
    path,
    {
      method,
      headers: body ? { 'Content-Type': 'application/json' } : undefined,
      body: body ? JSON.stringify(body) : undefined,
    },
    '2026-11-18.endive',
    idempotencyKey,
  );
}

export const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export function jsonResponse(
  body: Record<string, unknown>,
  status = 200,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}
