# Cenário "repouso": deixa o cluster sem nenhuma falha provocada por $Minutes minutos e conta
# os falsos alarmes, isto é, tudo que mostra que um heartbeat chegou tarde demais:
#  - pré-votações e eleições iniciadas por um seguidor (o temporizador de eleição disparou);
#  - renúncias do líder por check-quorum (o líder ficou sem resposta da maioria);
#  - mudanças de líder ou de mandato vistas pelo painel.
# O esperado é zero em tudo. Usa a API do painel (run.ps1 no ar) e lê o journal das VMs por SSH.
param([int]$Minutes = 30, [string]$Csv = "")
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ErrorActionPreference = "Continue"
$api = "http://127.0.0.1:8000"
$nos = [ordered]@{ "node-1" = "192.168.56.101"; "node-2" = "192.168.56.102"; "node-3" = "192.168.56.103" }
function Log($m) { Write-Host ("{0} {1}" -f (Get-Date -Format HH:mm:ss), $m) }
function State { (Invoke-WebRequest -Uri "$api/api/state" -UseBasicParsing -TimeoutSec 10).Content | ConvertFrom-Json }

$j = State
$leader0 = ($j.nodes | Where-Object role -eq "LEADER").id
$term0 = ($j.nodes | Select-Object -First 1).term
if (-not $leader0) { Log "ABORTANDO: cluster sem líder no início"; exit 1 }
$inicioEpoch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
Log "=== repouso por $Minutes min: líder $leader0, mandato $term0"

# Painel: amostra a cada 2 s e registra qualquer mudança de líder ou mandato.
$fim = (Get-Date).AddMinutes($Minutes)
$ultimo = "$leader0/$term0"; $mudancas = 0; $semLider = 0; $falhasApi = 0; $amostras = 0
$proximoStatus = (Get-Date).AddMinutes(5)
while ((Get-Date) -lt $fim) {
    try {
        $j = State; $amostras++
        $l = @($j.nodes | Where-Object role -eq "LEADER")
        $terms = ($j.nodes | ForEach-Object term | Sort-Object -Unique) -join ","
        $atual = "$(($l | ForEach-Object id) -join '+')/$terms"
        if ($l.Count -ne 1) { $semLider++ }
        if ($atual -ne $ultimo) { $mudancas++; Log "  MUDANÇA: $ultimo -> $atual"; $ultimo = $atual }
    } catch { $falhasApi++ }
    if ((Get-Date) -ge $proximoStatus) { Log "  ... $ultimo, $mudancas mudanças até agora"; $proximoStatus = (Get-Date).AddMinutes(5) }
    Start-Sleep 2
}

# Journal: conta os falsos alarmes em cada nó desde o início.
$padroes = [ordered]@{
    pre_votacoes  = "Pré-votação (aprovada|sem maioria)|Pré-votação: o PostgreSQL PRIMARY"
    eleicoes      = "iniciou eleição para o mandato"
    renuncias     = "Renunciando à liderança"
    votos_pedidos = "Pré-voto (concedido|negado) para|RequestVote recebido"
}
$rows = foreach ($no in $nos.Keys) {
    $linhas = ssh -o BatchMode=yes "ubuntu@$($nos[$no])" "journalctl -u raft-ha-manager --since @$inicioEpoch --no-pager -o cat"
    $row = [ordered]@{ no = $no }
    foreach ($k in $padroes.Keys) { $row[$k] = @($linhas | Select-String -Pattern $padroes[$k]).Count }
    [pscustomobject]$row
}
$rows | Format-Table -AutoSize | Out-String | Write-Host

$j = State
$leaderF = ($j.nodes | Where-Object role -eq "LEADER").id
$termF = ($j.nodes | Select-Object -First 1).term
Log ("fim: líder {0} mandato {1} | mudanças no painel: {2} | amostras sem líder único: {3} de {4} | falhas da API: {5}" -f $leaderF, $termF, $mudancas, $semLider, $amostras, $falhasApi)
if ($Csv) {
    $rows | ForEach-Object {
        $_ | Add-Member minutos $Minutes -PassThru | Add-Member lider_inicio $leader0 -PassThru | Add-Member mandato_inicio $term0 -PassThru |
             Add-Member lider_fim $leaderF -PassThru | Add-Member mandato_fim $termF -PassThru | Add-Member mudancas_painel $mudancas -PassThru
    } | Export-Csv -Path $Csv -NoTypeInformation -Encoding UTF8
    Log "CSV: $Csv"
}
