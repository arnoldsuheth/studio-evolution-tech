# AI Node Lite - o que o PC sabe fazer. Cada botão do app chama uma destas funções.
# Segurança: nada é apagado de vez (vai para a Lixeira), nada do sistema é tocado,
# toda arrumação fica registrada e pode ser desfeita.
Add-Type -AssemblyName Microsoft.VisualBasic
$Tipos = [ordered]@{
  'Fotos'='.jpg','.jpeg','.png','.gif','.webp','.heic','.bmp'; 'PDFs'='.pdf'
  'Documentos'='.doc','.docx','.txt','.odt','.rtf','.ppt','.pptx'; 'Planilhas'='.xls','.xlsx','.csv','.ods'
  'Vídeos'='.mp4','.mov','.avi','.mkv','.wmv'; 'Músicas'='.mp3','.wav','.m4a','.ogg'
  'Compactados'='.zip','.rar','.7z'; 'Instaladores'='.exe','.msi'
}
# Nomes sem acento que as versões antigas criavam: se a pasta antiga já existe, ela continua sendo usada (não nasce uma pasta repetida ao lado)
$NomeAntigo = @{ 'Vídeos'='Videos'; 'Músicas'='Musicas' }
function PastaDoTipo($pasta,$tipo){
  if($NomeAntigo.ContainsKey($tipo)){ $velha = Join-Path $pasta $NomeAntigo[$tipo]; if(Test-Path -LiteralPath $velha -PathType Container){ return $velha } }
  Join-Path $pasta $tipo
}
# Nome das pastas do Windows em português (no disco elas se chamam Desktop, Documents...)
$NomePt = @{ 'Desktop'='Área de Trabalho'; 'Documents'='Documentos'; 'Pictures'='Imagens'; 'Videos'='Vídeos'; 'Music'='Músicas'; 'Downloads'='Downloads' }
function NomeEmPt($n){ if($NomePt.ContainsKey([string]$n)){ $NomePt[[string]$n] }else{ $n } }
function Tamanho($b){ if($b -ge 1GB){'{0:N1} GB' -f ($b/1GB)}elseif($b -ge 1MB){'{0:N0} MB' -f ($b/1MB)}else{'{0:N0} KB' -f ($b/1KB)} }
function ParaLixeira($c){ [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($c,'OnlyErrorDialogs','SendToRecycleBin') }
function PastaDownloads { Join-Path $env:USERPROFILE 'Downloads' }
# Pastas do próprio usuário (nunca rede, nunca Windows ou programas)
function PastasDoUsuario {
  @((PastaDownloads),[Environment]::GetFolderPath('Desktop'),[Environment]::GetFolderPath('MyDocuments'),[Environment]::GetFolderPath('MyPictures'),[Environment]::GetFolderPath('MyVideos'),[Environment]::GetFolderPath('MyMusic')) |
    Where-Object { $_ -and -not $_.StartsWith('\\') -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
}
# Percorre só arquivos de verdade: não entra em atalhos de pasta (junções) nem em pastas da rede
function ArquivosSeguros($raiz,[int]$max=300000){
  if(-not $raiz -or $raiz.StartsWith('\\')){ return }
  try{ $topo = Get-Item -LiteralPath $raiz -Force -ErrorAction Stop }catch{ return }
  if($topo.Attributes -band [IO.FileAttributes]::ReparsePoint){ return }
  $pilha = New-Object System.Collections.Stack; $pilha.Push($topo); $n = 0
  while($pilha.Count -gt 0){
    $d = $pilha.Pop()
    try{ $itens = $d.GetFileSystemInfos() }catch{ continue }
    foreach($i in $itens){
      if($i.Attributes -band [IO.FileAttributes]::ReparsePoint){ continue }
      if($i -is [IO.DirectoryInfo]){ $pilha.Push($i) } else { $i; $n++; if($n -ge $max){ return } }
    }
  }
}
# PC de empresa (ligado a um domínio): botões que mexem em arquivos não rodam
function PcDeEmpresa { try{ [bool](Get-CimInstance Win32_ComputerSystem).PartOfDomain }catch{ $false } }
$MsgEmpresa = 'Este PC é de empresa (está numa rede corporativa). Por segurança, este botão não roda aqui. Os botões de ver continuam funcionando.'

# Check-up: só olha
function Acao-checkup {
  $d = Get-PSDrive C
  $tmp = (Get-ChildItem $env:TEMP -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
  $ini = @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue).Count
  $os = Get-CimInstance Win32_OperatingSystem
  $mem = [math]::Round(100 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize * 100))
  $lig = (Get-Date) - $os.LastBootUpTime
  $solto = @(Get-ChildItem (PastaDownloads) -File -ErrorAction SilentlyContinue).Count
  $l = @()
  $l += "Disco: {0} livres de {1}" -f (Tamanho $d.Free),(Tamanho ($d.Used+$d.Free))
  $l += "Memória em uso agora: $mem%"
  $l += "Temporários para limpar: " + (Tamanho $tmp)
  $l += "Arquivos soltos em Downloads: $solto"
  $l += "Programas que abrem com o Windows: $ini"
  $l += "Ligado há: {0} e {1}" -f (Plural $lig.Days 'dia' 'dias'),(Plural $lig.Hours 'hora' 'horas')
  if($lig.Days -ge 7){ $l += "Dica: reinicie o PC, faz bem para a velocidade." }
  $l -join "`n"
}
# Limpar temporários (mais de 2 dias) -> Lixeira. Usado pelo botão Limpar o PC (e pelo Deixar o PC em dia).
# Proteções: não roda em PC de empresa, só se a pasta TEMP estiver dentro do usuário, não entra em atalhos de pasta,
# pula arquivos em uso, vai para a Lixeira (dá para restaurar), no máximo 2 minutos por vez e para se o celular pedir.
function TempValido { $env:TEMP -and $env:LOCALAPPDATA -and $env:TEMP.StartsWith($env:LOCALAPPDATA,[StringComparison]::OrdinalIgnoreCase) }
function TempAntigos { if(TempValido){ @(ArquivosSeguros $env:TEMP | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-2) }) }else{ @() } }
function LimparTemp {
  $r = [pscustomobject]@{ n=0; b=[int64]0; parou=$false; tempo=$false; fora=$false }
  if(-not (TempValido)){ $r.fora = $true; return $r }
  $inicio = Get-Date
  foreach($a in @(TempAntigos | Sort-Object Length -Descending)){   # os maiores primeiro (libera mais espaço logo)
    if(Lite-DevoParar){ $r.parou=$true; break }
    if(((Get-Date) - $inicio).TotalSeconds -gt 120){ $r.tempo=$true; break }
    try{ $t=$a.Length; ParaLixeira $a.FullName; $r.n++; $r.b+=$t }catch{}   # em uso: pula
  }
  $r
}
function Acao-limpartemp {
  if(PcDeEmpresa){ return $MsgEmpresa }
  $r = LimparTemp
  if($r.fora){ return 'A pasta de temporários deste PC está fora do padrão. Por segurança, nada foi feito.' }
  $msg = (Plural $r.n 'arquivo temporário foi' 'arquivos temporários foram') + (" para a Lixeira ({0})." -f (Tamanho $r.b))
  if($r.parou){ return "Parado a seu pedido. " + $msg }
  if($r.tempo){ return $msg + " Ainda tem mais: toque em Limpar de novo para continuar." }
  $msg + " Arquivos em uso foram pulados."
}
# Parte dos temporários no resumo do Limpar (vai entre parênteses, por isso sem parênteses dentro)
function ResumoTemp($r){
  if($r.fora){ return 'temporários: pasta fora do padrão, não mexi' }
  $t = if($r.n -eq 0){ 'nenhum temporário antigo para a Lixeira' }else{ (Plural $r.n 'temporário antigo' 'temporários antigos') + ', ' + (Tamanho $r.b) + ', ' + $(if($r.n -eq 1){'foi'}else{'foram'}) + ' para a Lixeira' }
  if($r.tempo){ $t += '; ainda tem mais, toque em Limpar de novo' }
  $t
}
# Esvaziar a Lixeira (o app avisa antes que não tem volta)
function Acao-lixeira {
  if(PcDeEmpresa){ return $MsgEmpresa }
  $itens = (New-Object -ComObject Shell.Application).NameSpace(10).Items()
  $n = $itens.Count; $b = 0; foreach($i in $itens){ $b += [int64]$i.Size }
  Clear-RecycleBin -Force -ErrorAction SilentlyContinue
  "Lixeira esvaziada: {0} itens, {1} liberados." -f $n,(Tamanho $b)
}
function Arrumar($pasta,$nome){
  if(PcDeEmpresa){ return $MsgEmpresa }
  $arqs = Get-ChildItem -LiteralPath $pasta -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -notin '.lnk','.url','.ini' -and $_.LastWriteTime -lt (Get-Date).AddMinutes(-10) }
  if(-not $arqs){ if($nome -eq 'Área de Trabalho'){ return 'Área de Trabalho já estava arrumada.' }; return "A pasta $nome já estava arrumada." }
  $reg = Join-Path $LiteLogs ("arrumar-{0}-{1:yyyyMMdd-HHmmss}.csv" -f ($nome -replace '[^\w-]','_'),(Get-Date))
  $lista=@(); $pastas=@{}
  foreach($a in $arqs){
    if(Lite-DevoParar){ break }
    $dn='Outros'; foreach($t in $Tipos.Keys){ if($Tipos[$t] -contains $a.Extension.ToLower()){ $dn=$t; break } }
    # -LiteralPath e CreateDirectory: nomes com [ ] (ex.: "Foto [1].jpg") são tratados como nome, não como curinga
    $dest = PastaDoTipo $pasta $dn; [IO.Directory]::CreateDirectory($dest) | Out-Null
    $novo = Join-Path $dest $a.Name; $i=1
    while(Test-Path -LiteralPath $novo){ $novo = Join-Path $dest ("{0} ({1}){2}" -f $a.BaseName,$i,$a.Extension); $i++ }
    try{ Move-Item -LiteralPath $a.FullName -Destination $novo -ErrorAction Stop; $lista += [pscustomobject]@{De=$a.FullName;Para=$novo}; $pastas[(Split-Path $dest -Leaf)]=1 }catch{}
  }
  if(-not $lista){ return 'Nenhum arquivo pôde ser movido agora (podem estar abertos). Nada foi mudado.' }
  $lista | Export-Csv -LiteralPath $reg -NoTypeInformation -Encoding UTF8
  $np = if($pastas.Count -eq 1){'1 pasta'}else{"$($pastas.Count) pastas"}
  $na = if($lista.Count -eq 1){'1 arquivo organizado'}else{"$($lista.Count) arquivos organizados"}
  "{0} em {1}: {2}. Dá para desfazer." -f $na,$np,(($pastas.Keys | Sort-Object) -join ', ')
}
function Acao-downloads { Arrumar (PastaDownloads) 'Downloads' }
# Ordena os ícones da Área de Trabalho por tipo (igual a: botão direito > Classificar por > Tipo de item)
$CodigoMesa = @"
using System; using System.Runtime.InteropServices;
namespace AINL {
 [StructLayout(LayoutKind.Sequential)] public struct PROPERTYKEY { public Guid fmtid; public uint pid; }
 [StructLayout(LayoutKind.Sequential)] public struct SORTCOLUMN { public PROPERTYKEY propkey; public int direction; }
 [ComImport, Guid("85CB6900-4D95-11CF-960C-0080C7F4EE85"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
 public interface IShellWindows { int Count{get;} [return: MarshalAs(UnmanagedType.IDispatch)] object Item(object i); [return: MarshalAs(UnmanagedType.IUnknown)] object _NewEnum();
  int Register(object a,int b,int c); int RegisterPending(int a,ref object b,ref object c,int d); void Revoke(int a); void OnNavigate(int a,ref object b); void OnActivated(int a,bool b);
  [return: MarshalAs(UnmanagedType.IDispatch)] object FindWindowSW(ref object loc, ref object root, int cls, out int hwnd, int opt); }
 [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 public interface IServiceProvider { [PreserveSig] int QueryService(ref Guid sid, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
 [ComImport, Guid("000214E2-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 public interface IShellBrowser { void a1(); void a2(); void a3(); void a4(); void a5(); void a6(); void a7(); void a8(); void a9(); void a10(); void a11(); void a12();
  [PreserveSig] int QueryActiveShellView([MarshalAs(UnmanagedType.IUnknown)] out object v); }
 [ComImport, Guid("1af3a467-214f-4298-908e-06b03e0b39f9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 public interface IFolderView2 { void b1(); void b2(); void b3(); void b4(); void b5(); void b6(); void b7(); void b8(); void b9(); void b10(); void b11(); void b12(); void b13(); void b14();
  void c1(); void c2(); void c3(); void c4(); void c5(); void c6();
  [PreserveSig] int SetSortColumns([MarshalAs(UnmanagedType.LPArray)] SORTCOLUMN[] cols, int n); }
 public static class Mesa {
  public static int OrdenarPorTipo() {
   var sw = (IShellWindows)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39")));
   object loc = 0; object root = null; int hwnd;
   object disp = sw.FindWindowSW(ref loc, ref root, 8, out hwnd, 1);
   Guid sid = new Guid("4C96BE40-915C-11CF-99D3-00AA004AE837"); Guid iid = typeof(IShellBrowser).GUID; object b;
   int hr = ((IServiceProvider)disp).QueryService(ref sid, ref iid, out b); if (hr != 0) return hr;
   object v; hr = ((IShellBrowser)b).QueryActiveShellView(out v); if (hr != 0) return hr;
   var c = new SORTCOLUMN[1]; c[0].propkey.fmtid = new Guid("B725F130-47EF-101A-A5F1-02608C9EEBAC"); c[0].propkey.pid = 4; c[0].direction = 1;
   return ((IFolderView2)v).SetSortColumns(c, 1);
  }
 }
}
"@
function OrdenarIconesMesa {
  try{ if(-not ('AINL.Mesa' -as [type])){ Add-Type -TypeDefinition $CodigoMesa -ErrorAction Stop }; return ([AINL.Mesa]::OrdenarPorTipo() -eq 0) }catch{ Lite-Log ('ordenar ícones: ' + $_.Exception.Message); return $false }
}
function Acao-mesa {
  $msg = Arrumar ([Environment]::GetFolderPath('Desktop')) 'Área de Trabalho'
  if(OrdenarIconesMesa){ $msg += ' Os ícones da Área de Trabalho foram colocados em ordem por tipo.' }
  $msg
}
function Acao-desfazer {
  $ult = Get-ChildItem $LiteLogs -Filter 'arrumar-*.csv' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if(-not $ult){ return 'Não há arrumação para desfazer.' }
  $n=0; Import-Csv -LiteralPath $ult.FullName | ForEach-Object { if(Test-Path -LiteralPath $_.Para){ try{ Move-Item -LiteralPath $_.Para -Destination $_.De -ErrorAction Stop; $n++ }catch{} } }
  Rename-Item -LiteralPath $ult.FullName -NewName ($ult.Name + '.desfeito')
  if($n -eq 1){'1 arquivo voltou para o lugar de antes.'}else{"$n arquivos voltaram para o lugar de antes."}
}
function Acao-duplicados {
  # Acha arquivos iguais (mesmo conteúdo) nas pastas do usuário. Mostra antes; só as cópias ficam marcadas; vão para a Lixeira.
  if((PcDeEmpresa) -and ((Modo) -eq 'fazer')){ return $MsgEmpresa }
  $pastas = @((PastaDownloads),[Environment]::GetFolderPath('Desktop'),[Environment]::GetFolderPath('MyDocuments'),[Environment]::GetFolderPath('MyPictures'),[Environment]::GetFolderPath('MyVideos')) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
  $arqs = @($pastas | ForEach-Object { ArquivosSeguros $_ } | Where-Object { $_.Length -gt 100KB } | Sort-Object FullName -Unique)
  $hashes = @(); $parou = $false
  foreach($g in @($arqs | Group-Object Length | Where-Object Count -gt 1)){
    if(Lite-DevoParar){ $parou = $true; break }
    foreach($a in $g.Group){ try{ $hashes += [pscustomobject]@{ H=(Get-FileHash -LiteralPath $a.FullName -Algorithm MD5 -ErrorAction Stop).Hash; A=$a } }catch{} }
  }
  if($parou){ return 'Parado a seu pedido. Nada foi apagado.' }
  $grupos = @($hashes | Group-Object H | Where-Object Count -gt 1 | Sort-Object { $_.Group[0].A.Length * ($_.Count-1) } -Descending | Select-Object -First 60)
  if(-not $grupos){ return 'Nenhum arquivo duplicado encontrado. Tudo certo.' }
  $copias = @(); foreach($g in $grupos){ $ord = @($g.Group | Sort-Object { $_.A.CreationTime }); $orig = $ord[0].A; foreach($c in ($ord | Select-Object -Skip 1)){ $copias += [pscustomobject]@{ A=$c.A; O=$orig } } }
  $base = $env:USERPROFILE
  if((Modo) -ne 'fazer'){
    $it = $copias | ForEach-Object { $rel = $_.A.FullName.Replace($base,'').TrimStart('\'); Item $_.A.FullName ($rel) ((Tamanho $_.A.Length) + ' · igual a ' + $_.O.Name) $true }
    $b = ($copias | ForEach-Object { $_.A.Length } | Measure-Object -Sum).Sum
    return Previa 'Arquivos duplicados' @((Linha 'Arquivos com cópia' $grupos.Count),(Linha 'Cópias que podem sair' $copias.Count),(Linha 'Espaço que libera' (Tamanho $b))) $it 'Já deixei marcadas só as cópias: o arquivo mais antigo de cada grupo fica. Desmarque o que quiser manter. Vai para a Lixeira (dá para recuperar).' 'Mandar para a Lixeira'
  }
  $sel = Escolhidos; $n = 0; $b = 0
  foreach($c in $copias){ if(Lite-DevoParar){ break }; if($sel -contains $c.A.FullName -and (Test-Path -LiteralPath $c.O.FullName)){ try{ $t=$c.A.Length; ParaLixeira $c.A.FullName; $n++; $b+=$t }catch{} } }
  "{0} foram para a Lixeira ({1} liberados quando a Lixeira for esvaziada). O original de cada um ficou." -f (Plural $n 'cópia' 'cópias'),(Tamanho $b)
}
function Acao-lento {
  $p = @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object -Unique)
  if(-not $p){ return 'Nenhum programa extra abre junto com o Windows.' }
  "{0} programas abrem junto com o Windows:`n{1}`nPara desligar: Gerenciador de Tarefas > Inicializar." -f $p.Count,($p -join "`n")
}

# ---------- Versão 0.5: botões de ver (não mudam nada) ----------
# Onde está meu espaço: tamanho de cada pasta do usuário
function Acao-espaco {
  $inicio = Get-Date; $l = @()
  foreach($p in PastasDoUsuario){
    if(Lite-DevoParar){ return 'Parado a seu pedido.' }
    $b = 0; foreach($a in (ArquivosSeguros $p)){ $b += $a.Length; if(((Get-Date)-$inicio).TotalSeconds -gt 150){ break } }
    $l += [pscustomobject]@{ Nome = NomeEmPt (Split-Path $p -Leaf); B = $b }
  }
  $d = Get-PSDrive C
  $txt = @("Disco: {0} livres de {1}" -f (Tamanho $d.Free),(Tamanho ($d.Used+$d.Free)), '')
  $txt += $l | Sort-Object B -Descending | ForEach-Object { "{0}: {1}" -f $_.Nome,(Tamanho $_.B) }
  ($txt + '', 'Nada foi apagado.') -join "`n"
}
# Arquivos grandes: os 20 maiores das pastas do usuário
function Acao-grandes {
  $todos = foreach($p in PastasDoUsuario){ if(Lite-DevoParar){ break }; ArquivosSeguros $p | Where-Object { $_.Length -gt 50MB } }
  if(-not $todos){ return 'Nenhum arquivo maior que 50 MB nas suas pastas. Nada foi apagado.' }
  $top = $todos | Sort-Object Length -Descending | Select-Object -First 20
  $l = $top | ForEach-Object { "{0} · {1}" -f (Tamanho $_.Length),($_.FullName.Replace($env:USERPROFILE,'~')) }
  (@('Os maiores arquivos:') + $l + @('','Nada foi apagado.')) -join "`n"
}
# O que está pesando agora: programas que mais usam memória
function Acao-pesado {
  $os = Get-CimInstance Win32_OperatingSystem
  $uso = [math]::Round(100 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize * 100))
  $g = Get-Process -ErrorAction SilentlyContinue | Group-Object ProcessName | ForEach-Object { [pscustomobject]@{ N=$_.Name; B=($_.Group | Measure-Object WorkingSet64 -Sum).Sum } } | Sort-Object B -Descending | Select-Object -First 8
  $l = $g | ForEach-Object { "{0}: {1}" -f $_.N,(Tamanho $_.B) }
  (@("Memória em uso: $uso%",'Os que mais usam agora:') + $l + @('','Nada foi fechado.')) -join "`n"
}
# Teste de internet: baixa 25 MB de um servidor de teste e mede
function Acao-internet {
  try{
    $ms = @(1..3 | ForEach-Object { $t=[Diagnostics.Stopwatch]::StartNew(); try{ $null = Invoke-WebRequest 'https://speed.cloudflare.com/__down?bytes=1000' -UseBasicParsing -TimeoutSec 10 }catch{}; $t.ElapsedMilliseconds })
    $wc = New-Object Net.WebClient; $t = [Diagnostics.Stopwatch]::StartNew()
    $dados = $wc.DownloadData('https://speed.cloudflare.com/__down?bytes=25000000'); $t.Stop()
    $mbps = [math]::Round(($dados.Length * 8 / 1e6) / $t.Elapsed.TotalSeconds, 1)
    $resp = ($ms | Measure-Object -Minimum).Minimum
    $nota = if($mbps -ge 100){'ótima'}elseif($mbps -ge 30){'boa'}elseif($mbps -ge 10){'regular'}else{'fraca'}
    "Velocidade de download: $mbps Mbps ($nota)`nTempo de resposta: $resp ms`nNenhuma configuração foi mudada."
  }catch{ 'Não consegui medir agora. Confira se o PC está com internet e tente de novo.' }
}
# Atualizações do Windows: só confere (não instala)
function Acao-atualizacoes {
  try{
    $j = Start-Job { $s = New-Object -ComObject Microsoft.Update.Session; $r = $s.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0 and Type=''Software'''); @($r.Updates | ForEach-Object { $_.Title }) }
    $ini = Get-Date
    while($j.State -eq 'Running'){ if((Lite-DevoParar) -or ((Get-Date)-$ini).TotalSeconds -gt 300){ Stop-Job $j; Remove-Job $j -Force; return 'Parei a conferência (demorou demais ou você pediu). Nada foi instalado.' }; Start-Sleep 2 }
    $t = @(Receive-Job $j); Remove-Job $j -Force
    if($t.Count -eq 0){ return 'O Windows está em dia. Nenhuma atualização pendente.' }
    (@(((Plural $t.Count 'atualização esperando' 'atualizações esperando') + ':')) + ($t | Select-Object -First 6) + @('','Para instalar: Configurações > Windows Update. Nada foi instalado.')) -join "`n"
  }catch{ 'Não consegui conferir as atualizações agora.' }
}
# Verificar vírus: verificação rápida do antivírus do próprio Windows
function Acao-virus {
  try{
    $ini = Get-Date
    $j = Start-Job { Start-MpScan -ScanType QuickScan -ErrorAction Stop }
    while($j.State -eq 'Running'){ if(Lite-DevoParar){ Stop-Job $j; Remove-Job $j -Force; return 'Verificação parada a seu pedido.' }; Start-Sleep 3 }
    $erro = $j.ChildJobs[0].Error; Remove-Job $j -Force
    if($erro.Count -gt 0){
      $mp = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
      if(-not (Test-Path $mp)){ return 'Não consegui usar o antivírus do Windows neste PC (pode ser outro antivírus instalado).' }
      $pr = Start-Process $mp -ArgumentList '-Scan','-ScanType','1' -PassThru -WindowStyle Hidden
      while(-not $pr.HasExited){ if(Lite-DevoParar){ try{ $pr.Kill() }catch{}; return 'Verificação parada a seu pedido.' }; Start-Sleep 3 }
      if($pr.ExitCode -ne 0 -and $pr.ExitCode -ne 2){ return 'O antivírus do Windows não deixou começar a verificação por aqui. Abra "Segurança do Windows" no PC e toque em Verificação rápida.' }
      $min = [math]::Max(1,[math]::Round(((Get-Date)-$ini).TotalMinutes))
      if($pr.ExitCode -eq 2){ return "Atenção: o antivírus encontrou ameaça e já está cuidando (verificação de $min min). Abra 'Segurança do Windows' no PC para ver." }
      return "Verificação rápida concluída em $min min. Nenhuma ameaça encontrada."
    }
    $ach = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -ge $ini })
    $min = [math]::Max(1,[math]::Round(((Get-Date)-$ini).TotalMinutes))
    if($ach.Count -eq 0){ "Verificação rápida concluída em $min min. Nenhuma ameaça encontrada." }
    else{ "Atenção: " + (Plural $ach.Count 'ameaça encontrada' 'ameaças encontradas') + ". O antivírus do Windows já está cuidando. Abra 'Segurança do Windows' no PC para ver." }
  }catch{ 'Não consegui iniciar a verificação agora.' }
}

# ---------- Versão 0.5: pasta escolhida no celular + prévia antes de agir ----------
$Meses = 'Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho','Agosto','Setembro','Outubro','Novembro','Dezembro'
function Plural($n,$um,$varios){ if($n -eq 1){"1 $um"}else{"$n $varios"} }
function TipoDe($a){ foreach($t in $Tipos.Keys){ if($Tipos[$t] -contains $a.Extension.ToLower()){ return $t } }; 'Outros' }
# Pasta do Google Drive para computador (G:\Meu Drive ou parecida). Nunca unidade de rede.
function PastaDrive {
  foreach($u in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)){
    if($u.DisplayRoot -like '\\*'){ continue }
    foreach($n in 'Meu Drive','My Drive'){ $m = Join-Path $u.Root $n; if(Test-Path -LiteralPath $m){ return $m } }
  }
  # modo espelho do Google Drive: a pasta fica dentro do usuário (C:\Users\nome\Meu Drive ou My Drive)
  foreach($n in 'Meu Drive','My Drive','Google Drive'){ $m = Join-Path $env:USERPROFILE $n; if(Test-Path -LiteralPath $m -PathType Container){ return $m } }
  $null
}
function PastasPermitidas { @(@(PastasDoUsuario) + @(PastaDrive)) | Where-Object { $_ } }
# Confere se a pasta pedida pelo celular está dentro das pastas do usuário ou do Drive (nunca sistema, programas ou rede)
function PastaValida($p){
  if(-not $p){ return $null }
  try{ $f = [IO.Path]::GetFullPath([string]$p).TrimEnd('\') }catch{ return $null }
  if($f.StartsWith('\\')){ return $null }
  foreach($r in PastasPermitidas){
    $rf = [IO.Path]::GetFullPath($r).TrimEnd('\')
    if($f -ieq $rf -or $f.StartsWith($rf + '\',[StringComparison]::OrdinalIgnoreCase)){
      if(Test-Path -LiteralPath $f -PathType Container){
        $it = Get-Item -LiteralPath $f -Force
        if(-not ($it.Attributes -band [IO.FileAttributes]::ReparsePoint)){ return $f }
      }
    }
  }
  $null
}
# Lista de pastas que o celular mostra para escolher (pastas principais e as de dentro delas)
function ListaPastas {
  $l = @(); $dr = PastaDrive
  foreach($r in PastasPermitidas){
    $g = if($dr -and $r -eq $dr){'drive'}else{'local'}
    $nr = if($g -eq 'drive'){'Google Drive'}else{ Split-Path $r -Leaf }
    $l += @{ n=$nr; c=$r; g=$g }
    Get-ChildItem -LiteralPath $r -Directory -ErrorAction SilentlyContinue | Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and -not ($_.Attributes -band [IO.FileAttributes]::Hidden) } |
      Sort-Object Name | Select-Object -First 30 | ForEach-Object { $l += @{ n=($nr + ' › ' + $_.Name); c=$_.FullName; g=$g } }
  }
  $l | Select-Object -First 160
}
# Resposta de prévia: o celular mostra a lista e o botão "Pode fazer"
function Previa($titulo,$linhas,$itens,$nota,$ok){
  # a prévia tem limite de tamanho no servidor: se a lista for grande, mostra os primeiros e avisa quantos ficaram de fora
  $its = @($itens); $total = $its.Count; $n = $nota
  do{
    $j = @{ t=$titulo; l=@($linhas); i=@($its); n=$n; b=$ok } | ConvertTo-Json -Compress -Depth 6
    if($j.Length -le 19000){ break }
    $its = @($its | Select-Object -First ([math]::Max(0,[math]::Floor($its.Count * 0.8))))
    $n = "$nota Mostrando os primeiros $($its.Count) de $total. Rode de novo depois para ver o resto."
  }while($its.Count -gt 0)
  'PREVIA ' + $j
}
function Linha($r,$v){ @{ r=$r; v=$v } }
function Item($id,$t,$s,$m){ @{ id=$id; t=$t; s=$s; m=[bool]$m } }
function Modo { if($LiteArgs -and $LiteArgs.modo -eq 'fazer'){ 'fazer' }else{ 'previa' } }
function Escolhidos { if($LiteArgs -and $LiteArgs.itens){ @($LiteArgs.itens | ForEach-Object { [string]$_ }) }else{ @() } }
# Move arquivos e guarda o registro para o botão Desfazer
function MoverComRegistro($pares,$nome){
  $reg = Join-Path $LiteLogs ("arrumar-{0}-{1:yyyyMMdd-HHmmss}.csv" -f ($nome -replace '[^\w-]','_'),(Get-Date))
  $feitos = @()
  foreach($p in $pares){
    if(Lite-DevoParar){ break }
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p.Para)) | Out-Null
    $novo = $p.Para; $i = 1
    while(Test-Path -LiteralPath $novo){ $novo = Join-Path ([IO.Path]::GetDirectoryName($p.Para)) ("{0} ({1}){2}" -f [IO.Path]::GetFileNameWithoutExtension($p.Para),$i,[IO.Path]::GetExtension($p.Para)); $i++ }
    try{ Move-Item -LiteralPath $p.De -Destination $novo -ErrorAction Stop; $feitos += [pscustomobject]@{ De=$p.De; Para=$novo } }catch{}
  }
  if($feitos){ $feitos | Export-Csv -LiteralPath $reg -NoTypeInformation -Encoding UTF8 }
  $feitos.Count
}
function SemPasta { 'Essa pasta não pode ser usada (fora das suas pastas, na rede ou não existe). Nada foi feito.' }

# Arrumar uma pasta escolhida
function Acao-arrumar {
  $pasta = PastaValida $LiteArgs.pasta; if(-not $pasta){ return SemPasta }
  if(PcDeEmpresa){ return $MsgEmpresa }
  $nome = Split-Path $pasta -Leaf
  if((Modo) -eq 'fazer'){ $m = Arrumar $pasta $nome; if($pasta -eq [Environment]::GetFolderPath('Desktop') -and (OrdenarIconesMesa)){ $m += ' Os ícones foram colocados em ordem por tipo.' }; return $m }
  $arqs = @(Get-ChildItem -LiteralPath $pasta -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -notin '.lnk','.url','.ini' })
  $prontos = @($arqs | Where-Object { $_.LastWriteTime -lt (Get-Date).AddMinutes(-10) })
  if(-not $prontos){ return "A pasta $nome já está arrumada. Nada para fazer." }
  $l = @($prontos | Group-Object { TipoDe $_ } | Sort-Object Count -Descending | ForEach-Object { Linha $_.Name (Plural $_.Count 'arquivo' 'arquivos') })
  if($arqs.Count -gt $prontos.Count){ $l += Linha 'Ficam onde estão (chegaram agora)' ($arqs.Count - $prontos.Count) }
  Previa "Arrumar $nome" $l @() 'Os arquivos soltos vão para pastas por tipo. Nada é apagado. Dá para desfazer.' 'Pode fazer'
}
# Abrir arquivos .zip
function Acao-zip {
  $pasta = PastaValida $LiteArgs.pasta; if(-not $pasta){ return SemPasta }
  if(PcDeEmpresa){ return $MsgEmpresa }
  $zips = @(Get-ChildItem -LiteralPath $pasta -File -Filter *.zip -ErrorAction SilentlyContinue)
  if(-not $zips){ return 'Nenhum arquivo .zip nesta pasta.' }
  if((Modo) -ne 'fazer'){
    $it = $zips | ForEach-Object { $ja = Test-Path -LiteralPath (Join-Path $pasta $_.BaseName); Item $_.Name ($_.Name + $(if($ja){' (já aberto)'}else{''})) (Tamanho $_.Length) (-not $ja) }
    return Previa 'Abrir arquivos .zip' @((Linha 'Arquivos .zip' $zips.Count)) $it 'Cada .zip vira uma pasta com o mesmo nome. O .zip original fica. Arquivos .rar não são abertos.' 'Abrir os marcados'
  }
  $sel = Escolhidos; $n = 0; $falhou = 0
  foreach($z in $zips){
    if(Lite-DevoParar){ break }
    if($sel -notcontains $z.Name){ continue }
    $dest = Join-Path $pasta $z.BaseName; if(Test-Path -LiteralPath $dest){ continue }
    try{ Expand-Archive -LiteralPath $z.FullName -DestinationPath $dest -ErrorAction Stop; $n++ }catch{ $falhou++ }
  }
  $msg = (Plural $n 'arquivo .zip aberto' 'arquivos .zip abertos') + '. Os originais ficaram.'
  if($falhou){ $msg += " $falhou não abriram (com senha ou danificados)." }
  $msg
}
# Fotos por ano e mês
function Acao-fotos {
  $pasta = PastaValida $LiteArgs.pasta; if(-not $pasta){ return SemPasta }
  if(PcDeEmpresa){ return $MsgEmpresa }
  $fotos = @(Get-ChildItem -LiteralPath $pasta -File -ErrorAction SilentlyContinue | Where-Object { $Tipos['Fotos'] -contains $_.Extension.ToLower() -or $Tipos['Vídeos'] -contains $_.Extension.ToLower() })
  if(-not $fotos){ return 'Nenhuma foto ou vídeo solto nesta pasta.' }
  $alvo = Join-Path $pasta 'Fotos por data'
  $pares = $fotos | ForEach-Object { $d = $_.LastWriteTime; @{ De=$_.FullName; Para=(Join-Path $alvo ("{0}\{1:00} - {2}\{3}" -f $d.Year,$d.Month,$Meses[$d.Month-1],$_.Name)); G=("{0} {1}" -f $Meses[$d.Month-1],$d.Year) } }
  if((Modo) -ne 'fazer'){
    $l = @($pares | Group-Object { $_.G } | Select-Object -First 12 | ForEach-Object { Linha $_.Name (Plural $_.Count 'arquivo' 'arquivos') })
    return Previa 'Fotos por ano e mês' $l @() 'As fotos e vídeos vão para a pasta "Fotos por data", separados por ano e mês. Nada é apagado. Dá para desfazer.' 'Pode fazer'
  }
  $n = MoverComRegistro $pares ('fotos-' + (Split-Path $pasta -Leaf))
  (Plural $n 'arquivo organizado' 'arquivos organizados') + ' em "Fotos por data". Dá para desfazer.'
}
# Guardar arquivos antigos (sem mudança há mais de 1 ano)
function Acao-antigos {
  $pasta = PastaValida $LiteArgs.pasta; if(-not $pasta){ return SemPasta }
  if(PcDeEmpresa){ return $MsgEmpresa }
  $velhos = @(Get-ChildItem -LiteralPath $pasta -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddYears(-1) -and $_.Extension -notin '.lnk','.url','.ini' })
  if(-not $velhos){ return 'Nenhum arquivo com mais de 1 ano sem mudança nesta pasta.' }
  if((Modo) -ne 'fazer'){
    $b = ($velhos | Measure-Object Length -Sum).Sum
    return Previa 'Guardar arquivos antigos' @((Linha 'Arquivos com mais de 1 ano' $velhos.Count),(Linha 'Tamanho' (Tamanho $b))) @() 'Eles vão para a pasta "Arquivos antigos" dentro desta mesma pasta. Nada é apagado. Dá para desfazer.' 'Pode fazer'
  }
  $alvo = Join-Path $pasta 'Arquivos antigos'
  $n = MoverComRegistro ($velhos | ForEach-Object { @{ De=$_.FullName; Para=(Join-Path $alvo $_.Name) } }) ('antigos-' + (Split-Path $pasta -Leaf))
  (Plural $n 'arquivo guardado' 'arquivos guardados') + ' em "Arquivos antigos". Dá para desfazer.'
}
# Instaladores esquecidos nos Downloads (mais de 30 dias)
function Acao-instaladores {
  if(PcDeEmpresa){ return $MsgEmpresa }
  $pasta = PastaDownloads
  $ins = @(ArquivosSeguros $pasta | Where-Object { $_.Extension -in '.exe','.msi' -and $_.LastWriteTime -lt (Get-Date).AddDays(-30) } | Sort-Object Length -Descending | Select-Object -First 60)
  if(-not $ins){ return 'Nenhum instalador esquecido nos Downloads.' }
  if((Modo) -ne 'fazer'){
    $it = $ins | ForEach-Object { Item $_.FullName.Substring($pasta.Length).TrimStart('\') $_.Name (Tamanho $_.Length) $true }
    return Previa 'Instaladores esquecidos' @((Linha 'Encontrados' $ins.Count),(Linha 'Espaço' (Tamanho (($ins | Measure-Object Length -Sum).Sum)))) $it 'Os marcados vão para a Lixeira (dá para restaurar). São só instaladores: os programas instalados continuam funcionando.' 'Mandar para a Lixeira'
  }
  $sel = Escolhidos; $n = 0; $b = 0
  foreach($a in $ins){ if(Lite-DevoParar){ break }; $id = $a.FullName.Substring($pasta.Length).TrimStart('\'); if($sel -contains $id){ try{ $t=$a.Length; ParaLixeira $a.FullName; $n++; $b+=$t }catch{} } }
  "{0} para a Lixeira ({1}). Dá para restaurar por lá." -f (Plural $n 'instalador' 'instaladores'),(Tamanho $b)
}
# Limpeza do Windows (0.5): só as categorias seguras da Limpeza de Disco oficial
$CategoriasSeguras = 'Temporary Internet Files','Thumbnail Cache','Windows Error Reporting Files','Delivery Optimization Files','Update Cleanup','Temporary Setup Files','Old ChkDsk Files','D3D Shader Cache','Setup Log Files','System error memory dump files','System error minidump files'
# Linha da prévia do Limpar: quanto de temporário antigo vai para a Lixeira
function LinhaTemp { if(-not (TempValido)){ return Linha 'Temporários' 'pasta fora do padrão: não mexe' }; $t = @(TempAntigos); Linha 'Temporários com mais de 2 dias (vão para a Lixeira)' ((Plural $t.Count 'arquivo' 'arquivos') + ' · ' + (Tamanho (($t | Measure-Object Length -Sum).Sum))) }
function SouAdmin { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
# Sem permissão de administrador: limpa só caches do próprio usuário que o Windows recria sozinho
$CachesUsuario = @('Microsoft\Windows\INetCache','Microsoft\Windows\WER\ReportArchive','Microsoft\Windows\WER\ReportQueue','CrashDumps','D3DSCache')
function LimparCachesUsuario {
  $n=0; $b=[int64]0; $ini = Get-Date
  foreach($c in $CachesUsuario){
    $p = Join-Path $env:LOCALAPPDATA $c; if(-not (Test-Path -LiteralPath $p)){ continue }
    foreach($a in @(ArquivosSeguros $p | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-2) })){
      if((Lite-DevoParar) -or ((Get-Date)-$ini).TotalSeconds -gt 120){ break }
      try{ $t=$a.Length; Remove-Item -LiteralPath $a.FullName -Force -ErrorAction Stop; $n++; $b+=$t }catch{}
    }
  }
  $tp = LimparTemp
  if($tp.parou){ return "Parado a seu pedido. Já foram liberados {0}." -f (Tamanho $b) }
  "Limpeza feita: {0} liberados ({1} de cache da internet do Windows e relatórios de erro; {2})." -f (Tamanho $b),(Plural $n 'arquivo' 'arquivos'),(ResumoTemp $tp)
}
function Acao-limpar {
  if(PcDeEmpresa){ return $MsgEmpresa }
  if(-not (SouAdmin)){
    if((Modo) -ne 'fazer'){ $d = Get-PSDrive C; return Previa 'Limpeza do Windows' @((Linha 'Disco livre agora' (Tamanho $d.Free)),(Linha 'O que limpa' 'cache da internet do Windows e relatórios de erro com mais de 2 dias'),(LinhaTemp)) @() 'São arquivos que o Windows cria de novo sozinho. Os temporários vão para a Lixeira (dá para restaurar) e os que estão em uso ficam. Não mexe em documentos, fotos, programas, rede nem em sistemas da empresa.' 'Pode limpar' }
    return LimparCachesUsuario
  }
  $base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
  $cats = @(Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $CategoriasSeguras -contains $_.PSChildName })
  if((Modo) -ne 'fazer'){
    $d = Get-PSDrive C
    return Previa 'Limpeza do Windows' @((Linha 'Disco livre agora' (Tamanho $d.Free)),(Linha 'O que limpa' 'miniaturas, relatórios de erro, arquivos de atualização velhos, cache da internet do Windows'),(LinhaTemp)) @() 'Usa a Limpeza de Disco do próprio Windows. Os temporários vão para a Lixeira (dá para restaurar) e os que estão em uso ficam. Não mexe em documentos, fotos, programas, rede nem em sistemas da empresa.' 'Pode limpar'
  }
  if(-not $cats){ $tp = LimparTemp; return "A Limpeza de Disco do Windows não está disponível neste PC ({0})." -f (ResumoTemp $tp) }
  try{
    foreach($c in $cats){ New-ItemProperty -Path $c.PSPath -Name 'StateFlags0077' -Value 2 -PropertyType DWord -Force | Out-Null }
    $antes = (Get-PSDrive C).Free; $ini = Get-Date
    $pr = Start-Process cleanmgr.exe -ArgumentList '/sagerun:77' -PassThru -WindowStyle Hidden
    while(-not $pr.HasExited){ if((Lite-DevoParar) -or ((Get-Date)-$ini).TotalMinutes -gt 20){ try{ $pr.Kill() }catch{}; break }; Start-Sleep 3 }
    foreach($c in $cats){ Remove-ItemProperty -Path $c.PSPath -Name 'StateFlags0077' -ErrorAction SilentlyContinue }
    $lib = [math]::Max(0, (Get-PSDrive C).Free - $antes)
    if(Lite-DevoParar){ return "Parado a seu pedido. Já foram liberados {0}." -f (Tamanho $lib) }
    $tp = LimparTemp
    "Limpeza do Windows feita: {0} liberados ({1})." -f (Tamanho $lib),(ResumoTemp $tp)
  }catch{ 'Não consegui rodar a Limpeza do Windows (precisa da permissão de administrador dada na instalação).' }
}
# O que abre com o Windows: desligar ou religar os escolhidos (com backup para voltar)
$BackupInicio = 'HKCU:\Software\AI-Node-Lite\Desligados'
$PastaInicioOff = Join-Path $LiteBase 'inicio-desligados'
function ItensInicio {
  $l = @()
  $adm = SouAdmin
  foreach($h in @(@{K='HKCU';P='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'},@{K='HKLM';P='HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'})){
    if($h.K -eq 'HKLM' -and -not $adm){ continue }   # os do PC todo precisam de administrador
    $v = Get-ItemProperty -Path $h.P -ErrorAction SilentlyContinue
    if($v){ $v.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { $l += @{ id=('reg|' + $h.K + '|' + $_.Name); t=$_.Name; tipo='ligado' } } }
  }
  foreach($p in @([Environment]::GetFolderPath('Startup')) + $(if($adm){@([Environment]::GetFolderPath('CommonStartup'))}else{@()})){
    Get-ChildItem -LiteralPath $p -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' } | ForEach-Object { $l += @{ id=('lnk|' + $_.FullName); t=$_.BaseName; tipo='ligado' } }
  }
  $b = Get-ItemProperty -Path $BackupInicio -ErrorAction SilentlyContinue
  if($b){ $b.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { $l += @{ id=('off|' + $_.Name); t=($_.Name -split '\|',2)[1]; tipo='desligado' } } }
  Get-ChildItem -LiteralPath $PastaInicioOff -File -ErrorAction SilentlyContinue | ForEach-Object { $l += @{ id=('offlnk|' + $_.Name); t=$_.BaseName; tipo='desligado' } }
  $l
}
function Acao-inicio {
  $todos = @(ItensInicio)
  if((Modo) -ne 'fazer'){
    if(-not $todos){ return 'Nenhum programa extra abre junto com o Windows.' }
    $it = $todos | ForEach-Object { if($_.tipo -eq 'ligado'){ Item $_.id ('Desligar: ' + $_.t) 'abre com o Windows' $false }else{ Item $_.id ('Religar: ' + $_.t) 'desligado pelo AI Node Lite' $false } }
    return Previa 'O que abre com o Windows' @((Linha 'Abrem com o Windows' (@($todos | Where-Object { $_.tipo -eq 'ligado' }).Count))) $it 'Marque o que quer desligar (ou religar). O programa continua instalado e você pode abrir quando quiser. Na dúvida, não desligue antivírus nem programas de trabalho.' 'Aplicar'
  }
  $sel = Escolhidos; $n = 0
  New-Item -Path $BackupInicio -Force -ErrorAction SilentlyContinue | Out-Null; New-Item -ItemType Directory -Force -Path $PastaInicioOff | Out-Null
  foreach($id in $sel){
    $p = $id -split '\|',3
    try{
      switch($p[0]){
        'reg'    { $chave = if($p[1] -eq 'HKLM'){'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'}else{'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'}
                   $val = (Get-ItemProperty -Path $chave -Name $p[2] -ErrorAction Stop).($p[2])
                   New-ItemProperty -Path $BackupInicio -Name ($p[1] + '|' + $p[2]) -Value $val -PropertyType String -Force | Out-Null
                   Remove-ItemProperty -Path $chave -Name $p[2] -ErrorAction Stop; $n++ }
        'lnk'    { $f = $id.Substring(4); $ok = $false
                   foreach($r in @([Environment]::GetFolderPath('Startup'),[Environment]::GetFolderPath('CommonStartup'))){ if($f.StartsWith($r + '\',[StringComparison]::OrdinalIgnoreCase)){ $ok = $true } }
                   if($ok){ Move-Item -LiteralPath $f -Destination (Join-Path $PastaInicioOff ((Split-Path $f -Leaf))) -Force -ErrorAction Stop; $n++ } }
        'off'    { $nome = $id.Substring(4); $q = $nome -split '\|',2
                   $chave = if($q[0] -eq 'HKLM'){'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'}else{'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'}
                   $val = (Get-ItemProperty -Path $BackupInicio -Name $nome -ErrorAction Stop).$nome
                   New-ItemProperty -Path $chave -Name $q[1] -Value $val -PropertyType String -Force | Out-Null
                   Remove-ItemProperty -Path $BackupInicio -Name $nome -ErrorAction SilentlyContinue; $n++ }
        'offlnk' { $nome = $id.Substring(7)   # só aceita um nome de arquivo simples que exista na pasta dos desligados (nada de \ / .. :)
                   $simples = $nome -and $nome -notmatch '[\\/:]' -and -not $nome.Contains('..') -and $nome -eq [IO.Path]::GetFileName($nome)
                   $f = if($simples){ Join-Path $PastaInicioOff $nome }else{ $null }
                   if($f -and -not ([IO.Path]::GetFullPath($f)).StartsWith(([IO.Path]::GetFullPath($PastaInicioOff).TrimEnd('\') + '\'),[StringComparison]::OrdinalIgnoreCase)){ $f = $null }
                   if($f -and (Test-Path -LiteralPath $f -PathType Leaf)){ Move-Item -LiteralPath $f -Destination (Join-Path ([Environment]::GetFolderPath('Startup')) $nome) -Force -ErrorAction Stop; $n++ } }
      }
    }catch{}
  }
  (Plural $n 'mudança feita' 'mudanças feitas') + '. Vale a partir do próximo reinício. Para voltar, use este mesmo botão e marque "Religar".'
}
# Reiniciar o PC em 1 minuto (o Windows mostra o aviso na tela)
function Acao-reiniciar { shutdown.exe /r /t 60 /c "O AI Node Lite vai reiniciar este PC em 1 minuto, a pedido do celular. Salve o que estiver aberto." | Out-Null; 'O PC vai reiniciar em 1 minuto. Para cancelar no PC: abra o Executar (Windows + R) e digite shutdown /a' }
# Bloquear a tela agora
function Acao-bloquear { Start-Process rundll32.exe -ArgumentList 'user32.dll,LockWorkStation'; 'Tela do PC bloqueada.' }
# Copiar uma pasta para o Google Drive (cópia; nunca apaga nada)
function Acao-copiardrive {
  $pasta = PastaValida $LiteArgs.pasta; if(-not $pasta){ return SemPasta }
  $dr = PastaDrive; if(-not $dr){ return 'Não achei o Google Drive neste PC. Instale o "Google Drive para computador" e entre na sua conta.' }
  if($pasta.StartsWith($dr,[StringComparison]::OrdinalIgnoreCase)){ return 'Essa pasta já está no Google Drive.' }
  $dest = Join-Path (Join-Path $dr 'AI Node Lite - Copias') (Split-Path $pasta -Leaf)
  if((Modo) -ne 'fazer'){
    $arqs = @(ArquivosSeguros $pasta); $b = ($arqs | Measure-Object Length -Sum).Sum
    return Previa 'Copiar para o Google Drive' @((Linha 'Pasta' (Split-Path $pasta -Leaf)),(Linha 'Arquivos' $arqs.Count),(Linha 'Tamanho' (Tamanho $b)),(Linha 'Vai para' ('Google Drive › AI Node Lite - Copias'))) @() 'É uma cópia: nada é apagado do PC. Precisa ter espaço no seu Google Drive.' 'Copiar'
  }
  $ini = Get-Date
  $pr = Start-Process robocopy.exe -ArgumentList @(('"' + $pasta + '"'),('"' + $dest + '"'),'/E','/XJ','/R:1','/W:1','/NFL','/NDL','/NP','/NJH') -PassThru -WindowStyle Hidden
  while(-not $pr.HasExited){ if((Lite-DevoParar) -or ((Get-Date)-$ini).TotalMinutes -gt 60){ try{ $pr.Kill() }catch{}; return 'Cópia parada. O que já foi copiado ficou no Drive.' }; Start-Sleep 3 }
  if($pr.ExitCode -ge 8){ return 'A cópia teve problemas em alguns arquivos (em uso ou sem espaço no Drive).' }
  'Cópia feita em Google Drive › AI Node Lite - Copias. Nada foi apagado do PC. O Drive envia para a nuvem sozinho.'
}
# Google Drive: arquivos grandes (a pessoa marca o que pode sair; vai para a lixeira do Drive, 30 dias para recuperar)
function Acao-drivegrandes {
  $dr = PastaDrive; if(-not $dr){ return 'Não achei o Google Drive neste PC. Instale o "Google Drive para computador" e entre na sua conta.' }
  $g = @(ArquivosSeguros $dr | Where-Object { $_.Length -gt 20MB } | Sort-Object Length -Descending | Select-Object -First 40)
  if(-not $g){ return 'Nenhum arquivo maior que 20 MB no seu Google Drive.' }
  if((Modo) -ne 'fazer'){
    $it = $g | ForEach-Object { Item $_.FullName.Substring($dr.Length).TrimStart('\') $_.FullName.Substring($dr.Length).TrimStart('\') (Tamanho $_.Length) $false }
    return Previa 'Arquivos grandes do Google Drive' @((Linha 'Encontrados' $g.Count),(Linha 'Somados' (Tamanho (($g | Measure-Object Length -Sum).Sum)))) $it 'Marque só o que pode sair. Vai para a lixeira do Google Drive e fica lá 30 dias (dá para recuperar). Para liberar o espaço de vez, esvazie a lixeira do Drive depois.' 'Excluir os marcados'
  }
  $sel = Escolhidos; $n = 0; $b = 0
  foreach($a in $g){ if(Lite-DevoParar){ break }; $id = $a.FullName.Substring($dr.Length).TrimStart('\'); if($sel -contains $id){ try{ $t=$a.Length; ParaLixeira $a.FullName; $n++; $b+=$t }catch{} } }
  "{0} saíram do Drive ({1}). Ficam 30 dias na lixeira do Google Drive." -f (Plural $n 'arquivo' 'arquivos'),(Tamanho $b)
}
# Google Drive: cópias repetidas (mesmo nome e mesmo tamanho, confirmadas pelo conteúdo). Já vem marcado só o que é cópia; o original fica.
function Acao-driveduplicados {
  $dr = PastaDrive; if(-not $dr){ return 'Não achei o Google Drive neste PC. Instale o "Google Drive para computador" e entre na sua conta.' }
  $arqs = @(ArquivosSeguros $dr | Where-Object { $_.Length -gt 100KB })
  $candidatos = @($arqs | Group-Object { (($_.BaseName -replace '^(Cópia de |Copy of )','') -replace ' \(\d+\)$','').ToLower() + '|' + $_.Extension.ToLower() + '|' + $_.Length } | Where-Object Count -gt 1)
  # nome e tamanho iguais ainda não bastam: só é cópia se o conteúdo for igual (Get-FileHash)
  $grupos = @(); $parou = $false; $ini = Get-Date
  foreach($gr in $candidatos){
    if(Lite-DevoParar){ $parou = $true; break }
    if($grupos.Count -ge 40 -or ((Get-Date)-$ini).TotalMinutes -gt 10){ break }
    $hs = @(foreach($a in $gr.Group){ try{ [pscustomobject]@{ H=(Get-FileHash -LiteralPath $a.FullName -Algorithm SHA256 -ErrorAction Stop).Hash; A=$a } }catch{} })
    foreach($hg in @($hs | Group-Object H | Where-Object Count -gt 1)){ $grupos += ,@($hg.Group | ForEach-Object { $_.A }) }
  }
  if($parou){ return 'Parado a seu pedido. Nada foi apagado.' }
  if(-not $grupos){ return 'Nenhum arquivo repetido no seu Google Drive.' }
  $copias = foreach($gr in $grupos){ $gr | Sort-Object CreationTime | Select-Object -Skip 1 }
  if((Modo) -ne 'fazer'){
    $it = $copias | ForEach-Object { $id = $_.FullName.Substring($dr.Length).TrimStart('\'); Item $id $id (Tamanho $_.Length) $true }
    return Previa 'Arquivos repetidos no Google Drive' @((Linha 'Grupos repetidos' $grupos.Count),(Linha 'Cópias que podem sair' @($copias).Count),(Linha 'Espaço' (Tamanho ((@($copias) | Measure-Object Length -Sum).Sum)))) $it 'Já deixei marcadas só as cópias; o arquivo original de cada grupo fica. Desmarque o que quiser manter. Vai para a lixeira do Google Drive (30 dias para recuperar).' 'Excluir os marcados'
  }
  $sel = Escolhidos; $n = 0; $b = 0
  foreach($a in $copias){ if(Lite-DevoParar){ break }; $id = $a.FullName.Substring($dr.Length).TrimStart('\'); if($sel -contains $id){ try{ $t=$a.Length; ParaLixeira $a.FullName; $n++; $b+=$t }catch{} } }
  "{0} saíram do Drive ({1}). Ficam 30 dias na lixeira do Google Drive." -f (Plural $n 'cópia' 'cópias'),(Tamanho $b)
}

# Deixar o PC em dia: 4 passos seguros, um depois do outro (não mexe em documentos, não instala, não reinicia)
function Acao-emdia {
  $partes = @(); $antigo = $global:LiteArgs
  $passos = @(@{ t='Check-up'; f={ Acao-checkup } }, @{ t='Limpeza segura'; f={ $global:LiteArgs = @{ modo='fazer' }; Acao-limpar } }, @{ t='Atualizações do Windows'; f={ Acao-atualizacoes } }, @{ t='Vírus'; f={ Acao-virus } })
  $n = 0
  foreach($p in $passos){
    if(Lite-DevoParar){ $partes += 'Parado a seu pedido. Os passos seguintes não foram feitos.'; break }
    $n++
    try{ $r = [string](& $p.f) }catch{ $r = 'não deu para fazer agora.' }
    if($r.StartsWith('PREVIA ')){ $r = 'feito.' }; if($r.Length -gt 420){ $r = $r.Substring(0,420) + '...' }   # o resumo cabe no celular
    $partes += "$n) $($p.t): $r"
  }
  $global:LiteArgs = $antigo
  ($partes -join "`n`n")
}

# Atualizar agora (pedido pelo celular): baixa a versão nova, confere a assinatura do Studio e reinicia o AI Node Lite
function Acao-atualizar {
  $global:LiteNovaVersao = $null
  if(Lite-Atualizar){ $global:LiteReiniciar = $true; return "Atualizado para a versão $global:LiteNovaVersao. A assinatura do Studio Evolution Tech foi conferida. Nenhum arquivo seu foi mexido." }
  "Já está na versão mais nova ($LiteVersao). Nada foi mudado."
}
