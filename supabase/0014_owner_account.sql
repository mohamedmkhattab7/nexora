-- NEXORA 0014_owner_account.sql
-- Creates the owner (admin) account once. Safe to run again: if the email already exists it is only promoted to admin
-- (its password is NOT changed). The file holds a bcrypt hash only, never the password itself.
-- Change the password later: Supabase > Authentication > Users > the user > Send password recovery / Reset password.
create extension if not exists pgcrypto with schema extensions;

do $$
declare
  v_email text := 'mmkhattab116@gmail.com';
  v_hash  text := '$2a$10$B.XlyY15wt35cpOat4AMqu.woWOQ2hSK2K1hrooSxOBGyNlzUs8Ki';
  v_id    uuid;
begin
  select id into v_id from auth.users where lower(email) = lower(v_email);
  if v_id is null then
    v_id := gen_random_uuid();
    insert into auth.users(instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                           raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                           confirmation_token, email_change, email_change_token_new, recovery_token)
    values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email, v_hash, now(),
            '{"provider":"email","providers":["email"]}', '{"role":"other","name":"NEXORA Owner"}', now(), now(),
            '', '', '', '');
    insert into auth.identities(id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), v_id, v_id::text,
            jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true),
            'email', now(), now(), now());
  end if;
  -- the sign-up trigger makes a normal profile; promote it (auth.uid() is null here, so protect_profile lets it through)
  update public.profiles set role = 'admin', verified = 'Verified', name = coalesce(nullif(name, ''), 'NEXORA Owner') where id = v_id;
end $$;
