-- ===== Carrinho (pedidos) =====
-- =============================================================
--  BOLÃO DOS AMIGOS — várias apostas num pagamento só (pedido)
--  Rodar 1 vez no SQL Editor (pode rodar de novo sem problema).
--
--  Cada aposta continua com seu número. As apostas pagas juntas
--  ganham o mesmo "pedido" (= número da primeira aposta do carrinho).
-- =============================================================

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
-- =============================================================
--  BOLÃO DOS AMIGOS — painel com sócio (quem lançou / quem validou)
--  Rodar 1 vez no SQL Editor (pode rodar de novo sem problema).
-- =============================================================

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
