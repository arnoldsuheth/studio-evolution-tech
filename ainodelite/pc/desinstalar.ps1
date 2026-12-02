# AI Node Lite - desinstalar: para o AI Node Lite e remove os atalhos e arquivos (os registros de arrumação ficam)
$aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $aqui 'comum.ps1')
Lite-Parar
Remove-Item (Join-Path ([Environment]::GetFolderPath('Startup')) 'AI Node Lite.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'AI Node Lite') -Recurse -Force -ErrorAction SilentlyContinue
$b = Join-Path $env:LOCALAPPDATA 'AI-Node-Lite'
Remove-Item (Join-Path $b 'app') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $b 'config.json') -Force -ErrorAction SilentlyContinue
Write-Host 'AI Node Lite removido deste PC.'; Start-Sleep 3
