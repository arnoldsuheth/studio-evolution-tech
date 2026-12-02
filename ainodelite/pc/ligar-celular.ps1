# AI Node Lite - mostra o código de 6 números para ligar um celular a este PC
$aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $aqui 'comum.ps1')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$cfg = Lite-LerConfig
if(-not $cfg){ [System.Windows.Forms.MessageBox]::Show('O AI Node Lite ainda não foi instalado neste PC.','AI Node Lite') | Out-Null; exit }
try{
  $antes = [int](Lite-Rpc 'lite_pc_celulares' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo })
  $cod = [string](Lite-Rpc 'lite_pc_novo_codigo' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo })
}catch{ [System.Windows.Forms.MessageBox]::Show('Sem internet agora. Tente de novo em instantes.','AI Node Lite') | Out-Null; exit }

$escuro=[Drawing.Color]::FromArgb(20,21,24); $laranja=[Drawing.Color]::FromArgb(255,138,42); $cinza=[Drawing.Color]::FromArgb(154,160,168)
$f = New-Object Windows.Forms.Form
$f.Text='AI Node Lite'; $f.Size=New-Object Drawing.Size(460,420); $f.StartPosition='CenterScreen'; $f.BackColor=$escuro; $f.FormBorderStyle='FixedDialog'; $f.MaximizeBox=$false; $f.TopMost=$true
function Rot($t,$y,$tam,$cor,$neg){ $l=New-Object Windows.Forms.Label; $l.Text=$t; $l.ForeColor=$cor; $l.AutoSize=$false; $l.Width=440; $l.Height=[int]($tam*2.2); $l.Left=0; $l.Top=$y; $l.TextAlign='MiddleCenter'; $st= if($neg){[Drawing.FontStyle]::Bold}else{[Drawing.FontStyle]::Regular}; $l.Font=New-Object Drawing.Font('Segoe UI',$tam,$st); $f.Controls.Add($l); $l }
Rot 'AI Node Lite' 24 18 ([Drawing.Color]::White) $true | Out-Null
Rot 'PENSA. CONECTA. EXECUTA.' 66 8 $laranja $false | Out-Null
Rot 'Código para ligar o celular' 110 11 $cinza $false | Out-Null
$c = Rot ($cod.Substring(0,3)+' '+$cod.Substring(3)) 140 34 $laranja $true
$c.Font = New-Object Drawing.Font('Consolas',34,[Drawing.FontStyle]::Bold)
$st = Rot "No celular, abra o app AI Node Lite`ne digite este código. Ele vale 10 minutos." 225 10 $cinza $false
$st.Height = 50
$b = New-Object Windows.Forms.Button; $b.Text='Fechar'; $b.Width=160; $b.Height=40; $b.Left=140; $b.Top=310; $b.FlatStyle='Flat'; $b.BackColor=$laranja; $b.ForeColor=$escuro; $b.Font=New-Object Drawing.Font('Segoe UI',11,[Drawing.FontStyle]::Bold); $b.Add_Click({ $f.Close() }); $f.Controls.Add($b)
$tm = New-Object Windows.Forms.Timer; $tm.Interval = 3000
$tm.Add_Tick({ try{ $agora=[int](Lite-Rpc 'lite_pc_celulares' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo }); if($agora -gt $antes){ $tm.Stop(); $c.Text='Ligado!'; $c.ForeColor=[Drawing.Color]::FromArgb(42,208,124); $st.Text="Pronto! Agora é só usar o app no celular.`nPode fechar esta janela." } }catch{} })
$tm.Start()
[void]$f.ShowDialog()
