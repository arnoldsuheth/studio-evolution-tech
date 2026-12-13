# AI Node Lite - desinstalar: para o AI Node Lite, religa o que o app desligou da inicialização e remove a tarefa, os atalhos, os arquivos e a chave do registro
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

# Antes de apagar: religa tudo o que o botão "O que abre com o Windows" desligou
$falhou = 0; $religados = 0
$off = Join-Path $b 'inicio-desligados'   # atalhos tirados da pasta Inicializar
$ini = [Environment]::GetFolderPath('Startup')
foreach($f in @(Get-ChildItem -LiteralPath $off -File -ErrorAction SilentlyContinue)){
  $alvo = Join-Path $ini $f.Name
  try{ if(Test-Path -LiteralPath $alvo){ Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop }else{ Move-Item -LiteralPath $f.FullName -Destination $alvo -ErrorAction Stop }; $religados++ }catch{ $falhou++ }
}
$chaveBk = 'HKCU:\Software\AI-Node-Lite\Desligados'   # programas tirados do registro (Run), guardados aqui como "HKCU|nome" ou "HKLM|nome"
$bk = Get-ItemProperty -Path $chaveBk -ErrorAction SilentlyContinue
if($bk){
  foreach($pr in @($bk.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' })){
    $q = $pr.Name -split '\|',2
    if($q.Count -ne 2){ continue }
    $run = if($q[0] -eq 'HKLM'){ 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run' }else{ 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' }
    try{ New-ItemProperty -Path $run -Name $q[1] -Value ([string]$pr.Value) -PropertyType String -Force -ErrorAction Stop | Out-Null; Remove-ItemProperty -Path $chaveBk -Name $pr.Name -ErrorAction SilentlyContinue; $religados++ }catch{ $falhou++ }
  }
}
if($religados -eq 1){ Write-Host 'Religado na inicialização do Windows: 1 programa que o AI Node Lite tinha desligado.' }
elseif($religados -gt 1){ Write-Host ("Religados na inicialização do Windows: {0} programas que o AI Node Lite tinha desligado." -f $religados) }

# Remove a chave do registro (só se tudo foi religado; senão a cópia fica guardada para não perder nada)
if($falhou -eq 0){ Remove-Item -Path 'HKCU:\Software\AI-Node-Lite' -Recurse -Force -ErrorAction SilentlyContinue }
else{ Write-Host ("Não consegui religar {0} (precisa de permissão de administrador). A lista ficou guardada no registro, em HKCU\Software\AI-Node-Lite." -f $(if($falhou -eq 1){'1 programa'}else{"$falhou programas"})) }

Remove-Item (Join-Path $b 'config.json') -Force -ErrorAction SilentlyContinue
Write-Host 'AI Node Lite removido deste PC.'
# apaga a pasta inteira do AI Node Lite depois que este arquivo fechar (ele roda de dentro dela)
if($falhou -eq 0){ Start-Process cmd.exe -ArgumentList '/c','timeout /t 3 >nul & rmdir /s /q',('"' + $b + '"') -WindowStyle Hidden }
else{ Start-Process cmd.exe -ArgumentList '/c','timeout /t 3 >nul & rmdir /s /q',('"' + (Join-Path $b 'app') + '"') -WindowStyle Hidden }   # os atalhos que não voltaram ficam em inicio-desligados
Start-Sleep 4
