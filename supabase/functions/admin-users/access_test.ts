import { hasSuperuserRole } from './access.ts';

Deno.test('only the app metadata superuser role grants access', () => {
  if (
    !hasSuperuserRole({ role: 'superuser' }) ||
    hasSuperuserRole({ role: 'user' }) ||
    hasSuperuserRole(null)
  ) {
    throw new Error('Superuser role validation failed.');
  }
});
