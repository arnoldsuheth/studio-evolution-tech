# AI Node Lite - partes usadas por todos os arquivos (endereço da caixa de recados e leitura da configuração)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$LiteVersao = '0.5.1'
$LiteUrl    = 'https://mgqwzaizkllkqqqbbcna.supabase.co/rest/v1/rpc/'
$LiteChave  = 'sb_publishable_nBJrSlD-qcQg26UIhVCWkQ_d9_fZCPc'   # chave pública: sozinha não abre nada
$LiteApp    = 'https://www.studioevolutiontech.com.br/ainodelite/'
$LiteCanal  = 'pc5/'   # canal da versão 0.5 (os PCs antigos continuam no canal pc/)
$LiteArquivos = 'comum.ps1','acoes.ps1','ai-node-lite.ps1','ligar-celular.ps1','desinstalar.ps1'
# Chave pública do Studio Evolution Tech: o PC só aceita atualização assinada com a chave privada que combina com ela
$LiteChavePublica = '<RSAKeyValue><Modulus>5mrvsPXUz/0YTm4vfWt2lU4xrk/LVHDVMWWATy8prn7vV9dJWsD1PbzXPjFcLfFazQNO9JGeQB1nICLOc1/2vir+N/BiM7oafjOQm0xxQPGNjFhKuCPIHa9zGG6ex2Yht8PyXZoyc7h9hhNx0n9AKJh38qIeOc0dRX/mGL0ZsueASo/Txvy99QNB8AloXgwOU1B7eZ+R9vkrffhuO4xQXISp1QJguFVX1fWH6U1CzxsBCtCLHU51OlVTnJysvN0Ic6sSpbpwDfdv0/QI/iowEzpe1mroyDvZ3sZGthmQzbLdDhPBt0XP42aBkWHsoonWDXezZsyrdhUH5cT8vXisUeREPnCedU/x9Up/VQVyIbMZ0teF3C17J5wSX1TFDE2LMCSObIIZutVgnIZL5bvNNyLhHy4q3bypvDfew3poC+BsxJdcL9XVFhUyHnlT2LN2GMAQyPGC1YkccnVpKxhOm5rD7lrr5/O/k4yVWAkWbfMKfH9ghZMXkBcbbaV4+b8X</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'
$LiteTermos = '2026-12-03'   # versão dos Termos de uso aceitos na instalação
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

# Confere a assinatura digital: só passa se o arquivo foi assinado pelo Studio Evolution Tech
function Lite-AssinaturaOk([byte[]]$dados, [string]$assinaturaB64){
  try{ $assinatura = [Convert]::FromBase64String($assinaturaB64.Trim()) }catch{ return $false }
  $xml = [xml]$LiteChavePublica
  $par = New-Object System.Security.Cryptography.RSAParameters
  $par.Modulus  = [Convert]::FromBase64String($xml.RSAKeyValue.Modulus)
  $par.Exponent = [Convert]::FromBase64String($xml.RSAKeyValue.Exponent)
  try{   # jeito moderno (Windows 10 e 11)
    $rsa = New-Object System.Security.Cryptography.RSACng
    $rsa.ImportParameters($par)
    if($rsa.VerifyData($dados, $assinatura, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)){ return $true }
  }catch{}
  try{   # jeito antigo, se o moderno não existir
    $rsa2 = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    $rsa2.PersistKeyInCsp = $false
    $rsa2.ImportParameters($par)
    $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($dados)
    return $rsa2.VerifyHash($hash, '2.16.840.1.101.3.4.2.1', $assinatura)
  }catch{ return $false }
}

# Atualização automática: confere se há versão nova, se ela foi assinada pelo Studio e se cada arquivo bate com a assinatura
function Lite-Atualizar {
  try{
    $nova = (Invoke-RestMethod -Uri ($LiteApp + $LiteCanal + 'versao.txt?t=' + [DateTime]::Now.Ticks) -TimeoutSec 20).ToString().Trim()
    if(-not $nova -or $nova -eq $LiteVersao){ return $false }
    if([version]$nova -le [version]$LiteVersao){ return $false }   # nunca volta para uma versão mais velha
    $tmp = Join-Path $LiteBase 'atualizando'; New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $man = Join-Path $tmp 'manifesto.txt'
    Invoke-WebRequest -Uri ($LiteApp + $LiteCanal + 'manifesto.txt?v=' + $nova) -OutFile $man -UseBasicParsing -TimeoutSec 30
    $sig = (Invoke-RestMethod -Uri ($LiteApp + $LiteCanal + 'manifesto.sig?v=' + $nova) -TimeoutSec 20).ToString()
    $bytes = [IO.File]::ReadAllBytes($man)
    if(-not (Lite-AssinaturaOk $bytes $sig)){ Lite-Log "atualização $nova recusada: assinatura não confere"; return $false }
    $linhas = @([Text.Encoding]::UTF8.GetString($bytes) -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if($linhas[0] -ne ('versao=' + $nova)){ Lite-Log "atualização $nova recusada: versão diferente da assinada"; return $false }
    $esperado = @{}
    foreach($l in $linhas[1..($linhas.Count-1)]){ $p = $l -split ' ', 2; if($p.Count -eq 2){ $esperado[$p[1]] = $p[0].ToLower() } }
    foreach($a in $LiteArquivos){
      if(-not $esperado.ContainsKey($a)){ Lite-Log "atualização $nova recusada: $a fora da assinatura"; return $false }
      $f = Join-Path $tmp $a
      Invoke-WebRequest -Uri ($LiteApp + $LiteCanal + $a + '?v=' + $nova) -OutFile $f -UseBasicParsing -TimeoutSec 30
      if((Get-FileHash $f -Algorithm SHA256).Hash.ToLower() -ne $esperado[$a]){ Lite-Log "atualização $nova recusada: $a foi alterado"; return $false }
    }
    foreach($a in $LiteArquivos){   # só troca se todos os arquivos novos estiverem sem erro de escrita
      $erros = $null; [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $tmp $a),[ref]$null,[ref]$erros) | Out-Null
      if($erros.Count -gt 0){ Lite-Log "atualização $nova cancelada: erro em $a"; return $false }
    }
    $destino = Join-Path $LiteBase 'app'
    foreach($a in $LiteArquivos){ Copy-Item (Join-Path $tmp $a) (Join-Path $destino $a) -Force }
    Lite-Log "atualizado de $LiteVersao para $nova (assinatura conferida)"
    $global:LiteNovaVersao = $nova
    return $true
  }catch{ return $false }
}

# Durante um pedido: a cada 3 segundos avisa o painel que o PC está ligado e pergunta se pediram para parar
$global:LitePedidoAtual = $null; $global:LiteCfgAtual = $null; $global:LiteCancelou = $false; $global:LitePulsoEm = [datetime]::MinValue
function Lite-DevoParar {
  if($global:LiteCancelou){ return $true }
  if(-not $global:LitePedidoAtual -or -not $global:LiteCfgAtual){ return $false }
  if(((Get-Date) - $global:LitePulsoEm).TotalSeconds -lt 3){ return $false }
  $global:LitePulsoEm = Get-Date
  try{
    $r = Lite-Rpc 'lite_pc_pulso' @{ p_pc=$global:LiteCfgAtual.pc; p_segredo=$global:LiteCfgAtual.segredo; p_pedido=[int64]$global:LitePedidoAtual }
    if($r.cancelar){ $global:LiteCancelou = $true; Lite-Log "pedido $($global:LitePedidoAtual): parado a pedido do celular" }
  }catch{}
  return $global:LiteCancelou
}

# Para o AI Node Lite que estiver rodando neste PC (usado ao instalar, atualizar e desinstalar)
function Lite-Parar {
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*\AI-Node-Lite\app\*' -and $_.CommandLine -like '*-WindowStyle Hidden*' -and $_.CommandLine -notlike '*ligar-celular*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
