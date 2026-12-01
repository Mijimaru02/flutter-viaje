import { withSupabase } from '@supabase/server';

import { jsonResponse, stripeV2, webAppUrl } from '../_shared/stripe.ts';

interface StripeAccount {
  configuration?: {
    recipient?: {
      capabilities?: {
        stripe_balance?: {
          stripe_transfers?: { status?: string };
        };
      };
    };
  };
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
      const action = body?.action;
      if (action !== 'status' && action !== 'onboard') {
        return jsonResponse({ error: 'Acción no válida.' }, 400);
      }

      const { data: savedAccount, error: savedAccountError } =
        await ctx.supabaseAdmin
          .from('stripe_accounts')
          .select('stripe_account_id')
          .eq('user_id', auth.user.id)
          .maybeSingle();
      if (savedAccountError) throw new Error(savedAccountError.message);
      let readiness = { hasAccount: false, ready: false };
      if (savedAccount) {
        const account = await stripeV2<StripeAccount>(
          `/v2/core/accounts/${encodeURIComponent(savedAccount.stripe_account_id)}?include%5B%5D=configuration.recipient`,
          'GET',
        );
        readiness = {
          hasAccount: true,
          ready:
            account.configuration?.recipient?.capabilities?.stripe_balance
              ?.stripe_transfers?.status === 'active',
        };
      }
      if (action === 'status') {
        return jsonResponse(readiness);
      }

      const { data: profile, error: profileError } = await ctx.supabase
        .from('profiles')
        .select('display_name')
        .eq('id', auth.user.id)
        .single();
      if (profileError) throw new Error(profileError.message);
      if (!auth.user.email) {
        return jsonResponse(
          { error: 'La cuenta necesita un correo verificado para Connect.' },
          400,
        );
      }

      let accountId: string;
      if (savedAccount) {
        accountId = savedAccount.stripe_account_id;
      } else {
        const account = await stripeV2<{ id: string }>(
          '/v2/core/accounts',
          'POST',
          {
            contact_email: auth.user.email,
            display_name: profile.display_name,
            identity: { country: 'es', entity_type: 'individual' },
            configuration: {
              recipient: {
                capabilities: {
                  stripe_balance: {
                    stripe_transfers: { requested: true },
                  },
                },
              },
            },
            defaults: {
              currency: 'eur',
              locales: ['es-ES'],
              responsibilities: {
                fees_collector: 'application',
                losses_collector: 'application',
              },
            },
            dashboard: 'express',
            include: ['configuration.recipient', 'identity', 'requirements'],
          },
          `connect-account-${auth.user.id}`,
        );
        accountId = account.id;
        const { error: insertError } = await ctx.supabaseAdmin
          .from('stripe_accounts')
          .upsert(
            { user_id: auth.user.id, stripe_account_id: accountId },
            { onConflict: 'user_id' },
          );
        if (insertError) throw new Error(insertError.message);
      }

      const accountLink = await stripeV2<{ url: string }>(
        '/v2/core/account_links',
        'POST',
        {
          account: accountId,
          use_case: {
            type: 'account_onboarding',
            account_onboarding: {
              configurations: ['recipient'],
              refresh_url: webAppUrl({ stripe_connect: 'refresh' }),
              return_url: webAppUrl({ stripe_connect: 'return' }),
            },
          },
        },
      );
      return jsonResponse({ url: accountLink.url });
    } catch (error) {
      console.error('Connect onboarding failed:', error);
      return jsonResponse(
        {
          error: error instanceof Error
            ? error.message
            : 'No se pudo preparar Stripe Connect.',
        },
        500,
      );
    }
  }),
};
