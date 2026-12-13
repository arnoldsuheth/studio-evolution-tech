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
$acoes = @{ checkup='Acao-checkup'; limpar='Acao-limpar'; lixeira='Acao-lixeira'; downloads='Acao-downloads'; mesa='Acao-mesa'; desfazer='Acao-desfazer'; duplicados='Acao-duplicados'; lento='Acao-lento'
  espaco='Acao-espaco'; grandes='Acao-grandes'; pesado='Acao-pesado'; internet='Acao-internet'; atualizacoes='Acao-atualizacoes'; virus='Acao-virus'
  arrumar='Acao-arrumar'; zip='Acao-zip'; fotos='Acao-fotos'; antigos='Acao-antigos'; instaladores='Acao-instaladores'; inicio='Acao-inicio'
  reiniciar='Acao-reiniciar'; bloquear='Acao-bloquear'; copiardrive='Acao-copiardrive'; drivegrandes='Acao-drivegrandes'; driveduplicados='Acao-driveduplicados'; emdia='Acao-emdia'; atualizar='Acao-atualizar' }
while($true){
  if((Get-Date) -ge $proximaAtualizacao){
    $proximaAtualizacao = (Get-Date).AddHours(6)
    if(Lite-Atualizar){   # arquivos novos: liga o AI Node Lite atualizado e este se despede
      $trava.ReleaseMutex()
      try{ Start-ScheduledTask -TaskName 'AI Node Lite' -ErrorAction Stop }catch{ Start-Process wscript.exe -ArgumentList ('"' + (Join-Path $aqui 'iniciar-ai-node-lite.vbs') + '"') }   # volta com a mesma permissão
      exit
    }
  }
  try{
    $d = Get-PSDrive C
    if(-not $pastasEm -or ((Get-Date)-$pastasEm).TotalMinutes -gt 5){ try{ $listaPastas = @(ListaPastas) }catch{ $listaPastas = @() }; $empresaPc = PcDeEmpresa; $pastasEm = Get-Date }   # pastas que o celular mostra para escolher
    $info = @{ livre=[int64]$d.Free; total=[int64]($d.Used+$d.Free); maquina=$env:COMPUTERNAME; versao=$LiteVersao; canal=$LiteCanal; pastas=$listaPastas; empresa=$empresaPc }
    $r = Lite-Rpc 'lite_pc_ping' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo; p_info=$info }
    if($r.pedido){
      $p = $r.pedido; Lite-Log "pedido $($p.id): $($p.botao)"
      $ok = $true
      $global:LiteArgs = $p.args; $global:LitePedidoAtual = [int64]$p.id; $global:LiteCfgAtual = $cfg; $global:LiteCancelou = $false; $global:LitePulsoEm = [datetime]::MinValue
      if(-not $acoes.ContainsKey([string]$p.botao)){ $ok=$false; $txt='Este botão precisa de uma versão mais nova do AI Node Lite.' } else {
      try{ $txt = [string](& $acoes[$p.botao]) }catch{ $ok=$false; Lite-Log ("pedido $($p.id) ($($p.botao)) deu erro: " + $_.Exception.Message); $txt = 'Não consegui terminar. Tente de novo ou fale com a gente.' } }   # o detalhe técnico do erro fica só no registro deste PC
      $global:LitePedidoAtual = $null
      Lite-Rpc 'lite_pc_resultado' @{ p_pc=$cfg.pc; p_segredo=$cfg.segredo; p_pedido=[int64]$p.id; p_ok=$ok; p_resultado=$txt } | Out-Null
      Lite-Log "pedido $($p.id) terminou: $ok"
      if($global:LiteReiniciar){   # o botão Atualizar trouxe arquivos novos: liga a versão nova e esta se despede
        $trava.ReleaseMutex()
        try{ Start-ScheduledTask -TaskName 'AI Node Lite' -ErrorAction Stop }catch{ Start-Process wscript.exe -ArgumentList ('"' + (Join-Path $aqui 'iniciar-ai-node-lite.vbs') + '"') }
        exit
      }
      $pastasEm = $null   # depois de cada botão a lista de pastas vai atualizada (ex.: a pasta Compactados que acabou de nascer)
      continue
    }
    # consulta rápido (4 s) quando o app está aberto; devagar (30 s) quando ninguém usa; pausado: 2 min
    # sem chave ou pausado: espera mais (60 s), mas fica rápido enquanto o app está aberto para a ativação valer na hora
    if($r.rapido){ Start-Sleep -Seconds 4 } elseif(-not $r.ativo){ Start-Sleep -Seconds 60 } else { Start-Sleep -Seconds 30 }
  }catch{
    Lite-Log ("sem conexão: " + $_.Exception.Message); Start-Sleep -Seconds 30
  }
}
