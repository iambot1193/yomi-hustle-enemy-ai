# Religa os mods do workshop desligados em 2026-10-30 pra medir o EnemyAI
# limpo (lista em mods_desligados.txt, um .zip.off por linha). Rodar com o jogo
# fechado. So EnemyAI + SoupModOptions ficaram ligados.
foreach ($line in Get-Content "$PSScriptRoot\mods_desligados.txt") {
    $p = $line -replace '^/d/', 'D:\' -replace '/', '\'
    if (Test-Path -LiteralPath $p) {
        Rename-Item -LiteralPath $p -NewName ((Split-Path $p -Leaf) -replace '\.off$', '')
        Write-Host "religado: $p"
    }
}
