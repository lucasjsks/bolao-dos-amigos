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
