import { withSupabase } from '@supabase/server';

import { jsonResponse, webAppUrl } from '../_shared/stripe.ts';

export default {
  fetch: withSupabase({ auth: 'user' }, async (request, ctx) => {
    if (request.method === 'OPTIONS') {
      return new Response('ok', { headers: jsonResponse({}).headers });
    }
    if (request.method !== 'POST') {
      return jsonResponse({ error: 'Método no permitido.' }, 405);
    }

    try {
      const { data: auth, error: authError } = await ctx.supabase.auth.getUser();
      if (authError || !auth.user) {
        return jsonResponse({ error: 'Inicia sesión para continuar.' }, 401);
      }

      const body = await request.json();
      const token = body?.token;
      if (typeof token !== 'string' || !/^[0-9a-f]{64}$/i.test(token)) {
        return jsonResponse({ error: 'Invitación no válida.' }, 400);
      }

      const digest = await crypto.subtle.digest(
        'SHA-256',
        new TextEncoder().encode(token),
      );
      const tokenHash = `\\x${Array.from(new Uint8Array(digest), (byte) =>
        byte.toString(16).padStart(2, '0')
      ).join('')}`;
      const { data: invitation, error: invitationError } = await ctx.supabase
        .from('trip_invitations')
        .select(
          'email,created_by,expires_at,used_at,revoked_at',
        )
        .eq('token_hash', tokenHash)
        .maybeSingle();
      if (invitationError) throw new Error(invitationError.message);
      if (!invitation || invitation.created_by !== auth.user.id) {
        return jsonResponse({ error: 'Invitación no válida.' }, 404);
      }
      if (
        invitation.used_at ||
        invitation.revoked_at ||
        Date.parse(invitation.expires_at) <= Date.now()
      ) {
        return jsonResponse(
          { error: 'La invitación ya no está disponible.' },
          409,
        );
      }

      const supabaseUrl = Deno.env.get('SUPABASE_URL');
      const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
      if (!supabaseUrl || !serviceRoleKey) {
        throw new Error(
          'Faltan SUPABASE_URL o SUPABASE_SERVICE_ROLE_KEY en Supabase.',
        );
      }
      const inviteUrl = webAppUrl({ invite: token });
      const authUrl = new URL('/auth/v1/invite', supabaseUrl);
      authUrl.searchParams.set('redirect_to', inviteUrl);
      const response = await fetch(authUrl, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${serviceRoleKey}`,
          apikey: serviceRoleKey,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          email: invitation.email,
        }),
      });
      if (!response.ok) {
        const responseBody = await response.text();
        console.error(
          'Supabase Auth invite failed:',
          response.status,
          responseBody,
        );
        throw new Error('Supabase Auth no pudo enviar la invitación.');
      }
      return jsonResponse({ sent: true });
    } catch (error) {
      console.error('Trip invitation email failed:', error);
      return jsonResponse(
        { error: 'No se pudo enviar el correo de invitación.' },
        500,
      );
    }
  }),
};
