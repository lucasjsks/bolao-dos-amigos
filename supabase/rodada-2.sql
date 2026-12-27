-- BOLÃO DOS AMIGOS — Rodada 02 (02 e 03/01)
-- Rode no SQL Editor DEPOIS de lançar os resultados da Rodada 01 e pagar o vencedor.
-- A rodada abre na hora, com prêmio de R$ 700, e fecha sozinha sexta 01/01 à meia-noite.

insert into rodadas (id, status, fecha_em, jogos) values ('R02', 'aberta', '2027-01-02 00:00:00-03', '[{"casa": "Brighton", "fora": "Manchester Utd", "quando": "02/01 09:30", "liga": "Premier League", "res": ""}, {"casa": "Fiorentina", "fora": "Lazio", "quando": "02/01 11:00", "liga": "Serie A", "res": ""}, {"casa": "Brest", "fora": "Marseille", "quando": "02/01 13:00", "liga": "Ligue 1", "res": ""}, {"casa": "Bournemouth", "fora": "Aston Villa", "quando": "02/01 14:30", "liga": "Premier League", "res": ""}, {"casa": "Monza", "fora": "AC Milan", "quando": "02/01 16:45", "liga": "Serie A", "res": ""}, {"casa": "Monaco", "fora": "Nice", "quando": "02/01 17:00", "liga": "Ligue 1", "res": ""}, {"casa": "Chelsea", "fora": "Newcastle", "quando": "03/01 11:00", "liga": "Premier League", "res": ""}, {"casa": "Parma", "fora": "Napoli", "quando": "03/01 14:00", "liga": "Serie A", "res": ""}, {"casa": "Racing Santander", "fora": "Ath. Bilbao", "quando": "03/01 14:30", "liga": "LaLiga", "res": ""}, {"casa": "Bologna", "fora": "Juventus", "quando": "03/01 16:45", "liga": "Serie A", "res": ""}]'::jsonb)
on conflict (id) do update set jogos = excluded.jogos, status = excluded.status, fecha_em = excluded.fecha_em;

update rodadas set status = 'encerrada' where id = 'R01';
update config set rodada = 'R02', premio = 700 where id = 1;
