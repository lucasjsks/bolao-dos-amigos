-- BOLÃO DOS AMIGOS — instalação completa (banco + rodada 1). Cole tudo no SQL Editor e toque em Run.

create table if not exists config (
  id      int primary key default 1 check (id = 1),
  pix     text default '',
  nome    text default '',
  cidade  text default '',
  whats   text default '',
  valor   numeric default 10,
  premio  numeric default 800,
  rodada  text
);
insert into config (id) values (1) on conflict do nothing;

create table if not exists rodadas (
  id      text primary key,
  status  text not null default 'fechada' check (status in ('aberta','fechada','encerrada')),
  jogos   jsonb not null default '[]',
  fecha_em timestamptz,               -- palpites fecham sozinhos neste horário (1º jogo)
  criada  timestamptz default now()
);

create table if not exists bilhetes (
  id        text primary key check (id ~ '^[0-9]{8}$'),
  rodada    text not null references rodadas(id) on delete cascade,
  nome      text not null check (char_length(nome) between 1 and 60),
  palpites  jsonb not null,
  bilhetes  int not null check (bilhetes between 1 and 59049),
  valor     numeric not null,
  criado    timestamptz default now()
);

-- WhatsApp fica numa tabela separada: só o organizador consegue ler
create table if not exists contatos (
  id     text primary key references bilhetes(id) on delete cascade,
  whats  text not null check (char_length(whats) <= 30)
);

create table if not exists validacoes (
  id  text primary key references bilhetes(id) on delete cascade,
  em  timestamptz default now()
);

create or replace function is_admin() returns boolean
language sql stable as $$
  select coalesce(auth.jwt() ->> 'email', '') = 'lucascontabilcrc@hotmail.com'
$$;

alter table config     enable row level security;
alter table rodadas    enable row level security;
alter table bilhetes   enable row level security;
alter table contatos   enable row level security;
alter table validacoes enable row level security;

-- Todo mundo pode ver configuração, rodadas, bilhetes e validações
create policy "ler config"     on config     for select using (true);
create policy "ler rodadas"    on rodadas    for select using (true);
create policy "ler bilhetes"   on bilhetes   for select using (true);
create policy "ler validacoes" on validacoes for select using (true);

-- Qualquer pessoa pode criar bilhete, só com a rodada aberta e no valor certo
create policy "criar bilhete" on bilhetes for insert
  with check (
    exists (select 1 from rodadas r where r.id = rodada and r.status = 'aberta'
                                  and (r.fecha_em is null or now() < r.fecha_em))
    and valor = bilhetes * (select c.valor from config c where c.id = 1)
  );
create policy "criar contato" on contatos for insert
  with check (exists (select 1 from bilhetes b where b.id = contatos.id));

-- Só o organizador altera
create policy "admin config"     on config     for update using (is_admin()) with check (is_admin());
create policy "admin rodadas"    on rodadas    for all    using (is_admin()) with check (is_admin());
create policy "admin bilhetes"   on bilhetes   for delete using (is_admin());
create policy "admin contatos"   on contatos   for select using (is_admin());
create policy "admin validacoes" on validacoes for all    using (is_admin()) with check (is_admin());

-- Permissões da API (o Supabase novo não libera tabelas sozinho; as regras acima continuam valendo)
grant usage on schema public to anon, authenticated;
grant select on config, rodadas, bilhetes, validacoes to anon, authenticated;
grant insert on bilhetes, contatos to anon, authenticated;
grant update on config to authenticated;
grant select, insert, update, delete on rodadas, validacoes to authenticated;
grant delete on bilhetes to authenticated;
grant select on contatos to authenticated;
grant execute on function is_admin() to anon, authenticated;

-- ===== Rodada 1 =====
insert into rodadas (id, status, fecha_em, jogos) values ('R01', 'aberta', '2026-12-26 09:30:00-03', '[
 {
  "casa": "Aston Villa",
  "fora": "Leeds",
  "quando": "26/12 09:30",
  "liga": "Premier League",
  "res": ""
 },
 {
  "casa": "Ipswich",
  "fora": "Brentford",
  "quando": "26/12 12:00",
  "liga": "Premier League",
  "res": ""
 },
 {
  "casa": "Fulham",
  "fora": "Brighton",
  "quando": "26/12 12:00",
  "liga": "Premier League",
  "res": ""
 },
 {
  "casa": "Tottenham",
  "fora": "Bournemouth",
  "quando": "26/12 12:00",
  "liga": "Premier League",
  "res": ""
 },
 {
  "casa": "Hull",
  "fora": "Liverpool",
  "quando": "26/12 14:30",
  "liga": "Premier League",
  "res": ""
 },
 {
  "casa": "Newcastle",
  "fora": "Manchester City",
  "quando": "26/12 17:00",
  "liga": "Premier League",
  "res": ""
 },
 {
  "casa": "Coventry",
  "fora": "Chelsea",
  "quando": "27/12 11:00",
  "liga": "Premier League",
  "res": ""
 },
 {
  "casa": "Santa Clara",
  "fora": "Estrela da Amadora",
  "quando": "27/12 12:30",
  "liga": "Liga Portugal",
  "res": ""
 },
 {
  "casa": "Manchester Utd",
  "fora": "Nottingham",
  "quando": "27/12 13:30",
  "liga": "Premier League",
  "res": ""
 },
 {
  "casa": "Crystal Palace",
  "fora": "Arsenal",
  "quando": "27/12 16:00",
  "liga": "Premier League",
  "res": ""
 }
]'::jsonb)
on conflict (id) do update set jogos = excluded.jogos, status = excluded.status, fecha_em = excluded.fecha_em;

update config set rodada = 'R01' where id = 1;
