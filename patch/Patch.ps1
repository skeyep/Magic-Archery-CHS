param([string]$Root,[string]$Mode='Install')
$ErrorActionPreference='Stop'
if(!$Root){
 $steam=(Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
 $libraries=@($steam)
 if($steam -and (Test-Path -LiteralPath "$steam/steamapps/libraryfolders.vdf")){
  foreach($line in Get-Content -LiteralPath "$steam/steamapps/libraryfolders.vdf" -Encoding UTF8){
   if($line -match '"path"\s+"([^"]+)"'){$libraries+=$Matches[1].Replace('\\','\')}
  }
 }
 foreach($library in $libraries){
  $candidate="$library/steamapps/common/Magic Archery"
  if(Test-Path -LiteralPath "$candidate/Magic Archery.pck"){$Root=$candidate;break}
 }
 if(!$Root){
  Add-Type -AssemblyName System.Windows.Forms
  $dialog=New-Object Windows.Forms.FolderBrowserDialog
  $dialog.Description='Select the Magic Archery game folder'
  if($dialog.ShowDialog() -ne 'OK'){throw 'Cancelled'}
  $Root=$dialog.SelectedPath
 }
}
$Root=(Resolve-Path -LiteralPath $Root).Path
Write-Host "Magic Archery  $Root"
$target=Join-Path $Root 'Magic Archery.pck'
$backup="$target.original"
$utf=[Text.Encoding]::UTF8
$dir=$PSScriptRoot
function Build-Pack($file){
 $rules=Get-Content -LiteralPath "$dir/scripts.txt" -Encoding UTF8
$gd=(Get-Content -LiteralPath "$dir/zh.gd" -Encoding UTF8 -Raw).Replace("__CHS_FONT__",[Convert]::ToBase64String([IO.File]::ReadAllBytes("$dir/pixel.ttf")))
 $stream=[IO.MemoryStream]::new()
 $data=[IO.File]::ReadAllBytes($file)
 if($data.Length -ne 9914208){throw 'Unsupported game version or modified pack.'}
 $stream.Write($data,0,$data.Length)
 $reader=[IO.BinaryReader]::new($stream)
 $writer=[IO.BinaryWriter]::new($stream)
 $stream.Position=24
 $base=$reader.ReadInt64()
 $stream.Position=96
 $count=$reader.ReadInt32()
 $changed=0
 for($i=0;$i -lt $count;$i++){
  $name=$utf.GetString($reader.ReadBytes($reader.ReadInt32())).TrimEnd([char]0)
  $pos=$stream.Position
  $off=$reader.ReadInt64()+$base
  $size=$reader.ReadInt64()
  $stream.Position=$pos+36
  if(!$name.EndsWith('.gd') -or $name.StartsWith('res://addons/')){continue}
  $old=$utf.GetString($data,$off,$size)
  $new=$old
  foreach($rule in $rules){
   $pair=$rule.Split('|')
   $new=$new.Replace($pair[0],$pair[1])
  }
  if($name -eq 'res://1/Main.gd'){$new+="`n"+$gd}
  if($old -ceq $new){continue}
  $changed++
  $bytes=$utf.GetBytes($new)
  $stream.Position=$pos
  $writer.Write([long]($stream.Length-$base))
  $writer.Write([long]$bytes.Length)
  $writer.Write([Security.Cryptography.MD5]::Create().ComputeHash($bytes))
  $stream.Position=$stream.Length
  $writer.Write($bytes)
  while($stream.Position%16){$writer.Write([byte]0)}
  $stream.Position=$pos+36
 }
 if($changed -lt 10){throw 'Missing game scripts.'}
 return ,$stream.ToArray()
}

function Fingerprint($path){(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
$original='E9AE551BB1B0B9A60BD0204F07DF84A0677635143D0EE54A31A7153CBDDF137F'
$record="$target.chs"
$current=Fingerprint $target
if($current -ne $original){
 if(!(Test-Path -LiteralPath $record) -or $current -notin (Get-Content -LiteralPath $record)){
  throw 'Unsupported game version or other mod. Files left unchanged.'
 }
 if((Fingerprint $backup) -ne $original){throw 'Original backup damaged.'}
}
if($Mode -eq 'Check'){
 if($current -eq $original){Write-Host 'Original game'}else{Write-Host 'Chinese patch installed. Backup OK.'}
 return
}
$exe=[IO.Path]::GetFullPath((Join-Path $Root 'Magic Archery.exe'))
if(Get-Process -Name 'Magic Archery' -ErrorAction SilentlyContinue | Where-Object { !$_.Path -or $_.Path -eq $exe }){throw 'Exit Magic Archery first.'}
$temp="$target.$([guid]::NewGuid()).tmp"
try{
 if($Mode -eq 'Restore'){
  if($current -eq $original){Write-Host 'Already original.';return}
  [IO.File]::Copy($backup,$temp)
  $expected=$original
 }else{
  if(!(Test-Path -LiteralPath $backup)){[IO.File]::Copy($target,$backup)}
  if((Fingerprint $backup) -ne $original){throw 'Unexpected backup. No changes made.'}
  [IO.File]::WriteAllBytes($temp,(Build-Pack $backup))
  $expected=Fingerprint $temp
  if($current -eq $expected){Write-Host 'Already installed.';return}
  if($current -eq $original -and (Test-Path -LiteralPath $record) -and (Get-Content -LiteralPath $record -Raw).Trim() -notmatch '^[0-9A-F]{64}(\r?\n[0-9A-F]{64})?$'){throw 'Conflicting patch record.'}
 }
 if((Fingerprint $target) -ne $current){throw 'Game files changed.'}
 if($Mode -ne 'Restore'){
  $pending=$expected
  if($current -ne $original){$pending=$current+"`n"+$expected}
  [IO.File]::WriteAllText("$temp.record",$pending)
  if(Test-Path -LiteralPath $record){[IO.File]::Replace("$temp.record",$record,"$temp.old");[IO.File]::Delete("$temp.old")}
  else{[IO.File]::Move("$temp.record",$record)}
 }
 [IO.File]::Replace($temp,$target,"$temp.prev")
 if((Fingerprint $target) -ne $expected){throw 'Install verification failed.'}
 [IO.File]::Delete("$temp.prev")
 Write-Host "$Mode OK"
} catch {
 if(Test-Path -LiteralPath "$temp.prev"){[IO.File]::Replace("$temp.prev",$target,$temp)}
 if($current -ne $original){[IO.File]::WriteAllText($record,$current)}
 throw
} finally {
 if(Test-Path -LiteralPath $temp){[IO.File]::Delete($temp)}
}
