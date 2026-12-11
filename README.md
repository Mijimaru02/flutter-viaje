# Viaje en Común

Aplicación Flutter para organizar viajes compartidos con Supabase Auth, PostgreSQL, Storage privado y Realtime.

## Módulos

- `lib/features/auth`: registro, inicio/cierre de sesión y recuperación de contraseña.
- `lib/features/trips`: lista, creación, archivo/reactivación, miembros e invitaciones.
- `lib/features/itinerary`: agenda por días, edición por rol/autor, filtros y Supabase Realtime.
- `lib/features/expenses`: gastos, reparto igualitario/personalizado y balances calculados en céntimos.
- `lib/features/documents`: subida, consulta y eliminación de documentos en un bucket privado.
- `supabase/migrations`: esquema, funciones transaccionales, RLS y políticas de Storage.

La app usa `setState` y `Navigator` de Flutter; no incorpora un framework externo de estado o rutas. La lógica monetaria está en `lib/features/expenses/expense_calculator.dart` y se puede probar sin iniciar la interfaz.

## Configuración de Supabase

1. Crea un proyecto Supabase y habilita Auth con correo y contraseña. En proyectos con confirmación de correo, verifica cada cuenta antes de iniciar sesión.
   Configura la URL del sitio y las redirecciones permitidas de Auth: el origen web usado por la app, `https://<origen-web>/?type=recovery` para la recuperación web (en local, permite también `http://localhost:<puerto>/**`) y `com.example.viajeencomun://reset-callback` para Android/iOS. El enlace abre la pantalla de nueva contraseña. Si cambias el identificador de paquete, actualiza también este esquema en Android, iOS y Auth.
2. Ejecuta todos los archivos de `supabase/migrations` en orden cronológico en el SQL Editor del proyecto. Crean las tablas, las restricciones, las funciones transaccionales, las políticas RLS y el bucket privado `trip-documents`.
3. Para cargar datos de demostración, crea primero estas tres cuentas en **Authentication > Users > Add user**. Usa exactamente estos correos y establece una contraseña para cada cuenta:
   - `lucia@viaje.test` — propietaria
   - `ana@viaje.test` — editora
   - `marcos@viaje.test` — lector
   
   Si Auth exige confirmar el correo, marca las cuentas como confirmadas al crearlas. La migración genera sus perfiles automáticamente. Después ejecuta `supabase/seed.sql` en el SQL Editor. El seed crea un viaje compartido (incluye el ejemplo de balance), otro viaje privado y una actividad. Estas cuentas son solo para pruebas; no guardes sus contraseñas en el repositorio.
4. Configura `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY` en el archivo `.env` de la raíz del proyecto usando la URL y la clave publicable del Dashboard. Son valores de cliente que se incluyen en la app; no pongas `service_role`, claves secretas ni contraseñas ahí.
5. Para enviar invitaciones por correo, configura `WEB_APP_URL` (URL HTTPS de la app web) en los secretos de Edge Functions. La función usa la API de invitaciones de Supabase Auth, por lo que el correo se envía mediante el SMTP configurado en **Authentication > SMTP Settings** (por ejemplo, Google) y no necesita `RESEND_API_KEY` ni `EMAIL_FROM`. Despliega la función:

   ```powershell
   npx.cmd supabase functions deploy send-trip-invitation
   ```

   El enlace del correo abre la app web con la invitación pendiente; el usuario debe iniciar sesión con el correo invitado. Si el envío falla, la invitación sigue creada y la app muestra el código para compartir manualmente.

6. Para habilitar la administración, crea una cuenta normal en **Authentication > Users** y asígnale el rol en el SQL Editor (sustituye el correo):

   ```sql
   update auth.users
   set raw_app_meta_data =
     coalesce(raw_app_meta_data, '{}'::jsonb) || '{"role":"superuser"}'::jsonb
   where email = 'admin@tu-dominio';
   ```

   Cierra y vuelve a iniciar sesión con esa cuenta para renovar el token. La aplicación mostrará **Administración**, desde donde se pueden editar viajes y perfiles, cambiar correos/contraseñas, desactivar cuentas y solicitar su eliminación. La migración `20261210151730_superuser_admin.sql` habilita los permisos RLS. Los cambios posteriores al rol se aplican al renovar el token; una sesión existente puede conservar los permisos hasta que expire. Despliega la función que aplica cambios de Auth usando la clave privilegiada solo en el servidor:

   ```powershell
   npx.cmd supabase functions deploy admin-users
   ```

   No añadas `service_role` ni contraseñas de administrador a `.env` o al código Flutter. Las cuentas propietarias de viajes no se pueden eliminar hasta transferir la propiedad; otras cuentas también pueden quedar protegidas por referencias a datos de viajes. Desactívalas para conservar la integridad de esos datos.

El esquema asocia pagador, creador y participantes a miembros del mismo viaje mediante claves foráneas compuestas. La aceptación de invitaciones y el guardado de gasto/repartos se ejecutan en funciones PostgreSQL; el token de invitación se almacena como hash. Las políticas RLS aplican roles y autoría también si se llama a la API sin pasar por Flutter. El bucket no es público y sus políticas limitan lectura, subida y borrado por viaje/rol.

## Liquidación de gastos con Stripe (solo pruebas)

La liquidación cobra al deudor mediante Stripe Checkout y transfiere el importe al acreedor con Stripe Connect. El acreedor debe completar el onboarding de Connect; el deudor solo necesita pagar. Stripe cobra las comisiones y asume los saldos negativos de las cuentas conectadas; la plataforma mantiene las responsabilidades de reembolsos y disputas. Las cuentas conectadas usan la configuración `merchant` y el Dashboard Express de Stripe.

Antes de probarlo:

1. Usa una cuenta de Stripe en modo de pruebas y confirma que Connect está habilitado para la plataforma.
2. Aplica la migración `supabase/migrations/20261201191246_add_stripe_settlements.sql` al proyecto.
3. En los secretos de Edge Functions de Supabase, configura `STRIPE_SECRET_KEY` (`sk_test_...`) y `WEB_APP_URL` (origen HTTPS de la app web; se permite `localhost` en desarrollo). No pongas esos valores ni `STRIPE_WEBHOOK_SECRET` en el `.env` de Flutter ni en el repositorio.
4. Despliega las funciones desde la carpeta del proyecto:

   ```powershell
   npx.cmd supabase login
   npx.cmd supabase link --project-ref <project-ref>
   npx.cmd supabase functions deploy connect-onboard settlement-checkout
   npx.cmd supabase functions deploy stripe-webhook
   ```

5. En Stripe, crea un endpoint de webhook en modo de pruebas con URL `https://<project-ref>.supabase.co/functions/v1/stripe-webhook`. Suscribe los eventos `checkout.session.completed` y `checkout.session.expired`, copia el secreto de firma (`whsec_...`) a `STRIPE_WEBHOOK_SECRET` en Supabase y no lo compartas.
6. Ejecuta la app en web, configura Connect para el usuario acreedor e inicia un pago de prueba. Tras volver a la app, actualiza los gastos para ver el estado confirmado por el webhook.

El backend rechaza claves que no sean `sk_test_`; esto no es una integración lista para producción. No habilites pagos reales sin confirmar la elegibilidad del modelo con Stripe y revisar las responsabilidades financieras y operativas de la plataforma.

## Ejecutar

Desde `DI_UD1/viajeencomun`:

```powershell
flutter pub get
flutter run
```

La configuración `Viaje en Común` de `.vscode/launch.json` también carga `.env` al pulsar **F5**.

La clave publishable está diseñada para usarse en la app cliente y puede extraerse de la app compilada. En Windows, Flutter puede requerir activar **Developer Mode** para crear enlaces simbólicos al compilar plugins.

## Pruebas

```powershell
flutter test
flutter analyze
```

Las pruebas unitarias cubren el reparto por céntimos, los balances y el plan de liquidaciones, incluidas las reservas activas y los pagos completados.

## Demostración manual con dos sesiones

1. Inicia sesión como Lucía y crea un viaje; comprueba que aparece como propietaria.
2. Crea una invitación para Ana como editora y comprueba que recibe el correo. Abre su enlace e inicia sesión como Ana para unirte directamente. Intenta el mismo código con Marcos para comprobar que solo sirve para el correo invitado.
3. Abre la agenda en dos sesiones y añade/edita una actividad como Ana; verifica que la otra sesión se actualiza.
4. Comprueba que Marcos, como lector, no puede modificar la actividad y que la petición directa contra Supabase es rechazada.
5. Introduce los gastos de alojamiento y transporte del ejemplo; comprueba el total de 150,00 € y los saldos +80,00 €, −25,00 € y −55,00 €.
6. Sube y abre un PDF o imagen como miembro. Intenta descargarlo desde una cuenta que no pertenece al viaje y verifica el rechazo.
7. Archiva el viaje como Lucía y confirma que una escritura iniciada desde otra sesión ya no se acepta. Reactívalo para continuar.

Las comprobaciones de RLS y Storage deben ejecutarse contra el proyecto Supabase configurado; los tests locales no sustituyen esa verificación.

### Comprobaciones reproducibles de autorización

1. Crea una cuenta ajena al viaje. Como propietaria, copia el `id` de una actividad y el `storage_path` de un documento de demostración.
2. Inicia una sesión Flutter como Marcos (lector) y ejecuta una escritura directa con el cliente, sin pasar por la UI:

   ```dart
   final rows = await Supabase.instance.client
       .from('activities')
       .update({'title': 'Este cambio debe rechazarse'})
       .eq('id', '<activity-id>')
       .select('id');
   assert(rows.isEmpty);
   ```

   El `UPDATE` debe afectar cero filas por RLS; vuelve a consultar como propietaria y comprueba que el título no cambió.
3. Inicia sesión con la cuenta ajena y prueba la ruta conocida del archivo:

   ```dart
   await Supabase.instance.client.storage
       .from('trip-documents')
       .createSignedUrl('<storage_path>', 60);
   ```

   La llamada debe fallar por la política de Storage. Como miembro del viaje, la misma operación debe devolver una URL temporal.
