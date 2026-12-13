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
function Tamanho($b){ if($b -ge 1GB){'{0:N1} GB' -f ($b/1GB)}elseif($b -ge 1MB){'{0:N0} MB' -f ($b/1MB)}else{'{0:N0} KB' -f ($b/1KB)} }
function ParaLixeira($c){ [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($c,'OnlyErrorDialogs','SendToRecycleBin') }
function PastaDownloads { Join-Path $env:USERPROFILE 'Downloads' }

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
  $l += "Ligado há: {0} {1} e {2} {3}" -f $lig.Days,$(if($lig.Days -eq 1){'dia'}else{'dias'}),$lig.Hours,$(if($lig.Hours -eq 1){'hora'}else{'horas'})
  if($lig.Days -ge 7){ $l += "Dica: reinicie o PC, faz bem para a velocidade." }
  $l -join "`n"
}
# Limpar temporários (mais de 2 dias) -> Lixeira
function Acao-limpar {
  $arqs = Get-ChildItem $env:TEMP -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-2) }
  $n=0; $b=0
  foreach($a in $arqs){ try{ $t=$a.Length; ParaLixeira $a.FullName; $n++; $b+=$t }catch{} }
  "$n arquivos temporários foram para a Lixeira ({0}). Arquivos em uso foram pulados." -f (Tamanho $b)
}
# Esvaziar a Lixeira (o app avisa antes que não tem volta)
function Acao-lixeira {
  $itens = (New-Object -ComObject Shell.Application).NameSpace(10).Items()
  $n = $itens.Count; $b = 0; foreach($i in $itens){ $b += [int64]$i.Size }
  Clear-RecycleBin -Force -ErrorAction SilentlyContinue
  "Lixeira esvaziada: {0} itens, {1} liberados." -f $n,(Tamanho $b)
}
function Arrumar($pasta,$nome){
  $arqs = Get-ChildItem -LiteralPath $pasta -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -notin '.lnk','.url','.ini' }
  if(-not $arqs){ if($nome -eq 'Área de Trabalho'){ return 'Área de Trabalho já estava arrumada.' }; return "A pasta $nome já estava arrumada." }
  $reg = Join-Path $LiteLogs ("arrumar-{0}-{1:yyyyMMdd-HHmmss}.csv" -f ($nome -replace '[^\w-]','_'),(Get-Date))
  $lista=@(); $pastas=@{}
  foreach($a in $arqs){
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
function Acao-mesa { Arrumar ([Environment]::GetFolderPath('Desktop')) 'Área de Trabalho' }
function Acao-desfazer {
  $ult = Get-ChildItem $LiteLogs -Filter 'arrumar-*.csv' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if(-not $ult){ return 'Não há arrumação para desfazer.' }
  $n=0; Import-Csv -LiteralPath $ult.FullName | ForEach-Object { if(Test-Path -LiteralPath $_.Para){ try{ Move-Item -LiteralPath $_.Para -Destination $_.De -ErrorAction Stop; $n++ }catch{} } }
  Rename-Item -LiteralPath $ult.FullName -NewName ($ult.Name + '.desfeito')
  if($n -eq 1){'1 arquivo voltou para o lugar de antes.'}else{"$n arquivos voltaram para o lugar de antes."}
}
function Acao-duplicados {
  $pastas = @((PastaDownloads),[Environment]::GetFolderPath('Desktop'),[Environment]::GetFolderPath('MyDocuments'),[Environment]::GetFolderPath('MyPictures'))
  $arqs = $pastas | ForEach-Object { Get-ChildItem $_ -Recurse -File -Force -ErrorAction SilentlyContinue } | Where-Object { $_.Length -gt 100KB }
  $grupos = @($arqs | Group-Object Length | Where-Object Count -gt 1 | ForEach-Object { $_.Group | Get-FileHash -Algorithm MD5 -ErrorAction SilentlyContinue } | Group-Object Hash | Where-Object Count -gt 1)
  if(-not $grupos){ return 'Nenhum arquivo duplicado encontrado.' }
  $sobra = 0; foreach($g in $grupos){ $sobra += (Get-Item -LiteralPath $g.Group[0].Path -ErrorAction SilentlyContinue).Length * ($g.Count-1) }
  $rel = Join-Path ([Environment]::GetFolderPath('Desktop')) ("Duplicados AI Node Lite {0:dd-MM-yyyy}.txt" -f (Get-Date))
  $grupos | ForEach-Object { ''; $_.Group.Path } | Out-File $rel -Encoding UTF8
  "{0} grupos de arquivos iguais ({1} que dá para liberar). A lista ficou na Área de Trabalho. Nada foi apagado." -f $grupos.Count,(Tamanho $sobra)
}
function Acao-lento {
  $p = @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | Sort-Object -Unique)
  if(-not $p){ return 'Nenhum programa extra abre junto com o Windows.' }
  "{0} programas abrem junto com o Windows:`n{1}`nPara desligar: Gerenciador de Tarefas > Inicializar." -f $p.Count,($p -join "`n")
}
