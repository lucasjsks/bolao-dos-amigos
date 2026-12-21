# Bolão dos Amigos

Site do bolão de futebol entre amigos: palpites (1 / X / 2, com duplos e triplos), Pix com QR Code, comprovante com número da aposta, aba "Acompanhar", ranking e painel do organizador (`/#admin`).

## Arquivos
- `index.html` — o site inteiro (HTML + CSS + JS, sem build). Os dados do Supabase ficam no início do arquivo (`window.BOLAO`). Sem eles, abre em modo demonstração.
- `supabase/banco-de-dados.sql` — tabelas e regras de segurança (rodar 1 vez no SQL Editor do Supabase).
- `supabase/rodada-1.sql` — rodada de 26 e 27/12 com 10 jogos; fecha sozinha às 09:30 do dia 26.
- `img/` — logo e ícone.

## Publicação
Vercel, importando este repositório (sem configuração: é um site estático).
