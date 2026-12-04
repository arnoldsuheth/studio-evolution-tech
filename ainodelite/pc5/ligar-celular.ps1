# AI Node Lite - gera o código para ligar um celular e abre a página com o QR Code no navegador
param([switch]$Instalado, [switch]$ChaveAtiva)
$aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $aqui 'comum.ps1')
Add-Type -AssemblyName System.Windows.Forms
$cfg = Lite-LerConfig
if(-not $cfg){ [System.Windows.Forms.MessageBox]::Show('O AI Node Lite ainda não foi instalado neste PC.','AI Node Lite') | Out-Null; exit }
$tok = ''   # o token deixa a página do QR renovar o código sozinha (só serve para isso, por 2 horas)
try{ $r = Lite-Rpc 'lite_pc_novo_codigo2' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo }; $cod = [string]$r.codigo; $tok = [string]$r.token }
catch{ try{ $cod = [string](Lite-Rpc 'lite_pc_novo_codigo' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo }) }catch{ [System.Windows.Forms.MessageBox]::Show('Sem internet agora. Tente de novo em instantes.','AI Node Lite') | Out-Null; exit } }
$i = if($Instalado){'1'}else{'0'}; $k = if($ChaveAtiva){'1'}else{'0'}
Start-Process ($LiteApp + "ligar.html?c=$cod&i=$i&k=$k&t=$tok")
