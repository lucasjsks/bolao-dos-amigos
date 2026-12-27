-- =============================================================
--  BOLÃO DOS AMIGOS — painel com sócio (quem lançou / quem validou)
--  Rodar 1 vez no SQL Editor (pode rodar de novo sem problema).
-- =============================================================

alter table bilhetes   add column if not exists vendedor text;
alter table validacoes add column if not exists por text;
alter table config     add column if not exists operadores text default 'Lucas,Sócio';
update config set operadores = coalesce(nullif(operadores,''), 'Lucas,Sócio') where id = 1;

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
