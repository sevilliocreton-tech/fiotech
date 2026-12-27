# FioTech

Stand: module 1 (fundament, inloggen, gebruikers en rollen). Nog niet op Supabase uitgevoerd.

## Installeren op een development-project
1. Maak een Supabase-project aan. Zet onder Authentication: openbare registratie UIT, TOTP-2FA AAN, minimale wachtwoordlengte 12, Site URL = adres van de webapp.
2. `supabase link`, daarna `supabase db push` (migraties 0001 t/m 0008).
3. `supabase secrets set APP_URL=https://<adres-webapp>` en `supabase functions deploy invite-user`.
4. Maak uw eigen gebruiker aan onder Authentication en voer `supabase/bootstrap/first_director.sql` uit (e-mailadres invullen).
5. `npm install`, dan `SUPABASE_URL=... SUPABASE_PUBLISHABLE_KEY=... npm run build:web`. Publiceer `apps/web/dist`.

Gebruik nooit de service-role key in de webapp. `supabase/tests/00_supabase_stub.sql` is alleen voor lokale tests.

## Controleren
- `npm test` : logica
- `npm run typecheck` : types (nodig: `npm install`)
- `npm run test:db` : database, met lokale PostgreSQL 16

## Handmatige controle na installatie
- [ ] Directeur logt in en moet 2FA instellen.
- [ ] Uitnodiging komt aan; wachtwoord kiezen werkt; status wordt Actief.
- [ ] Medewerker ziet geen Gebruikers of Loon.
- [ ] Geblokkeerde gebruiker ziet geen gegevens.
- [ ] Wachtwoord herstellen werkt, ook met 2FA.
