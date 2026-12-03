import { withSupabase } from '@supabase/server';

import { jsonResponse, webAppUrl } from '../_shared/stripe.ts';

function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (character) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  })[character]!);
}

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
      const { data: invitation, error: invitationError } = await ctx.supabaseAdmin
        .from('trip_invitations')
        .select(
          'email,role,created_by,expires_at,used_at,revoked_at,trips(title,destination)',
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

      const emailApiKey = Deno.env.get('RESEND_API_KEY');
      const emailFrom = Deno.env.get('EMAIL_FROM');
      if (!emailApiKey || !emailFrom) {
        throw new Error('Configura RESEND_API_KEY y EMAIL_FROM en Supabase.');
      }
      const trip = invitation.trips as {
        title: string;
        destination: string;
      };
      const inviteUrl = webAppUrl({ invite: token });
      const title = escapeHtml(trip.title);
      const destination = escapeHtml(trip.destination);
      const role = invitation.role === 'editor' ? 'editor' : 'lector';
      const response = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${emailApiKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          from: emailFrom,
          to: [invitation.email],
          subject: `Te han invitado al viaje ${trip.title}`,
          html: `<p>Te han invitado a unirte al viaje <strong>${title}</strong> (${destination}) como ${role}.</p><p><a href="${escapeHtml(inviteUrl)}">Unirme al viaje</a></p><p>Inicia sesión con ${escapeHtml(invitation.email)} para aceptar la invitación.</p>`,
          text: `Te han invitado a unirte al viaje ${trip.title} (${trip.destination}) como ${role}.\n\nAbre este enlace e inicia sesión con ${invitation.email} para aceptar la invitación:\n${inviteUrl}`,
        }),
      });
      if (!response.ok) {
        console.error('Resend email request failed:', response.status);
        return jsonResponse(
          { error: 'No se pudo enviar el correo de invitación.' },
          502,
        );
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
