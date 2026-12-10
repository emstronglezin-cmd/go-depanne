-- Go Dépanne — cible FCM par identifiant d'installation (FID).
--
-- Contexte : firebase_messaging 17 (et firebase-messaging 25.1 côté natif)
-- déprécie `getToken()` / `onTokenRefresh()` / `deleteToken()` au profit de
-- `register()` / `onRegistered` / `unregister()`, qui renvoient un **Firebase
-- Installation ID (FID)**. L'API FCM HTTP v1 déprécie `message.token` au profit
-- de `message.fid`. Le serveur doit donc savoir ce que contient chaque
-- ligne de `device_tokens` :
--
--   * `fid`                : installation enregistrée par l'application 1.4.0+ ;
--   * `registration_token` : ancienne installation (valeur par défaut, pour ne
--                            rien casser sur un parc existant).
--
-- Aucune donnée n'est supprimée : la colonne a une valeur par défaut, et
-- `dispatch-push` continue d'envoyer `message.token` pour ces lignes.

alter table public.device_tokens
  add column if not exists token_kind text not null default 'registration_token';

alter table public.device_tokens
  drop constraint if exists device_tokens_token_kind_check;

alter table public.device_tokens
  add constraint device_tokens_token_kind_check
  check (token_kind in ('fid', 'registration_token'));

comment on column public.device_tokens.token_kind is
  'Nature de device_tokens.token : firebase installation id (fid) ou jeton d''enregistrement FCM (registration_token).';

-- L'application n'a pas besoin de choisir : toute nouvelle ligne écrite par le
-- client est un FID. La contrainte par défaut reste permissive pour les
-- anciennes versions de l'application, qui n'envoient pas la colonne.
create or replace function public.device_tokens_default_kind()
returns trigger
language plpgsql
as $$
begin
  if new.token_kind is null or new.token_kind = '' then
    new.token_kind := 'registration_token';
  end if;
  return new;
end;
$$;

drop trigger if exists device_tokens_default_kind on public.device_tokens;
create trigger device_tokens_default_kind
  before insert or update on public.device_tokens
  for each row execute function public.device_tokens_default_kind();

-- Un appareil réinstallé peut présenter un FID déjà connu sous un autre compte :
-- l'unicité porte déjà sur `token`, rien à ajouter.
create index if not exists device_tokens_kind_active
  on public.device_tokens (token_kind)
  where invalid_at is null;
