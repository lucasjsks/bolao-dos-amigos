-- =============================================================
--  BOLÃO DOS AMIGOS — reforço de segurança (rodar 1 vez no SQL Editor)
--  Pode rodar de novo sem problema: só recria funções e regras.
--
--  O que corrige:
--  1. O banco confere os palpites: só 1, X ou 2, um palpite por jogo,
--     e cobra o valor certo pelos duplos e triplos. (Antes, quem mexesse
--     na API podia marcar triplo em tudo pagando R$ 10.)
--  2. Visitantes não leem mais a lista de bilhetes nem os palpites dos
--     outros. Cada um só abre a própria aposta, pelo número.
--  3. A data/hora do bilhete é sempre a do servidor (não dá para forjar).
--  4. Limite contra enxurrada de bilhetes falsos (20 por minuto no total).
--  5. WhatsApp só pode ser gravado junto com o bilhete, nos primeiros minutos.
-- =============================================================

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
