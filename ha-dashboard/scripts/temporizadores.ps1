# Troca os temporizadores do Raft e do health check nas 3 VMs e reinicia os agentes.
#
#   .\temporizadores.ps1 -Perfil metade                  # todos os tempos pela metade
#   .\temporizadores.ps1 -Perfil quarto                  # todos os tempos a um quarto
#   .\temporizadores.ps1 -Perfil padrao                  # volta aos valores da monografia
#   .\temporizadores.ps1 -Perfil metade -ZerarMandatos   # também apaga o log e o mandato do Raft
#
# Editar /etc/raft-ha-manager/node.yaml e apagar o estado do Raft exige o sudo com senha
# do usuário ubuntu: o script abre uma sessão ssh -t por VM e a senha é pedida em cada uma.
# Parar e subir os agentes usa a regra sem senha (sudo -n systemctl).

param(
    [Parameter(Mandatory)] [ValidateSet("quarto", "metade", "padrao")] [string] $Perfil,
    [switch] $ZerarMandatos
)

$ErrorActionPreference = "Stop"

$nos = [ordered]@{ "node-1" = "192.168.56.101"; "node-2" = "192.168.56.102"; "node-3" = "192.168.56.103" }

$perfis = @{
    padrao = [ordered]@{
        "heartbeat-interval-ms" = 5000; "election-timeout-min-ms" = 15000; "election-timeout-max-ms" = 30000
        "rpc-timeout-ms" = 3000; "health-check-interval-ms" = 3000
    }
    metade = [ordered]@{
        "heartbeat-interval-ms" = 2500; "election-timeout-min-ms" = 7500; "election-timeout-max-ms" = 15000
        "rpc-timeout-ms" = 1500; "health-check-interval-ms" = 1500
    }
    quarto = [ordered]@{
        "heartbeat-interval-ms" = 1250; "election-timeout-min-ms" = 3750; "election-timeout-max-ms" = 7500
        "rpc-timeout-ms" = 750; "health-check-interval-ms" = 750
    }
}
$valores = $perfis[$Perfil]

function Log($msg) { Write-Host ("[{0:HH:mm:ss}] {1}" -f (Get-Date), $msg) }

# Monta o sed que troca o valor de cada chave, qualquer que seja o valor atual.
$sed = "sudo sed -i"
foreach ($chave in $valores.Keys) {
    $sed += " -e 's/^\(  $($chave):\).*/\1 $($valores[$chave])/'"
}
$sed += " /etc/raft-ha-manager/node.yaml"

$conferir = "grep -E 'ms:|pre-vote|check-quorum' /etc/raft-ha-manager/node.yaml"
$zerar = "sudo rm -f /var/lib/raft-ha-manager/raft-log.jsonl /var/lib/raft-ha-manager/raft-state.json"

# 1. Descobre qual nó tem o PostgreSQL PRIMARY pelo último status que o agente registrou
#    (o pg_lsclusters mostra "online" tanto no primary quanto no standby).
$primaries = @()
foreach ($no in "node-1", "node-2") {
    $saida = ssh "ubuntu@$($nos[$no])" "journalctl -u raft-ha-manager --no-pager | grep 'Status do PostgreSQL mudou' | tail -1"
    Log "$($no): $saida"
    if ($saida -match "PRIMARY\.?\s*$") { $primaries += $no }
}
if ($primaries.Count -ne 1) { throw "Esperava 1 PRIMARY, achei $($primaries.Count). Confira o cluster antes de continuar." }
$primary = $primaries[0]
$outro = if ($primary -eq "node-1") { "node-2" } else { "node-1" }
Log "PRIMARY: $primary"

# 2. Para os agentes: primeiro os seguidores, por último o primary (evita failover).
foreach ($no in $outro, "node-3", $primary) {
    Log "Parando o agente do $no"
    ssh "ubuntu@$($nos[$no])" "sudo -n systemctl stop raft-ha-manager"
}

# 3. Troca os valores (pede a senha do sudo em cada VM).
foreach ($no in $nos.Keys) {
    Log "Configurando o $no (perfil $Perfil). Digite a senha do sudo se for pedida."
    $cmd = $sed
    if ($ZerarMandatos) { $cmd += " && $zerar" }
    $cmd += " && $conferir"
    ssh -t "ubuntu@$($nos[$no])" $cmd
    if ($LASTEXITCODE -ne 0) { throw "Falha ao configurar o $no. Agentes continuam parados." }
}

# 4. Sobe o primary e o árbitro, espera a eleição e só então o outro nó.
foreach ($no in $primary, "node-3") {
    Log "Subindo o agente do $no"
    ssh "ubuntu@$($nos[$no])" "sudo -n systemctl start raft-ha-manager"
}
$espera = [int]($valores["election-timeout-max-ms"] / 1000) + 15
Log "Esperando $espera s pela eleição"
Start-Sleep -Seconds $espera
Log "Subindo o agente do $outro"
ssh "ubuntu@$($nos[$outro])" "sudo -n systemctl start raft-ha-manager"

Log "Pronto. Espere mais $espera s antes de considerar o cluster estável e confira o painel."
