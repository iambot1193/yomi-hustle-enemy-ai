# Valida a sintaxe dos scripts do mod, remove BOM (quebra o parser do Godot) e
# empacota para a pasta de mods do jogo. Rodar da raiz do projeto ou de qualquer
# lugar — os caminhos sao absolutos.
# Qual mod empacotar: EnemyLocalCoop (2v1/2v2, precisa do MultiHustle) ou
# EnemyAI (vanilla, autoplay). Uso: .\deploy.ps1 EnemyAI
param([string]$Mod = "EnemyLocalCoop")

$ErrorActionPreference = "Stop"

$src    = "D:\dev\yomi hustle\mods\$Mod"
$dest   = "D:\Steam\steamapps\common\YourOnlyMoveIsHUSTLE\mods\$Mod.zip"
$python = "C:\Users\Pichau\AppData\Local\Programs\Python\Python311\python.exe"
$check  = "D:\dev\yomi hustle\tools\build\gdcheck.py"

# 0. Dumps: ~1.6 GB cada e um por partida travada -- 17 deles comeram 27 GB antes
#    de alguem reparar. Guarda os KEEP_DUMPS mais novos (o do crash em analise e o
#    anterior, pra comparar assinatura) e apaga o resto. Roda aqui porque todo
#    ciclo de teste passa por um deploy.
$KEEP_DUMPS = 2
$old = Get-ChildItem "D:\dev\yomi hustle\crashdumps" -Filter *.dmp -EA SilentlyContinue |
       Sort-Object LastWriteTime -Descending | Select-Object -Skip $KEEP_DUMPS
if ($old) {
    $gb = [math]::Round(($old | Measure-Object Length -Sum).Sum / 1GB, 1)
    $old | Remove-Item -Force
    Write-Host "$($old.Count) dumps antigos apagados ($gb GB)" -ForegroundColor Yellow
}

# 1. BOM: Set-Content pode gravar UTF8 com BOM e o Godot recusa o arquivo
foreach ($f in Get-ChildItem "$src\*.gd") {
    $b = [System.IO.File]::ReadAllBytes($f.FullName)
    if ($b[0] -eq 0xEF) {
        Write-Host "BOM removido de $($f.Name)" -ForegroundColor Yellow
        [System.IO.File]::WriteAllBytes($f.FullName, $b[3..($b.Length - 1)])
    }
}

# 2. Sintaxe (tabs vs espacos, parenteses, corpo de func indentado).
#    Nao substitui o parser do Godot, mas pega os erros que mais quebram o mod.
$gd = (Get-ChildItem "$src\*.gd" | ForEach-Object { $_.FullName })
& $python $check @gd
if ($LASTEXITCODE -ne 0) { throw "gdcheck falhou" }

# 2b. O mod so usa o que existe no jogo instalado (o jogo atualiza sozinho pelo Steam;
#     metodo que sumiu passa calado no release, ESTADO_ATUAL §96).
if ($Mod -eq "EnemyAI") {
    & $python "D:\dev\yomi hustle\tools\tests\test_vanilla_api.py"
    if ($LASTEXITCODE -ne 0) { throw "test_vanilla_api falhou" }
}

# 3. Empacota a PASTA (o zip precisa ter EnemyLocalCoop/ na raiz).
#    Compress-Archive grava separador "\" nos nomes das entradas e o mod loader
#    do jogo nao encontra os arquivos -- por isso o zip sai pelo zipfile do
#    Python, que aceita o arcname com "/" explicito.
#    Script em arquivo proprio (tools\zip_mod.py), nao inline -- um heredoc
#    '@ ... '@ inline aqui foi silenciosamente corrompido por uma camada de
#    execucao que reescreveu as aspas duplas do Python, e o erro nao parava o
#    script (nao ha checagem de exit code depois desta chamada), entao o zip
#    antigo ficava parado no lugar sem aviso nenhum.
& $python "D:\dev\yomi hustle\tools\build\zip_mod.py" $src $dest
if ($LASTEXITCODE -ne 0) { throw "zip_mod.py falhou" }
$info = Get-Item $dest
# o marcador de build fica no ModMain.gd (Coop) ou no game.gd (EnemyAI)
# ponytail (2026-08-03): so a linha do print(), nao qualquer "build <palavra>".
# O padrao antigo pegava o PRIMEIRO match em ordem alfabetica de arquivo e
# imprimiu "build anterior" (texto de um comentario do AIController.gd) no lugar
# da versao real -- e confundir build com build ja custou uma regressao
# fantasma reportada (ESTADO_ATUAL §28.3).
$build = (Select-String -Path "$src\*.gd" -Pattern 'print\("\w+: (build [\w-]+)"' | Select-Object -First 1).Matches.Groups[1].Value
Write-Host "OK: $build -> $dest ($([math]::Round($info.Length/1KB,1)) KB)" -ForegroundColor Green
