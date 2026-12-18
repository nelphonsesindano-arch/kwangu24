-- KWANGU 003 : KWANGU AI CORE (réglages et journal des appels). Accès réservé aux fonctions serveur (clé de service) : aucune règle pour le navigateur.
create table if not exists public.ai_settings(key text primary key, value jsonb not null, updated_by uuid, updated_at timestamptz not null default now());
create table if not exists public.ai_calls(id bigserial primary key, user_id uuid, task text not null, provider text, model text, status text not null, error_code text, latency_ms int, input_tokens int, output_tokens int, created_at timestamptz not null default now());
create index if not exists ai_calls_user_day on public.ai_calls(user_id, created_at);
create index if not exists ai_calls_day on public.ai_calls(created_at);
alter table public.ai_settings enable row level security;
alter table public.ai_calls enable row level security;
-- Valeurs de départ prudentes (à ajuster d'après les limites réelles affichées dans Google AI Studio pour votre projet).
insert into public.ai_settings(key,value) values ('ai_enabled','true'),('user_rpd','20'),('global_rpm','5'),('global_rpd','200') on conflict (key) do nothing;
