-- BOLÃO DOS AMIGOS — instalação completa (banco + rodada 1). Cole tudo no SQL Editor e toque em Run.

create table if not exists config (
  id      int primary key default 1 check (id = 1),
  pix     text default '',
  nome    text default '',
  cidade  text default '',
  whats   text default '',
  valor   numeric default 10,
  premio  numeric default 500,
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

-- ===== Segurança =====
-- Data/hora sempre do servidor
create or replace function bilhete_criado_agora() returns trigger
language plpgsql as $$
begin
  new.criado := now();
  return new;
end $$;
drop trigger if exists bilhete_criado_agora on bilhetes;
create trigger bilhete_criado_agora before insert on bilhetes
  for each row execute function bilhete_criado_agora();

-- Confere o bilhete inteiro: rodada aberta e no prazo, palpites válidos,
-- quantidade de bilhetes e valor batendo com os duplos/triplos.
create or replace function bilhete_valido(p_rodada text, p_palpites jsonb, p_bilhetes int, p_valor numeric)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare
  jg jsonb; n int; i int; e jsonb; k int; tot int := 1; vu numeric;
begin
  select jogos into jg from rodadas
   where id = p_rodada and status = 'aberta' and (fecha_em is null or now() < fecha_em);
  if jg is null or jsonb_typeof(jg) <> 'array' then return false; end if;
  if p_palpites is null or jsonb_typeof(p_palpites) <> 'array' then return false; end if;
  n := jsonb_array_length(jg);
  if n < 1 or jsonb_array_length(p_palpites) <> n then return false; end if;
  for i in 0 .. n - 1 loop
    e := p_palpites -> i;
    if jsonb_typeof(e) <> 'array' then return false; end if;
    k := jsonb_array_length(e);
    if k < 1 or k > 3 then return false; end if;
    if exists (select 1 from jsonb_array_elements(e) x where jsonb_typeof(x) <> 'string' or x #>> '{}' not in ('1','X','2')) then return false; end if;
    if (select count(distinct x) from jsonb_array_elements_text(e) x) <> k then return false; end if;
    tot := tot * k;
  end loop;
  select valor into vu from config where id = 1;
  if vu is null or p_bilhetes is distinct from tot or p_valor is distinct from tot * vu then return false; end if;
  -- freio contra robô: no máximo 20 bilhetes por minuto no total
  if (select count(*) from bilhetes where criado > now() - interval '1 minute') >= 20 then return false; end if;
  return true;
end $$;

-- WhatsApp só junto com um bilhete recém-criado (até 15 minutos)
create or replace function contato_permitido(p_id text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from bilhetes b where b.id = p_id and b.criado > now() - interval '15 minutes')
$$;

-- Regras de gravação
drop policy if exists "criar bilhete" on bilhetes;
create policy "criar bilhete" on bilhetes for insert
  with check (bilhete_valido(rodada, palpites, bilhetes, valor));

drop policy if exists "criar contato" on contatos;
create policy "criar contato" on contatos for insert
  with check (contato_permitido(id));

-- Leitura: bilhetes e validações só para o organizador
drop policy if exists "ler bilhetes" on bilhetes;
drop policy if exists "admin ler bilhetes" on bilhetes;
create policy "admin ler bilhetes" on bilhetes for select using (is_admin());

drop policy if exists "ler validacoes" on validacoes;
-- ("admin validacoes" já cobre leitura e escrita do organizador)

revoke select on bilhetes, validacoes from anon;

-- Consulta pública de UMA aposta, pelo número (aba Acompanhar)
create or replace function buscar_bilhete(p_id text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    't', jsonb_build_object('id', b.id, 'rodada', b.rodada, 'nome', b.nome, 'palpites', b.palpites,
                            'bilhetes', b.bilhetes, 'valor', b.valor, 'criado', b.criado),
    'valid', exists (select 1 from validacoes v where v.id = b.id))
  from bilhetes b where b.id = p_id and p_id ~ '^[0-9]{8}$'
$$;

-- Apostas feitas no próprio celular (lista de números guardada no aparelho)
create or replace function buscar_bilhetes(p_ids text[]) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', b.id, 'rodada', b.rodada, 'nome', b.nome, 'palpites', b.palpites, 'bilhetes', b.bilhetes,
    'valor', b.valor, 'criado', b.criado, 'valid', exists (select 1 from validacoes v where v.id = b.id))), '[]'::jsonb)
  from bilhetes b where b.id = any (p_ids[1:50])
$$;

-- Só o número de bilhetes validados da rodada (tela inicial)
create or replace function contar_validados(p_rodada text) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from bilhetes b join validacoes v on v.id = b.id where b.rodada = p_rodada
$$;

revoke execute on function bilhete_valido(text, jsonb, int, numeric), contato_permitido(text) from public;
grant execute on function bilhete_valido(text, jsonb, int, numeric), contato_permitido(text) to anon, authenticated;
grant execute on function buscar_bilhete(text), buscar_bilhetes(text[]), contar_validados(text) to anon, authenticated;

-- ===== Pedidos =====
alter table bilhetes add column if not exists pedido text;
create index if not exists bilhetes_pedido_idx on bilhetes (pedido);

-- O pedido só pode ser a própria aposta (a primeira do carrinho)
-- ou uma aposta-mãe criada há poucos minutos.
create or replace function pedido_permitido(p_id text, p_pedido text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_pedido is null
      or p_pedido = p_id
      or (p_pedido ~ '^[0-9]{8}$' and exists (
            select 1 from bilhetes b
             where b.id = p_pedido and b.pedido = p_pedido
               and b.criado > now() - interval '15 minutes'))
$$;

drop policy if exists "criar bilhete" on bilhetes;
create policy "criar bilhete" on bilhetes for insert
  with check (bilhete_valido(rodada, palpites, bilhetes, valor) and pedido_permitido(id, pedido));

-- Consulta pública de uma aposta JÁ com as outras do mesmo pedido
create or replace function buscar_pedido(p_id text) returns jsonb
language sql stable security definer set search_path = public as $$
  with alvo as (
    select coalesce(pedido, id) as chave from bilhetes where id = p_id and p_id ~ '^[0-9]{8}$'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', b.id, 'rodada', b.rodada, 'nome', b.nome, 'palpites', b.palpites, 'bilhetes', b.bilhetes,
      'valor', b.valor, 'criado', b.criado, 'pedido', b.pedido,
      'valid', exists (select 1 from validacoes v where v.id = b.id)) order by (b.id <> alvo.chave), b.criado, b.id), '[]'::jsonb)
  from bilhetes b, alvo
  where b.id = alvo.chave or b.pedido = alvo.chave
$$;

-- As apostas do próprio celular agora vêm com o número do pedido
create or replace function buscar_bilhetes(p_ids text[]) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', b.id, 'rodada', b.rodada, 'nome', b.nome, 'palpites', b.palpites, 'bilhetes', b.bilhetes,
    'valor', b.valor, 'criado', b.criado, 'pedido', b.pedido,
    'valid', exists (select 1 from validacoes v where v.id = b.id))), '[]'::jsonb)
  from bilhetes b where b.id = any (p_ids[1:50])
$$;

revoke execute on function pedido_permitido(text, text) from public;
grant execute on function pedido_permitido(text, text) to anon, authenticated;
grant execute on function buscar_pedido(text), buscar_bilhetes(text[]) to anon, authenticated;

-- ===== Painel com sócio =====
alter table bilhetes   add column if not exists vendedor text;
alter table validacoes add column if not exists por text;
alter table config     add column if not exists operadores text default 'Lucas,Alefe';
update config set operadores = coalesce(nullif(operadores,''), 'Lucas,Alefe') where id = 1;

alter table bilhetes   drop constraint if exists bilhetes_vendedor_tam;
alter table bilhetes   add  constraint bilhetes_vendedor_tam check (vendedor is null or char_length(vendedor) <= 30);
alter table validacoes drop constraint if exists validacoes_por_tam;
alter table validacoes add  constraint validacoes_por_tam check (por is null or char_length(por) <= 30);

-- Conferência do bilhete: igual antes, mas o freio de 20/minuto não vale para o painel
create or replace function bilhete_valido(p_rodada text, p_palpites jsonb, p_bilhetes int, p_valor numeric)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare
  jg jsonb; n int; i int; e jsonb; k int; tot int := 1; vu numeric;
begin
  select jogos into jg from rodadas
   where id = p_rodada and status = 'aberta' and (fecha_em is null or now() < fecha_em);
  if jg is null or jsonb_typeof(jg) <> 'array' then return false; end if;
  if p_palpites is null or jsonb_typeof(p_palpites) <> 'array' then return false; end if;
  n := jsonb_array_length(jg);
  if n < 1 or jsonb_array_length(p_palpites) <> n then return false; end if;
  for i in 0 .. n - 1 loop
    e := p_palpites -> i;
    if jsonb_typeof(e) <> 'array' then return false; end if;
    k := jsonb_array_length(e);
    if k < 1 or k > 3 then return false; end if;
    if exists (select 1 from jsonb_array_elements(e) x where jsonb_typeof(x) <> 'string' or x #>> '{}' not in ('1','X','2')) then return false; end if;
    if (select count(distinct x) from jsonb_array_elements_text(e) x) <> k then return false; end if;
    tot := tot * k;
  end loop;
  select valor into vu from config where id = 1;
  if vu is null or p_bilhetes is distinct from tot or p_valor is distinct from tot * vu then return false; end if;
  -- freio contra robô: no máximo 20 bilhetes por minuto no total
  if not is_admin() and (select count(*) from bilhetes where criado > now() - interval '1 minute') >= 20 then return false; end if;
  return true;
end $$;

-- Só o painel (login do organizador) pode marcar quem lançou a aposta
drop policy if exists "criar bilhete" on bilhetes;
create policy "criar bilhete" on bilhetes for insert
  with check (bilhete_valido(rodada, palpites, bilhetes, valor)
              and pedido_permitido(id, pedido)
              and (vendedor is null or is_admin()));

-- ===== Rodada 1 =====
insert into rodadas (id, status, fecha_em, jogos) values ('R01', 'aberta', '2026-12-26 00:00:00-03', '[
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

-- ===== Senha do dono e nome do sócio =====
alter table config add column if not exists pin_dono text;
update config set operadores = 'Lucas,Alefe',
       pin_dono = '1eb38aa17d05af002d7cfde5acb79ee7922ee50951b615a92e9057c0c47dd212'
 where id = 1;
update bilhetes   set vendedor = 'Alefe' where vendedor = 'Sócio';
update validacoes set por      = 'Alefe' where por      = 'Sócio';

-- =============================================================
--  BOLÃO DOS AMIGOS — ranking público (top 10) na página inicial
--  Mostra só posição, pontos e o final do número da aposta.
--  Os nomes só aparecem quando a rodada termina
--  (todos os resultados lançados ou rodada "encerrada").
-- =============================================================
create or replace function ranking_publico() returns jsonb
language sql stable security definer set search_path = public as $$
  with r as (
    select ro.id, ro.status, ro.jogos,
           jsonb_array_length(ro.jogos) as n,
           (select count(*) from jsonb_array_elements(ro.jogos) g where coalesce(g->>'res','') <> '') as nres
      from rodadas ro where ro.id = (select rodada from config where id = 1)
  ), pts as (
    select b.id, b.nome, b.criado,
           (select count(*) from generate_series(0, r.n - 1) i
             where coalesce(r.jogos->i->>'res','') <> ''
               and (b.palpites->i) ? (r.jogos->i->>'res')) as pontos
      from bilhetes b, r
     where b.rodada = r.id and exists (select 1 from validacoes v where v.id = b.id)
  ), rk as (
    select *, rank() over (order by pontos desc) as pos,
              row_number() over (order by pontos desc, criado, id) as ln
      from pts
  )
  select jsonb_build_object(
    'rodada', r.id, 'n', r.n, 'nres', r.nres,
    'fim', (r.status = 'encerrada' or (r.n > 0 and r.nres = r.n)),
    'total', (select count(*) from pts),
    'lista', coalesce((select jsonb_agg(jsonb_build_object(
                 'pos', rk.pos, 'pontos', rk.pontos, 'final', right(rk.id, 4),
                 'nome', case when (r.status = 'encerrada' or (r.n > 0 and r.nres = r.n)) then rk.nome end)
               order by rk.ln) from rk where rk.ln <= 10), '[]'::jsonb))
  from r
$$;
revoke execute on function ranking_publico() from public;
grant execute on function ranking_publico() to anon, authenticated;
