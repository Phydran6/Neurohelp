-- Neurohelp – Kostenbremse für die KI, engere Rechte
--
-- 1. ai_usage: ein Zähler je Konto.
--
--    Begründung für die zusätzliche Speicherung (Konzept, Abschnitt 14
--    verlangt eine): Jede KI-Anfrage kostet uns Geld, und ein Konto kann
--    sich jeder anlegen. Ohne Zähler reicht ein einziges Konto und eine
--    Schleife, um eine beliebig hohe Rechnung zu erzeugen. Auf dem Gerät
--    lässt sich das nicht zählen – dort könnte es jeder zurücksetzen.
--
--    Gespeichert wird nur, WIE OFT gefragt wurde, nie WAS. Es bleibt je
--    Konto genau eine Zeile, die sich selbst überschreibt; ein Verlauf
--    entsteht nicht. Mit dem Konto verschwindet sie (on delete cascade).

create table public.ai_usage (
  user_id     uuid primary key references auth.users (id) on delete cascade,
  hour_start  timestamptz not null,
  hour_count  integer not null,
  day_start   timestamptz not null,
  day_count   integer not null
);

comment on table public.ai_usage is
  'Zähler für die Kostenbremse des KI-Proxys. Keine Inhalte, kein Verlauf.';

-- RLS an, bewusst ohne eine einzige Policy: Niemand außer dem Backend kommt
-- heran. Sonst könnte sich jeder seinen Zähler selbst auf null setzen.
alter table public.ai_usage enable row level security;
revoke all on table public.ai_usage from anon, authenticated;

-- Zählt eine Anfrage und sagt, ob sie noch erlaubt ist.
--
-- Zählen und Prüfen in EINEM Befehl: Zwei gleichzeitige Anfragen würden sich
-- sonst gegenseitig übersehen und beide durchkommen.
create function public.consume_ai_quota(
  p_user_id   uuid,
  p_per_hour  integer,
  p_per_day   integer
)
returns boolean
language sql
set search_path = ''
as $$
  insert into public.ai_usage as u
    (user_id, hour_start, hour_count, day_start, day_count)
  values
    (p_user_id, date_trunc('hour', now()), 1, date_trunc('day', now()), 1)
  on conflict (user_id) do update set
    hour_count = case when u.hour_start = excluded.hour_start
                      then u.hour_count + 1 else 1 end,
    hour_start = excluded.hour_start,
    day_count  = case when u.day_start = excluded.day_start
                      then u.day_count + 1 else 1 end,
    day_start  = excluded.day_start
  returning u.hour_count <= p_per_hour and u.day_count <= p_per_day;
$$;

-- Neue Funktionen darf in Postgres zunächst jeder aufrufen.
revoke all on function public.consume_ai_quota(uuid, integer, integer)
  from public, anon, authenticated;
grant execute on function public.consume_ai_quota(uuid, integer, integer)
  to service_role;
grant select, insert, update, delete on table public.ai_usage to service_role;

-- 2. recovery_codes: kein Anlegen durch die App.
--
--    Die App legt ihre Codes auf dem Gerät ab und schreibt nie in diese
--    Tabelle. Die Erlaubnis stand trotzdem offen, ohne Obergrenze: Jedes
--    Konto hätte die Datenbank damit vollschreiben können. Kommt der Ablauf
--    später doch, bekommt er eine eigene, begrenzte Funktion.

drop policy "Eigene Wiederherstellungs-Codes anlegen" on public.recovery_codes;
