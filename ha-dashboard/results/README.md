# Resultados dos experimentos

Medições feitas nas 3 VMs do laboratório (node-1 e node-2 com PostgreSQL 16, node-3
árbitro), com o painel autenticado. Tempos em segundos a partir da ação disruptiva,
medidos pelo relógio do Windows. Os marcos vindos do log têm resolução de ~0,15 s, e os
vindos da consulta SQL têm a resolução do intervalo de polling.

## Arquivos

| Arquivo | Conteúdo |
|---|---|
| `experimentos.csv` | Um experimento de failover por linha, gravado pelo painel |
| `seguidor-isolado-com-correcao.csv` | Standby isolado por 60 s e reconectado, com pré-votação e check-quorum ligados (19/10) |
| `seguidor-isolado-sem-correcao.csv` | O mesmo, com `pre-vote: false` e `check-quorum: false`. A coluna `sem_lider_s` foi preenchida a partir dos logs das VMs |
| `seguidor-isolado-temporizadores-metade.csv` | Standby isolado por 60 s, com as proteções ligadas e os temporizadores pela metade (03/12, observação de 60 s após reconectar) |
| `seguidor-isolado-temporizadores-metade-90s.csv` | O mesmo, com observação de 90 s após reconectar, como em 19/10 |
| `nos-secundarios-temporizadores-metade.csv` | Agente do standby e do árbitro fora por 60 s e de volta, temporizadores pela metade (03/12) |
| `repouso-temporizadores-metade.csv` | Cluster sem falhas por 45 min, temporizadores pela metade: pré-votações, eleições e renúncias por nó (03/12) |
| `seguidor-isolado-temporizadores-quarto-90s.csv` | Standby isolado por 60 s, temporizadores a um quarto, observação de 90 s após reconectar (03/12) |
| `nos-secundarios-temporizadores-quarto.csv` | Agente do standby e do árbitro fora por 60 s e de volta, temporizadores a um quarto (04/12). Ver a seção do perfil "quarto" |
| `nos-secundarios-temporizadores-quarto-arbitro-repeticao.csv` | Só o cenário do árbitro, repetido 3 vezes depois do repouso (04/12) |
| `repouso-temporizadores-quarto.csv` | Cluster sem falhas por 45 min, temporizadores a um quarto (04/12). Contagens do journal refeitas à mão, ver abaixo |
| `roteiro-nos-secundarios.csv` | Ensaio de 25/10: agente do standby e do árbitro fora e de volta |
| `roteiro-seguidor-isolado.csv` | Ensaio de 25/10: standby isolado por 60 s |
| `validacao-item1-2026-10-16.csv` | Validação da pré-votação e do check-quorum (sem a senha do banco, então sem `primary_visible`) |
| `experimentos-demo.csv` | Gerado pelo modo `--demo`. Não são medições reais |

## Experimentos em `experimentos.csv`

Os cenários seguem a ordem raft-stop, pg-stop, partition-on, sempre no líder atual, com 45 s
de cluster estável antes de cada um.

| ids | Data | Configuração | Observação |
|---|---|---|---|
| 1–2 | 15/10 | agente anterior às proteções | |
| 3–17 | 19/10 | pré-votação e check-quorum **ligados** | 5 repetições de cada cenário |
| 18–23 | 19/10 | — | **Inválidos**: dois scripts de medição rodaram ao mesmo tempo e uma partição ficou ativa. Não usar |
| 24–38 | 19/10 | pré-votação e check-quorum **desligados** | 5 repetições de cada cenário |
| 39–47 | 25/10 | ligados | Ensaio do roteiro, 3 repetições de cada cenário |
| 48–50 | 25 e 26/10 | ligados | Execuções manuais pelo painel |
| 51–65 | 03/12 | ligados, **temporizadores pela metade** | 5 repetições de cada cenário. VMs restauradas do `limpo-v4` e mandatos zerados antes da rodada |
| 66–80 | 03/12 | ligados, **temporizadores a um quarto** | 5 repetições de cada cenário. Mandatos zerados antes da rodada |
| 81 | 21/12 | ligados, temporizadores a um quarto | Execução manual pelo painel. Failover normal, mas o node-2 voltou como PRIMARY e o fencing falhou (Java atualizado com o agente em execução): split-brain de cerca de 7 min, até reiniciar o agente. **Não usar** como exemplo de recuperação |
| 82 | 21/12 | ligados, temporizadores pela metade | Execução manual pelo painel, com os agentes já reiniciados. Self-healing concluído |

Temporizadores: o padrão é heartbeat 5 s, eleição 15–30 s, rpc 3 s e health check 3 s. O perfil
"metade" usa 2,5 s, 7,5–15 s, 1,5 s e 1,5 s, e o "quarto" usa 1,25 s, 3,75–7,5 s, 0,75 s e
0,75 s, aplicados com `scripts/temporizadores.ps1`.

No cenário `partition-on`, o marco `pg_unhealthy` é a parada do PostgreSQL feita pelo
próprio self-healing do nó antigo, e não a falha. Ele deve ser ignorado.

## Perfil "quarto": nós secundários e repouso (04/12)

Com as proteções ligadas, o node-2 como líder e PRIMARY.

| Teste | Resultado |
|---|---|
| Agente do standby fora por 60 s | 3 de 3 sem mudança |
| Agente do árbitro fora por 60 s | 2 de 3 sem mudança na 1ª rodada; 3 de 3 na repetição |
| Repouso de 45 min | 1 falso alarme: renúncia e reeleição do mesmo líder (mandato 18 → 19) |

Nos dois falsos alarmes (árbitro, repetição 2, às 13:24:44 UTC, e repouso, às 14:11:30 UTC), as
VMs ficaram de 4 a 6 s sem trocar mensagens. As chamadas gRPC venceram juntas
(`DEADLINE_EXCEEDED`), e o journal gravou as linhas com até 3 s de atraso em relação ao relógio
do agente, o que indica uma pausa do host (pouca RAM, Hyper-V ativo), e não uma falha do agente.
Como a pausa passou da janela de check-quorum do perfil (3,75 s), o líder renunciou e foi
reeleito em 7 a 9 s, sem tocar no PostgreSQL: o PRIMARY não mudou. Com as janelas do "metade"
(7,5 s) e do padrão (15 s), uma pausa desse tamanho não derruba o líder. No "metade" não houve
nenhum caso (6 de 6 nos nós secundários e repouso sem eventos).

O `medicoes-repouso.ps1` estava em UTF-8 sem BOM, e o PowerShell 5.1 lia os padrões acentuados
errado: pré-votações, eleições e renúncias sempre davam zero. O arquivo foi gravado com BOM em
04/12, e as contagens do `repouso-temporizadores-quarto.csv` foram refeitas a partir do journal.
O repouso do "metade" continua válido: o agente não registrou nenhuma linha durante a janela.

## Scripts de medição

Em `ha-dashboard/scripts/`. Todos usam a API do painel, que precisa estar no ar (`run.ps1`).

| Script | O que mede |
|---|---|
| `medicoes-failover.ps1` | raft-stop, pg-stop e partition-on no líder; restaura o nó e espera o self-healing |
| `medicoes-seguidor-isolado.ps1` | Isola o standby e mede se o líder é derrubado ao reconectar |
| `medicoes-nos-secundarios.ps1` | Para o agente do standby e do árbitro e confere que nada muda no cluster. `-Cenarios arbitro-agente` roda só um cenário |
| `medicoes-repouso.ps1` | Deixa o cluster sem falhas e conta os falsos alarmes (pré-votações, eleições, renúncias, trocas de líder). O esperado é zero |
| `temporizadores.ps1` | Aplica um perfil de temporizadores (`padrao`, `metade`, `quarto`) nas 3 VMs e reinicia os agentes. Pede o sudo com senha |
| `resumo_experimentos.py` | Média, desvio, mínimo e máximo de cada marco, por cenário |

Os caminhos abaixo são relativos à pasta `ha-dashboard`: rode de dentro dela (o `run.ps1`
funciona de qualquer pasta).

```powershell
powershell -ExecutionPolicy Bypass -File scripts\medicoes-failover.ps1 -Reps 5
powershell -ExecutionPolicy Bypass -File scripts\medicoes-seguidor-isolado.ps1 -Reps 5 -ObserveSecs 90 -Csv results\x.csv
powershell -ExecutionPolicy Bypass -File scripts\medicoes-nos-secundarios.ps1 -Reps 3 -Csv results\y.csv
.venv\Scripts\python scripts\resumo_experimentos.py results\experimentos.csv --desde 2026-10-19T10:29:58 --ate 2026-10-20
```

Rode um script por vez. Para interromper, pare a tarefa inteira e confira
`ha-partition status` nos três nós antes de medir de novo.
