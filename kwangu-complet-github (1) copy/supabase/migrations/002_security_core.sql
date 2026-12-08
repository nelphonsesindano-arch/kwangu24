-- KWANGU 002 : double authentification OBLIGATOIRE pour le Super Admin (vérifiée par le serveur).
-- AVANT de l'exécuter : connectez-vous au site avec le compte propriétaire et activez la double authentification sur /securite-2fa.
-- Secours si vous perdez votre application : Supabase > Authentication > Users > votre compte > supprimer le facteur MFA.
create or replace function public.kw_is_super() returns boolean language sql stable security definer set search_path=public as
$$ select coalesce(kw_role()='super',false) and coalesce(auth.jwt()->>'aal','')='aal2' $$;
