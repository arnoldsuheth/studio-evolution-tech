# AI Node Lite - desinstalar: para o AI Node Lite e remove a tarefa, os atalhos e os arquivos (os registros de arrumação ficam)
$aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
$adm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Unregister-ScheduledTask -TaskName 'AI Node Lite' -Confirm:$false -ErrorAction SilentlyContinue
if(-not $adm -and (Get-ScheduledTask -TaskName 'AI Node Lite' -ErrorAction SilentlyContinue)){ Start-Process powershell.exe -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',('"' + $MyInvocation.MyCommand.Path + '"')); exit }   # só instalações antigas, feitas com administrador
. (Join-Path $aqui 'comum.ps1')
Stop-ScheduledTask -TaskName 'AI Node Lite' -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName 'AI Node Lite' -Confirm:$false -ErrorAction SilentlyContinue
Lite-Parar
Remove-Item (Join-Path ([Environment]::GetFolderPath('Startup')) 'AI Node Lite.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'AI Node Lite') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Ligar celular - AI Node Lite.lnk') -Force -ErrorAction SilentlyContinue
$b = Join-Path $env:LOCALAPPDATA 'AI-Node-Lite'
Remove-Item (Join-Path $b 'config.json') -Force -ErrorAction SilentlyContinue
Write-Host 'AI Node Lite removido deste PC.'
Start-Process cmd.exe -ArgumentList '/c','timeout /t 3 >nul & rmdir /s /q',('"' + (Join-Path $b 'app') + '"') -WindowStyle Hidden   # apaga a pasta depois que este arquivo fechar
Start-Sleep 2
