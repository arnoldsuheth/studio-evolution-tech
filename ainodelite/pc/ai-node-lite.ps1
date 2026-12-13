# AI Node Lite - roda em segundo plano, olha a caixa de recados (4 s com o app aberto, 30 s sem ninguém usando) e faz o que o celular pediu
$ErrorActionPreference = 'Stop'
$aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $aqui 'comum.ps1'); . (Join-Path $aqui 'acoes.ps1')
$trava = New-Object System.Threading.Mutex($false,'Local\AINodeLite')
try{ $livre = $trava.WaitOne(0) }catch{ $livre = $true }   # o AI Node Lite anterior foi fechado de repente: pode seguir
if(-not $livre){ exit }   # o AI Node Lite já está rodando
$cfg = Lite-LerConfig
if(-not $cfg){ exit }
Lite-Log "AI Node Lite ligado (versão $LiteVersao)"
$proximaAtualizacao = Get-Date   # confere atualização ao ligar e depois a cada 6 horas
$acoes = @{ checkup='Acao-checkup'; limpar='Acao-limpar'; lixeira='Acao-lixeira'; downloads='Acao-downloads'; mesa='Acao-mesa'; desfazer='Acao-desfazer'; duplicados='Acao-duplicados'; lento='Acao-lento' }
while($true){
  if((Get-Date) -ge $proximaAtualizacao){
    $proximaAtualizacao = (Get-Date).AddHours(6)
    if(Lite-Atualizar){   # arquivos novos: liga o AI Node Lite atualizado e este se despede
      $trava.ReleaseMutex(); Start-Process wscript.exe -ArgumentList ('"' + (Join-Path $aqui 'iniciar-ai-node-lite.vbs') + '"'); exit
    }
  }
  try{
    $d = Get-PSDrive C
    $info = @{ livre=[int64]$d.Free; total=[int64]($d.Used+$d.Free); maquina=$env:COMPUTERNAME; versao=$LiteVersao }
    $r = Lite-Rpc 'lite_pc_ping' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo; p_info=$info }
    if($r.pedido){
      $p = $r.pedido; Lite-Log "pedido $($p.id): $($p.botao)"
      $ok = $true
      try{ $txt = [string](& $acoes[$p.botao]) }catch{ $ok=$false; Lite-Log ("pedido $($p.id) ($($p.botao)) deu erro: " + $_.Exception.Message); $txt = 'Não consegui terminar. Tente de novo ou fale com a gente.' }   # o detalhe técnico fica só no registro deste PC
      Lite-Rpc 'lite_pc_resultado' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo; p_pedido=[int64]$p.id; p_ok=$ok; p_resultado=$txt } | Out-Null
      Lite-Log "pedido $($p.id) terminou: $ok"
      continue
    }
    # consulta rápido (4 s) quando o app está aberto; devagar (30 s) quando ninguém usa; pausado: 2 min
    # sem chave ou pausado: espera mais (60 s), mas fica rápido enquanto o app está aberto para a ativação valer na hora
    if($r.rapido){ Start-Sleep -Seconds 4 } elseif(-not $r.ativo){ Start-Sleep -Seconds 60 } else { Start-Sleep -Seconds 30 }
  }catch{
    Lite-Log ("sem conexão: " + $_.Exception.Message); Start-Sleep -Seconds 30
  }
}
