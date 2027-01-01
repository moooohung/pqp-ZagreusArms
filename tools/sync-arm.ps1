param(
    [Parameter(Mandatory)][string[]]$Arm,
    [switch]$Install,
    [string]$Melinoe = 'F:\nabi\zagreus3d\melinoe_style',
    [string]$Own = (Join-Path $Melinoe 'own_art'),
    [string]$Out = 'F:\nabi\zagreus3d\out_styles\pqp-ZagreusArms',
    [string]$Package = 'F:\nabi\zagreus3d\out_styles\package',
    [string]$Ship = 'F:\Games\Hades II\Ship',
    [string]$Gr2Forge = 'F:\nabi\zagreus3d\target-styles\release\gr2forge.exe',
    [string]$Clips = 'F:\nabi\zagreus3d\clips.json',
    [string]$OrigMotions = 'F:\nabi\zagreus3d\motions',
    [string]$SourceGame = 'G:\nabi\zagreusCoop\build\content\Game'
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$flat = Join-Path $Melinoe 'motions'
# pwsh -File passes "a,b" as one string.
foreach ($name in $Arm -split ',') {
    $sub = Join-Path $flat $name.ToLower()
    if (Test-Path $sub) {
        $files = Get-ChildItem $sub -Filter '*.json' -File
        foreach ($f in $files) {
            Copy-Item $f.FullName (Join-Path $flat $f.Name) -Force
        }
        Write-Host "Copied $($files.Count) clips from $sub to $flat"
    } else {
        Write-Host "No subfolder $sub; using existing clips in $flat"
    }
}

# Both folders are generated: a file of an earlier build must not end up in the package.
foreach ($dir in $Out, $Package) {
    if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
}

& $Gr2Forge --ship $Ship all `
    --clips $Clips `
    --motions $OrigMotions `
    --source-game $SourceGame `
    --melinoe $Melinoe `
    --own $Own `
    --out $Out `
    --arms 'Sword,Spear,Shield,Bow,Fist,Gun'
if ($LASTEXITCODE -ne 0) { throw "gr2forge failed with exit code $LASTEXITCODE" }

$plugins = New-Item -ItemType Directory (Join-Path $Package 'plugins')
$data = New-Item -ItemType Directory (Join-Path $Package 'plugins_data')
foreach ($file in 'manifest.json', 'README.md', 'LICENSE') { Copy-Item (Join-Path $repo $file) $Package }
# Follow the imports from main.lua, so that a file added later cannot be left out.
# config.lua is read by Chalk instead.
$lua = [Collections.Generic.List[string]]@('main.lua', 'config.lua')
for ($i = 0; $i -lt $lua.Count; $i++) {
    $src = Join-Path $repo $lua[$i]
    if (-not (Test-Path $src)) { throw "Missing plugin Lua file: $src" }
    Copy-Item $src $plugins
    foreach ($m in [regex]::Matches((Get-Content $src -Raw), '\bimport\s*\(?\s*["'']([^"'']+)["'']')) {
        if (-not $lua.Contains($m.Groups[1].Value)) { $lua.Add($m.Groups[1].Value) }
    }
}
Copy-Item (Join-Path $Out '*') $data -Recurse -Exclude 'textures.json'
Copy-Item (Join-Path $repo 'plugins_data\*') $data -Recurse -Force
if (-not (Test-Path (Join-Path $data 'arms.lua'))) { throw "gr2forge wrote no arms.lua" }
# Hell2Modding would load a .gpk by itself; main.lua registers these.
Get-ChildItem $data -Recurse -File -Filter '*.gpk' | Rename-Item -NewName { "$($_.Name).za" }
Write-Host "Packaged $Package"

if ($Install) {
    if (Get-Process Hades2 -ErrorAction SilentlyContinue) {
        throw 'Hades2.exe is running; refusing to install'
    }
    $dataDst = Join-Path $Ship 'ReturnOfModding\plugins_data\pqp-ZagreusArms'
    $plugDst = Join-Path $Ship 'ReturnOfModding\plugins\pqp-ZagreusArms'
    # The install holds the package and nothing else, so that a run proves it complete.
    if (Test-Path $dataDst) {
        Add-Type -AssemblyName Microsoft.VisualBasic
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dataDst, 'OnlyErrorDialogs', 'SendToRecycleBin')
    }
    New-Item -ItemType Directory $dataDst, $plugDst -Force | Out-Null
    Copy-Item (Join-Path $data '*') $dataDst -Recurse
    Copy-Item (Join-Path $plugins '*') $plugDst -Force
    foreach ($file in 'manifest.json', 'README.md', 'LICENSE') { Copy-Item (Join-Path $Package $file) $plugDst -Force }
    Write-Host "Installed $Package"
}
