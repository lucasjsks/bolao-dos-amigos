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
