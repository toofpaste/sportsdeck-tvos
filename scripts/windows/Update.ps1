param([switch]$Web,[switch]$Remote)
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot\..\..").Path
if (Test-Path "$root\.git") {
    git -C $root pull --ff-only origin main
    if ($LASTEXITCODE) {throw 'Source update failed'}
} else {
    $release=Invoke-RestMethod 'https://api.github.com/repos/toofpaste/sportsdeck-tvos/releases?per_page=20'
    $latest=$release | Where-Object { !$_.draft -and ($_.assets.name -match '^SportsDeck-Hub-') } | Select-Object -First 1
    $package=$latest.assets | Where-Object { $_.name -match '^SportsDeck-Hub-[0-9.]+\.zip$' } | Select-Object -First 1
    if (!$package -or !$package.digest) {throw 'No verifiable companion release'}
    $new=Join-Path (Split-Path $root) ('SportsDeck-' + [guid]::NewGuid().ToString('N'))
    Invoke-WebRequest -UseBasicParsing $package.browser_download_url -OutFile "$new.zip"
    if (('sha256:'+(Get-FileHash "$new.zip").Hash) -ne $package.digest) {throw 'Package failed verification'}
    Expand-Archive "$new.zip" -DestinationPath $new
    $root=$new
}
& "$root\scripts\windows\Bootstrap.ps1" -Web:$Web -Remote:$Remote
Write-Host "Start updated version from $root"
