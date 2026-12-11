import { withSupabase } from '@supabase/server';

import { corsHeaders, jsonResponse } from '../_shared/stripe.ts';
import { hasSuperuserRole } from './access.ts';

type AdminUser = {
  id: string;
  email?: string;
  banned_until?: string | null;
};

class AuthAdminError extends Error {
  constructor(
    message: string,
    readonly status: number,
  ) {
    super(message);
  }
}

async function authAdminRequest(
  path: string,
  method = 'GET',
  body?: Record<string, string>,
): Promise<unknown> {
  const projectUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!projectUrl || !serviceRoleKey) {
    throw new Error('Falta la configuración de Auth Admin en Supabase.');
  }

  const response = await fetch(`${projectUrl}/auth/v1/admin/${path}`, {
    method,
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
      'Content-Type': 'application/json',
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  let result: unknown = {};
  if (text) {
    try {
      result = JSON.parse(text);
    } catch {
      result = { message: text };
    }
  }
  if (!response.ok) {
    const error =
      typeof result === 'object' && result !== null
        ? result as { message?: unknown; msg?: unknown }
        : {};
    const message =
      (typeof error.message === 'string' && error.message) ||
      (typeof error.msg === 'string' && error.msg) ||
      `Auth Admin devolvió un error (${response.status}).`;
    throw new AuthAdminError(message, response.status);
  }
  return result;
}

export default {
  fetch: withSupabase({ auth: 'user' }, async (request, ctx) => {
    if (request.method === 'OPTIONS') {
      return new Response('ok', { headers: corsHeaders });
    }
    if (request.method !== 'POST') {
      return jsonResponse({ error: 'Método no permitido.' }, 405);
    }

    try {
      const { data: auth, error: authError } = await ctx.supabase.auth.getUser();
      if (authError || !auth.user) {
        return jsonResponse({ error: 'Inicia sesión para continuar.' }, 401);
      }
      if (!hasSuperuserRole(auth.user.app_metadata)) {
        return jsonResponse({ error: 'Se requiere acceso de superusuario.' }, 403);
      }

      let body: unknown;
      try {
        body = await request.json();
      } catch {
        return jsonResponse({ error: 'Solicitud JSON no válida.' }, 400);
      }
      if (typeof body !== 'object' || body === null || !('action' in body)) {
        return jsonResponse({ error: 'Solicitud no válida.' }, 400);
      }
      const input = body as Record<string, unknown>;

      if (input.action === 'list') {
        const users: AdminUser[] = [];
        for (let page = 1; ; page++) {
          const result = await authAdminRequest(
            `users?page=${page}&per_page=100`,
          ) as { users?: AdminUser[] };
          const batch = result.users;
          if (!Array.isArray(batch)) {
            throw new Error('Auth Admin devolvió una lista de usuarios no válida.');
          }
          users.push(...batch);
          if (batch.length < 100) break;
        }
        return jsonResponse({
          users: users.map(({ id, email, banned_until }) => ({
            id,
            email,
            banned_until,
          })),
        });
      }

      const userId = input.user_id;
      if (
        typeof userId !== 'string' ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
          .test(userId)
      ) {
        return jsonResponse({ error: 'Usuario no válido.' }, 400);
      }
      if (
        userId === auth.user.id &&
        (input.action === 'delete' ||
          (input.action === 'set_banned' && input.banned === true))
      ) {
        return jsonResponse(
          { error: 'No puedes desactivar ni eliminar tu propia cuenta.' },
          400,
        );
      }

      if (input.action === 'update') {
        const updates: Record<string, string> = {};
        if (input.email !== undefined) {
          if (
            typeof input.email !== 'string' ||
            !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(input.email.trim())
          ) {
            return jsonResponse({ error: 'Correo no válido.' }, 400);
          }
          updates.email = input.email.trim();
        }
        if (input.password !== undefined) {
          if (typeof input.password !== 'string' || input.password.length < 8) {
            return jsonResponse(
              { error: 'La contraseña debe tener al menos 8 caracteres.' },
              400,
            );
          }
          updates.password = input.password;
        }
        if (Object.keys(updates).length === 0) {
          return jsonResponse({ error: 'No hay cambios que guardar.' }, 400);
        }
        await authAdminRequest(`users/${userId}`, 'PUT', updates);
        return jsonResponse({ updated: true });
      }

      if (input.action === 'set_banned') {
        if (typeof input.banned !== 'boolean') {
          return jsonResponse({ error: 'Estado de cuenta no válido.' }, 400);
        }
        await authAdminRequest(`users/${userId}`, 'PUT', {
          ban_duration: input.banned ? '876000h' : 'none',
        });
        return jsonResponse({ updated: true });
      }

      if (input.action === 'delete') {
        const { data: ownedTrips, error: ownedTripsError } = await ctx.supabase
          .from('trip_members')
          .select('trip_id')
          .eq('user_id', userId)
          .eq('role', 'propietario');
        if (ownedTripsError) throw new Error(ownedTripsError.message);
        if (ownedTrips.length > 0) {
          return jsonResponse(
            {
              error:
                'Transfiere primero la propiedad de sus viajes antes de eliminar esta cuenta.',
            },
            409,
          );
        }
        await authAdminRequest(`users/${userId}`, 'DELETE');
        return jsonResponse({ deleted: true });
      }

      return jsonResponse({ error: 'Acción no válida.' }, 400);
    } catch (error) {
      if (error instanceof AuthAdminError) {
        return jsonResponse({ error: error.message }, error.status);
      }
      console.error('Superuser account operation failed:', error);
      return jsonResponse(
        { error: 'No se pudo completar la operación de administración.' },
        500,
      );
    }
  }),
};
