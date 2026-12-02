# AI Node Lite - partes usadas por todos os arquivos (endereço da caixa de recados e leitura da configuração)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$LiteVersao = '0.2.1'
$LiteUrl    = 'https://mgqwzaizkllkqqqbbcna.supabase.co/rest/v1/rpc/'
$LiteChave  = 'sb_publishable_nBJrSlD-qcQg26UIhVCWkQ_d9_fZCPc'   # chave pública: sozinha não abre nada
$LiteApp    = 'https://www.studioevolutiontech.com.br/ainodelite/'
$LiteArquivos = 'comum.ps1','acoes.ps1','ai-node-lite.ps1','ligar-celular.ps1','desinstalar.ps1'
$LiteBase   = Join-Path $env:LOCALAPPDATA 'AI-Node-Lite'
$LiteCfg    = Join-Path $LiteBase 'config.json'
$LiteLogs   = Join-Path $LiteBase 'registros'
New-Item -ItemType Directory -Force -Path $LiteLogs | Out-Null

# Chama uma função da caixa de recados e devolve a resposta
function Lite-Rpc($nome, $dados){
  $json = $dados | ConvertTo-Json -Compress -Depth 6
  Invoke-RestMethod -Method Post -Uri ($LiteUrl + $nome) -Headers @{ apikey = $LiteChave } `
    -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 25
}

# O segredo do PC fica guardado criptografado pelo próprio Windows (só este usuário consegue ler)
function Lite-LerConfig {
  if(-not (Test-Path $LiteCfg)){ return $null }
  $c = Get-Content $LiteCfg -Raw | ConvertFrom-Json
  $s = $c.segredo | ConvertTo-SecureString
  $segredo = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
  [pscustomobject]@{ pc = $c.pc; segredo = $segredo; nome = $c.nome }
}
function Lite-SalvarConfig($pc, $segredo, $nome){
  $prot = ConvertTo-SecureString $segredo -AsPlainText -Force | ConvertFrom-SecureString
  @{ pc = $pc; segredo = $prot; nome = $nome } | ConvertTo-Json | Set-Content $LiteCfg -Encoding UTF8
}
function Lite-Log($t){ Add-Content (Join-Path $LiteLogs 'ai-node-lite.log') ("{0:dd/MM HH:mm:ss}  {1}" -f (Get-Date),$t) -Encoding UTF8 }

# Atualização automática: confere se há versão nova publicada e troca os arquivos sozinho
function Lite-Atualizar {
  try{
    $nova = (Invoke-RestMethod -Uri ($LiteApp + 'pc/versao.txt?t=' + [DateTime]::Now.Ticks) -TimeoutSec 20).ToString().Trim()
    if(-not $nova -or $nova -eq $LiteVersao){ return $false }
    $tmp = Join-Path $LiteBase 'atualizando'; New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    foreach($a in $LiteArquivos){ Invoke-WebRequest -Uri ($LiteApp + 'pc/' + $a + '?v=' + $nova) -OutFile (Join-Path $tmp $a) -UseBasicParsing -TimeoutSec 30 }
    foreach($a in $LiteArquivos){   # só troca se todos os arquivos novos estiverem sem erro de escrita
      $erros = $null; [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $tmp $a),[ref]$null,[ref]$erros) | Out-Null
      if($erros.Count -gt 0){ Lite-Log "atualização $nova cancelada: erro em $a"; return $false }
    }
    $destino = Join-Path $LiteBase 'app'
    foreach($a in $LiteArquivos){ Copy-Item (Join-Path $tmp $a) (Join-Path $destino $a) -Force }
    Lite-Log "atualizado de $LiteVersao para $nova"
    return $true
  }catch{ return $false }
}

# Para o AI Node Lite que estiver rodando neste PC (usado ao instalar, atualizar e desinstalar)
function Lite-Parar {
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*\AI-Node-Lite\app\*' -and $_.CommandLine -like '*-WindowStyle Hidden*' -and $_.CommandLine -notlike '*ligar-celular*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
