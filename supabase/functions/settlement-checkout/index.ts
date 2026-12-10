import { withSupabase } from '@supabase/server';

import {
  jsonResponse,
  stripeV1,
  stripeV2,
  webAppUrl,
} from '../_shared/stripe.ts';

interface Reservation {
  settlement_id: string;
  amount_cents: number;
  settlement_status: string;
  checkout_session_id: string | null;
  reservation_expires_at: string;
}

interface StripeAccount {
  configuration?: {
    merchant?: {
      capabilities?: {
        card_payments?: { status?: string };
        stripe_balance?: {
          payouts?: { status?: string };
        };
      };
    };
  };
}

interface CheckoutSession {
  id: string;
  url: string | null;
  status: string;
}

async function reserve(
  admin: {
    rpc: (
      functionName: string,
      parameters: Record<string, string>,
    ) => PromiseLike<{
      data: Reservation[] | null;
      error: { message: string } | null;
    }>;
  },
  tripId: string,
  payerId: string,
  recipientId: string,
): Promise<Reservation> {
  const { data, error } = await admin.rpc('reserve_trip_settlement', {
    p_trip_id: tripId,
    p_payer_id: payerId,
    p_recipient_id: recipientId,
  });
  if (error) throw new Error(error.message);
  if (!data?.[0]) throw new Error('No se pudo reservar el pago.');
  return data[0];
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
        return jsonResponse({ error: 'Inicia sesión para pagar.' }, 401);
      }

      const body = await request.json();
      const tripId = body?.trip_id;
      const recipientId = body?.recipient_id;
      if (
        typeof tripId !== 'string' ||
        typeof recipientId !== 'string' ||
        !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(tripId) ||
        !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(recipientId)
      ) {
        return jsonResponse({ error: 'Viaje o destinatario no válido.' }, 400);
      }
      if (recipientId === auth.user.id) {
        return jsonResponse({ error: 'No puedes pagarte a ti mismo.' }, 400);
      }

      const { data: membership, error: membershipError } = await ctx.supabase
        .from('trip_members')
        .select('trip_id')
        .eq('trip_id', tripId)
        .eq('user_id', auth.user.id)
        .maybeSingle();
      if (membershipError) throw new Error(membershipError.message);
      if (!membership) {
        return jsonResponse({ error: 'No perteneces a este viaje.' }, 403);
      }

      const { data: recipientMembership, error: recipientError } =
        await ctx.supabase
          .from('trip_members')
          .select('user_id')
          .eq('trip_id', tripId)
          .eq('user_id', recipientId)
          .maybeSingle();
      if (recipientError) throw new Error(recipientError.message);
      if (!recipientMembership) {
        return jsonResponse(
          { error: 'El destinatario no pertenece a este viaje.' },
          400,
        );
      }

      const { data: recipientAccount, error: accountError } =
        await ctx.supabaseAdmin
          .from('stripe_accounts')
          .select('stripe_account_id')
          .eq('user_id', recipientId)
          .maybeSingle();
      if (accountError) throw new Error(accountError.message);
      if (!recipientAccount) {
        return jsonResponse(
          { error: 'El destinatario aún debe configurar Stripe Connect.' },
          409,
        );
      }

      const account = await stripeV2<StripeAccount>(
        `/v2/core/accounts/${encodeURIComponent(recipientAccount.stripe_account_id)}?include[0]=configuration.merchant`,
        'GET',
      );
      if (
        account.configuration?.merchant?.capabilities?.card_payments
          ?.status !== 'active' ||
        account.configuration?.merchant?.capabilities?.stripe_balance
          ?.payouts?.status !== 'active'
      ) {
        return jsonResponse(
          { error: 'El destinatario debe completar la verificación de Stripe.' },
          409,
        );
      }

      let reservation = await reserve(
        ctx.supabaseAdmin,
        tripId,
        auth.user.id,
        recipientId,
      );
      if (reservation.settlement_status === 'payment_received') {
        return jsonResponse(
          { error: 'El pago se recibió y la transferencia está en curso.' },
          409,
        );
      }

      if (reservation.checkout_session_id) {
        const existing = await stripeV1<CheckoutSession>(
          `/v1/checkout/sessions/${encodeURIComponent(reservation.checkout_session_id)}`,
        );
        if (existing.status === 'open' && existing.url) {
          return jsonResponse({ url: existing.url });
        }
        if (existing.status === 'complete') {
          return jsonResponse(
            { error: 'El pago está completándose. Actualiza los gastos en unos segundos.' },
            409,
          );
        }
        const { error: expireError } = await ctx.supabaseAdmin
          .from('trip_settlements')
          .update({ status: 'expired', updated_at: new Date().toISOString() })
          .eq('id', reservation.settlement_id)
          .eq('status', 'pending');
        if (expireError) throw new Error(expireError.message);
        reservation = await reserve(
          ctx.supabaseAdmin,
          tripId,
          auth.user.id,
          recipientId,
        );
      }

      const expiresAt =
        Math.floor(Date.parse(reservation.reservation_expires_at) / 1000) -
        15 * 60;
      if (
        !Number.isFinite(expiresAt) ||
        expiresAt < Math.floor(Date.now() / 1000) + 30 * 60
      ) {
        return jsonResponse(
          { error: 'La reserva de pago ha caducado. Vuelve a intentarlo.' },
          409,
        );
      }
      const params = new URLSearchParams({
        mode: 'payment',
        'success_url': webAppUrl({ stripe_settlement: 'return' }),
        'cancel_url': webAppUrl({ stripe_settlement: 'cancel' }),
        'client_reference_id': reservation.settlement_id,
        'expires_at': String(expiresAt),
        'line_items[0][price_data][currency]': 'eur',
        'line_items[0][price_data][unit_amount]': String(
          reservation.amount_cents,
        ),
        'line_items[0][price_data][product_data][name]':
          'Liquidación de gastos del viaje',
        'line_items[0][price_data][product_data][description]':
          'Reembolso de gastos compartidos',
        'line_items[0][quantity]': '1',
        'payment_method_types[0]': 'card',
        'metadata[settlement_id]': reservation.settlement_id,
        'payment_intent_data[metadata][settlement_id]':
          reservation.settlement_id,
        'payment_intent_data[transfer_group]':
          `settlement_${reservation.settlement_id}`,
      });
      const session = await stripeV1<CheckoutSession>(
        '/v1/checkout/sessions',
        params,
        `settlement-checkout-${reservation.settlement_id}`,
      );
      if (!session.url) {
        throw new Error('Stripe no devolvió una dirección de pago.');
      }

      const { error: updateError } = await ctx.supabaseAdmin
        .from('trip_settlements')
        .update({
          stripe_checkout_session_id: session.id,
          updated_at: new Date().toISOString(),
        })
        .eq('id', reservation.settlement_id)
        .eq('status', 'pending');
      if (updateError) throw new Error(updateError.message);

      return jsonResponse({ url: session.url });
    } catch (error) {
      console.error('Settlement checkout failed:', error);
      return jsonResponse(
        {
          error: error instanceof Error
            ? error.message
            : 'No se pudo iniciar el pago.',
        },
        500,
      );
    }
  }),
};
