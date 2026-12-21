-- BOLÃO DOS AMIGOS — Rodada 1 (26 e 27/12)
-- Rode no Supabase (SQL Editor) DEPOIS do banco-de-dados.sql.
-- A rodada já entra ABERTA e fecha sozinha sábado 26/12 às 09:30 (1º jogo).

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
