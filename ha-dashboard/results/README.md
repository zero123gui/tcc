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

Temporizadores: o padrão é heartbeat 5 s, eleição 15–30 s, rpc 3 s e health check 3 s. O perfil
"metade" usa 2,5 s, 7,5–15 s, 1,5 s e 1,5 s, e o "quarto" usa 1,25 s, 3,75–7,5 s, 0,75 s e
0,75 s, aplicados com `scripts/temporizadores.ps1`.

No perfil "quarto" faltam o teste dos nós secundários e o de repouso, que já foram feitos no
"metade".

No cenário `partition-on`, o marco `pg_unhealthy` é a parada do PostgreSQL feita pelo
próprio self-healing do nó antigo, e não a falha. Ele deve ser ignorado.

## Scripts de medição

Em `ha-dashboard/scripts/`. Todos usam a API do painel, que precisa estar no ar (`run.ps1`).

| Script | O que mede |
|---|---|
| `medicoes-failover.ps1` | raft-stop, pg-stop e partition-on no líder; restaura o nó e espera o self-healing |
| `medicoes-seguidor-isolado.ps1` | Isola o standby e mede se o líder é derrubado ao reconectar |
| `medicoes-nos-secundarios.ps1` | Para o agente do standby e do árbitro e confere que nada muda no cluster |
| `medicoes-repouso.ps1` | Deixa o cluster sem falhas e conta os falsos alarmes (pré-votações, eleições, renúncias, trocas de líder). O esperado é zero |
| `temporizadores.ps1` | Aplica um perfil de temporizadores (`padrao`, `metade`, `quarto`) nas 3 VMs e reinicia os agentes. Pede o sudo com senha |
| `resumo_experimentos.py` | Média, desvio, mínimo e máximo de cada marco, por cenário |

```powershell
powershell -ExecutionPolicy Bypass -File scripts\medicoes-failover.ps1 -Reps 5
powershell -ExecutionPolicy Bypass -File scripts\medicoes-seguidor-isolado.ps1 -Reps 5 -ObserveSecs 90 -Csv results\x.csv
powershell -ExecutionPolicy Bypass -File scripts\medicoes-nos-secundarios.ps1 -Reps 3 -Csv results\y.csv
.venv\Scripts\python scripts\resumo_experimentos.py results\experimentos.csv --desde 2026-10-19T10:29:58 --ate 2026-10-20
```

Rode um script por vez. Para interromper, pare a tarefa inteira e confira
`ha-partition status` nos três nós antes de medir de novo.
