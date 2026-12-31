param(
    [string]$AssetRoot = $env:ZAGREUS_ARMS_ASSET_ROOT,
    [string]$HadesIIContent = '',
    [string]$HadesGameFolder = ''
)
$ErrorActionPreference='Stop'
if([string]::IsNullOrWhiteSpace($AssetRoot)){throw 'Specify -AssetRoot or ZAGREUS_ARMS_ASSET_ROOT.'}
if([string]::IsNullOrWhiteSpace($HadesIIContent)){throw 'Specify -HadesIIContent.'}
if(Get-Process Hades2 -ErrorAction SilentlyContinue){throw 'Close Hades II first.'}
$target=(Resolve-Path -LiteralPath $HadesIIContent).Path
$asset=(Resolve-Path -LiteralPath $AssetRoot).Path
$plugins=Split-Path -Parent $PSScriptRoot
function Read-ConfiguredPath([string]$file) {
    if(!(Test-Path -LiteralPath $file -PathType Leaf)){return $null}
    $txt=Get-Content -LiteralPath $file -Raw
    $m=[regex]::Match($txt,'(?m)^\s*hadesGameFolder\s*=\s*["'']([^"'']+)["'']')
    if($m.Success -and $m.Groups[1].Value -ne 'root'){return $m.Groups[1].Value.Replace('\\','\')}
    return $null
}
function Is-Hades([string]$dir){
    if([string]::IsNullOrWhiteSpace($dir)){return $false}
    return (Test-Path -LiteralPath (Join-Path $dir 'Content\Movies\ZagreusIdle_Bink.bik') -PathType Leaf)
}
$candidates=@($HadesGameFolder,(Read-ConfiguredPath (Join-Path $PSScriptRoot 'config.lua')),(Read-ConfiguredPath (Join-Path $plugins 'NikkelM-Zagreus_Journey\config.lua')))
$steam=@()
try {$steam+= (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -Name SteamPath).SteamPath} catch {}
$steam+=@(Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Steam')
foreach($root in @($steam)){
    if(!$root){continue}
    $vdf=Join-Path $root 'steamapps\libraryfolders.vdf'
    if(Test-Path -LiteralPath $vdf){
        $v=Get-Content -LiteralPath $vdf -Raw
        foreach($m in [regex]::Matches($v,'(?m)"path"\s*"([^"]+)"')){$steam+= $m.Groups[1].Value.Replace('\\','\')}
    }
}
foreach($root in $steam){if($root){$candidates+=Join-Path $root 'steamapps\common\Hades'}}
$hades=$null
foreach($candidate in $candidates){if(Is-Hades $candidate){$hades=(Resolve-Path -LiteralPath $candidate).Path;break}}
if(!$hades){throw 'Hades 1 installation not found. Pass -HadesGameFolder.'}
$build=Join-Path $asset 'build'
$linksPath=Join-Path $build 'links.json'
if(!(Test-Path -LiteralPath $linksPath)){throw 'Missing ZagCoop build/links.json.'}
$plan=@()
foreach($res in @('1080p','720p')){
    foreach($pkg in @('Base','Gui','Sword','Spear','Shield','Bow','Fist','Gun','Boons')){
        foreach($ext in @('.pkg','.pkg_manifest')){
            $rel="Packages/$res/ZagCoop_$pkg$ext"
            $src=Join-Path (Join-Path $build 'content') $rel
            if(!(Test-Path -LiteralPath $src -PathType Leaf)){throw "Missing package $rel"}
            $plan+=@{source=$src;dest=Join-Path $target $rel}
        }
    }
}
$links=Get-Content -LiteralPath $linksPath -Raw | ConvertFrom-Json
foreach($pair in $links){
    $rel=$pair[1]
    if($rel -notmatch '^Movies/(1080p|720p)/(Zagreus[^/]+\.(?:bik|bik_atlas))$'){continue}
    $res=$Matches[1];$name=$Matches[2]
    $src=if($res -eq '720p'){Join-Path $hades "Content\Movies\720p\$name"}else{Join-Path $hades "Content\Movies\$name"}
    $plan+=@{source=$src;dest=Join-Path $target $rel}
}
if($plan.Count -le 32){throw 'No local Zagreus Bink mappings found.'}
foreach($f in $plan){
    if(!(Test-Path -LiteralPath $f.source -PathType Leaf)){throw "Missing source $($f.source)"}
    if((Test-Path -LiteralPath $f.dest) -and (Get-FileHash -LiteralPath $f.source).Hash -ne (Get-FileHash -LiteralPath $f.dest).Hash){
        throw "Conflicting existing asset; not overwriting: $($f.dest)"
    }
}
$created=@()
try {
    foreach($f in $plan){
        if(Test-Path -LiteralPath $f.dest){continue}
        $dir=Split-Path -Parent $f.dest
        if(!(Test-Path -LiteralPath $dir)){New-Item -ItemType Directory -Path $dir -Force | Out-Null}
        Copy-Item -LiteralPath $f.source -Destination $f.dest
        $created+=$f.dest
        if((Get-FileHash -LiteralPath $f.source).Hash -ne (Get-FileHash -LiteralPath $f.dest).Hash){throw 'Copy verification failed.'}
    }
} catch {
    foreach($file in $created){Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue}
    throw
}
"Verified $($plan.Count) local assets; copied $($created.Count)."