-- Emberfall Idle: online features. Paste this whole file into Supabase > SQL Editor and press Run.
-- Edit the code in the SQL Editor only. Never commit your real invite code to GitHub.
-- 1) CHANGE THE INVITE CODE on the line marked below. Friends need it to join.

create table if not exists app_config (id int primary key check (id = 1), invite_code text not null);
insert into app_config values (1, 'CHANGE-ME-please')                      -- <== your invite code
  on conflict (id) do update set invite_code = excluded.invite_code
  where excluded.invite_code <> 'CHANGE-ME-please';   -- re-running the unedited file keeps your code

create table if not exists guilds (
  id bigint generated always as identity primary key,
  name text not null check (char_length(name) between 3 and 24),
  motd text not null default '' check (char_length(motd) <= 200),
  owner uuid not null,
  created_at timestamptz not null default now()
);
create unique index if not exists guilds_name_key on guilds (lower(name));

create table if not exists players (
  id uuid primary key references auth.users on delete cascade,
  name text not null check (char_length(name) between 2 and 16),
  guild_id bigint references guilds on delete set null,
  class text not null default '',
  level int not null default 1,
  total_level int not null default 11,
  kills bigint not null default 0,
  dungeons int not null default 0,
  raids int not null default 0,
  embers int not null default 0,
  last_seen timestamptz not null default now()
);
create unique index if not exists players_name_key on players (lower(name));

create table if not exists messages (
  id bigint generated always as identity primary key,
  player_id uuid not null references players on delete cascade,
  name text not null,
  guild_id bigint references guilds on delete cascade,   -- empty means world chat
  body text not null check (char_length(body) between 1 and 240),
  created_at timestamptz not null default now()
);
create index if not exists messages_channel on messages (guild_id, id desc);

-- Helpers (security definer so the read rules below do not loop on themselves)
create or replace function is_player() returns boolean language sql stable security definer set search_path = public as
$$ select exists (select 1 from players where id = auth.uid()) $$;
create or replace function my_guild() returns bigint language sql stable security definer set search_path = public as
$$ select guild_id from players where id = auth.uid() $$;

-- Only joined players can read. Nobody can write tables directly; all writes go through the functions.
alter table app_config enable row level security;
alter table guilds enable row level security;
alter table players enable row level security;
alter table messages enable row level security;
drop policy if exists read_guilds on guilds;
create policy read_guilds on guilds for select to authenticated using (is_player());
drop policy if exists read_players on players;
create policy read_players on players for select to authenticated using (is_player());
drop policy if exists read_messages on messages;
create policy read_messages on messages for select to authenticated
  using (is_player() and (guild_id is null or guild_id = my_guild()));
revoke all on app_config, guilds, players, messages from anon, authenticated;
grant select on guilds, players, messages to authenticated;

create or replace function join_game(p_name text, p_code text) returns void language plpgsql security definer set search_path = public as $$
declare n text := btrim(p_name);
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  if (select invite_code from app_config where id = 1) = 'CHANGE-ME-please' then raise exception 'The game owner has not set an invite code yet'; end if;
  if p_code is distinct from (select invite_code from app_config where id = 1) then raise exception 'Wrong invite code'; end if;
  if n is null or n !~ '^[A-Za-z0-9 _''-]{2,16}$' then raise exception 'Names use 2 to 16 letters, numbers or spaces'; end if;
  if exists (select 1 from players where lower(name) = lower(n) and id <> auth.uid()) then raise exception 'That name is taken'; end if;
  insert into players (id, name) values (auth.uid(), n) on conflict (id) do update set name = excluded.name;
end $$;

create or replace function submit_score(p_class text, p_level int, p_total int, p_kills bigint, p_dungeons int, p_raids int, p_embers int)
returns void language sql security definer set search_path = public as $$
  update players set
    class = left(coalesce(p_class, ''), 16),
    level = least(greatest(p_level, 1), 60),
    total_level = least(greatest(p_total, 11), 1089),
    kills = greatest(p_kills, 0),
    dungeons = greatest(p_dungeons, 0),
    raids = greatest(p_raids, 0),
    embers = greatest(p_embers, 0),
    last_seen = now()
  where id = auth.uid()
$$;

create or replace function send_message(p_body text, p_guild boolean) returns void language plpgsql security definer set search_path = public as $$
declare me players; b text := btrim(p_body);
begin
  select * into me from players where id = auth.uid() for update;
  if me.id is null then raise exception 'Join the game first'; end if;
  if p_guild and me.guild_id is null then raise exception 'You are not in a guild'; end if;
  if b is null or char_length(b) not between 1 and 240 then raise exception 'Messages are 1 to 240 characters'; end if;
  if exists (select 1 from messages where player_id = me.id and created_at > clock_timestamp() - interval '1.5 seconds')
    then raise exception 'Slow down a moment'; end if;
  insert into messages (player_id, name, guild_id, body, created_at)
    values (me.id, me.name, case when p_guild then me.guild_id end, b, clock_timestamp());
end $$;

create or replace function leave_guild() returns void language plpgsql security definer set search_path = public as $$
declare g bigint; heir uuid;
begin
  select guild_id into g from players where id = auth.uid();
  if g is null then return; end if;
  perform 1 from guilds where id = g for update;
  update players set guild_id = null where id = auth.uid();
  if (select owner from guilds where id = g) = auth.uid() then
    select id into heir from players where guild_id = g order by total_level desc, level desc limit 1;
    if heir is null then delete from guilds where id = g; else update guilds set owner = heir where id = g; end if;
  end if;
end $$;

create or replace function create_guild(p_name text) returns void language plpgsql security definer set search_path = public as $$
declare g bigint; n text := btrim(p_name);
begin
  if not is_player() then raise exception 'Join the game first'; end if;
  if my_guild() is not null then raise exception 'Leave your guild first'; end if;
  if n is null or n !~ '^[A-Za-z0-9 _''-]{3,24}$' then raise exception 'Guild names use 3 to 24 letters, numbers or spaces'; end if;
  if exists (select 1 from guilds where lower(name) = lower(n)) then raise exception 'That guild name is taken'; end if;
  insert into guilds (name, owner) values (n, auth.uid()) returning id into g;
  update players set guild_id = g where id = auth.uid();
end $$;

create or replace function join_guild(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_player() then raise exception 'Join the game first'; end if;
  if my_guild() is not null then raise exception 'Leave your guild first'; end if;
  perform 1 from guilds where id = p_id for update;
  if not found then raise exception 'That guild no longer exists'; end if;
  if (select count(*) from players where guild_id = p_id) >= 50 then raise exception 'That guild is full'; end if;
  update players set guild_id = p_id where id = auth.uid();
end $$;

create or replace function set_motd(p_text text) returns void language plpgsql security definer set search_path = public as $$
begin
  update guilds set motd = left(coalesce(p_text, ''), 200) where id = my_guild() and owner = auth.uid();
  if not found then raise exception 'Only the guild leader can do that'; end if;
end $$;

create or replace function kick_member(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from guilds where id = my_guild() and owner = auth.uid()) then raise exception 'Only the guild leader can do that'; end if;
  if p_id = auth.uid() then raise exception 'Use Leave instead'; end if;
  update players set guild_id = null where id = p_id and guild_id = my_guild();
end $$;

revoke execute on function is_player(), my_guild(), join_game(text,text), submit_score(text,int,int,bigint,int,int,int), send_message(text,boolean),
  leave_guild(), create_guild(text), join_guild(bigint), set_motd(text), kick_member(uuid) from public, anon;
grant execute on function is_player(), my_guild(), join_game(text,text), submit_score(text,int,int,bigint,int,int,int), send_message(text,boolean),
  leave_guild(), create_guild(text), join_guild(bigint), set_motd(text), kick_member(uuid) to authenticated;
