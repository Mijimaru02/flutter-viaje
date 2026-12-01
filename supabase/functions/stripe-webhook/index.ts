import { withSupabase } from '@supabase/server';
import Stripe from 'stripe';

import { stripeV1, stripeSecretKey, jsonResponse } from '../_shared/stripe.ts';

interface SettlementRow {
  id: string;
  amount_cents: number;
  payer_id: string;
  recipient_id: string;
  status: string;
  stripe_checkout_session_id: string | null;
}

interface StripeAccountRow {
  stripe_account_id: string;
}

interface PaymentIntent {
  latest_charge: string | { id: string } | null;
}

interface StripeTransfer {
  id: string;
}

const cryptoProvider = Stripe.createSubtleCryptoProvider();

export default {
  fetch: withSupabase({ auth: 'none' }, async (request, ctx) => {
    if (request.method !== 'POST') {
      return new Response('Method not allowed', { status: 405 });
    }

    const signature = request.headers.get('stripe-signature');
    const webhookSecret = Deno.env.get('STRIPE_WEBHOOK_SECRET');
    if (!signature || !webhookSecret) {
      return new Response('Webhook configuration missing', { status: 400 });
    }

    let stripe: Stripe;
    try {
      stripe = new Stripe(stripeSecretKey());
    } catch (error) {
      console.error('Stripe webhook configuration failed:', error);
      return new Response('Stripe configuration missing', { status: 500 });
    }

    let event: Stripe.Event;
    try {
      const rawBody = await request.text();
      event = await stripe.webhooks.constructEventAsync(
        rawBody,
        signature,
        webhookSecret,
        undefined,
        cryptoProvider,
      );
    } catch (error) {
      console.error('Stripe webhook signature verification failed:', error);
      return new Response('Invalid Stripe signature', { status: 400 });
    }

    try {
      if (event.type === 'checkout.session.expired') {
        const session = event.data.object as Stripe.Checkout.Session;
        const settlementId = session.metadata?.settlement_id;
        if (settlementId) {
          const { error } = await ctx.supabaseAdmin
            .from('trip_settlements')
            .update({ status: 'expired', updated_at: new Date().toISOString() })
            .eq('id', settlementId)
            .eq('stripe_checkout_session_id', session.id)
            .eq('status', 'pending');
          if (error) throw new Error(error.message);
        }
      }

      if (event.type === 'checkout.session.completed') {
        const session = event.data.object as Stripe.Checkout.Session;
        const settlementId = session.metadata?.settlement_id;
        if (!settlementId || session.payment_status !== 'paid') {
          return jsonResponse({ received: true });
        }

        const { data: settlement, error: settlementError } =
          await ctx.supabaseAdmin
            .from('trip_settlements')
            .select(
              'id,amount_cents,payer_id,recipient_id,status,stripe_checkout_session_id',
            )
            .eq('id', settlementId)
            .maybeSingle();
        if (settlementError) throw new Error(settlementError.message);
        const row = settlement as SettlementRow | null;
        if (
          !row ||
          row.amount_cents !== session.amount_total ||
          session.currency !== 'eur' ||
          session.client_reference_id !== row.id ||
          (row.stripe_checkout_session_id &&
            row.stripe_checkout_session_id !== session.id)
        ) {
          throw new Error('El Checkout no coincide con la liquidación guardada.');
        }
        if (row.status === 'transferred') {
          return jsonResponse({ received: true });
        }

        const paymentIntentId =
          typeof session.payment_intent === 'string'
            ? session.payment_intent
            : session.payment_intent?.id;
        if (!paymentIntentId) {
          throw new Error('Checkout no incluye PaymentIntent.');
        }

        const { error: paymentUpdateError } = await ctx.supabaseAdmin
          .from('trip_settlements')
          .update({
            status: 'payment_received',
            stripe_checkout_session_id: session.id,
            stripe_payment_intent_id: paymentIntentId,
            updated_at: new Date().toISOString(),
          })
          .eq('id', row.id)
          .in('status', ['pending', 'expired', 'payment_received']);
        if (paymentUpdateError) throw new Error(paymentUpdateError.message);

        const intent = await stripeV1<PaymentIntent>(
          `/v1/payment_intents/${encodeURIComponent(paymentIntentId)}?expand%5B%5D=latest_charge`,
        );
        const chargeId =
          typeof intent.latest_charge === 'string'
            ? intent.latest_charge
            : intent.latest_charge?.id;
        if (!chargeId) throw new Error('PaymentIntent no tiene un cargo confirmado.');

        const { data: recipient, error: recipientError } =
          await ctx.supabaseAdmin
            .from('stripe_accounts')
            .select('stripe_account_id')
            .eq('user_id', row.recipient_id)
            .maybeSingle();
        if (recipientError) throw new Error(recipientError.message);
        const recipientAccount = recipient as StripeAccountRow | null;
        if (!recipientAccount) {
          throw new Error('No se encontró la cuenta Connect del destinatario.');
        }

        const transferParams = new URLSearchParams({
          amount: String(row.amount_cents),
          currency: 'eur',
          destination: recipientAccount.stripe_account_id,
          source_transaction: chargeId,
          transfer_group: `settlement_${row.id}`,
        });
        const transfer = await stripeV1<StripeTransfer>(
          '/v1/transfers',
          transferParams,
          `settlement-transfer-${row.id}`,
        );

        const { error: transferUpdateError } = await ctx.supabaseAdmin
          .from('trip_settlements')
          .update({
            status: 'transferred',
            stripe_transfer_id: transfer.id,
            completed_at: new Date().toISOString(),
            updated_at: new Date().toISOString(),
          })
          .eq('id', row.id)
          .eq('status', 'payment_received');
        if (transferUpdateError) throw new Error(transferUpdateError.message);
      }

      return jsonResponse({ received: true });
    } catch (error) {
      console.error('Stripe webhook processing failed:', error);
      return jsonResponse(
        { error: error instanceof Error ? error.message : 'Webhook failed.' },
        500,
      );
    }
  }),
};
