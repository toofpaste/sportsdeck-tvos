param([switch]$Web,[switch]$Remote)
$ErrorActionPreference='Stop'
$base = (Resolve-Path "$PSScriptRoot\..\..").Path
$tools = "$base\.tools"
New-Item -ItemType Directory -Force -Path $tools | Out-Null
function Install-DeckTool([string]$Uri,[string]$Name,[string]$Hash) {
    $zip = "$tools\$Name.zip"
    Invoke-WebRequest -Uri $Uri -OutFile $zip -UseBasicParsing
    if ((Get-FileHash -Algorithm SHA256 -Path $zip).Hash -ne $Hash) {throw "Invalid $Name download"}
    Expand-Archive $zip -DestinationPath "$tools\$Name" -Force
}
$uv = "$tools\uv\uv.exe"
if (!(Test-Path $uv)) {
    Install-DeckTool 'https://github.com/astral-sh/uv/releases/download/0.13.9/uv-x86_64-pc-windows-msvc.zip' 'uv' 'edd61f7f5728a56cc62455386661860bdfc7bab65872f39b0c25bdcc1d8e1beb'
}
$extra = @()
if ($Web) {
    if (!(Test-Path "$tools\node\node-v24.22.3-win-x64\node.exe")) {
        Install-DeckTool 'https://nodejs.org/dist/v24.22.3/node-v24.22.3-win-x64.zip' 'node' 'e612af99f626ab415ea225af6bce5c971feb448cb5cae250bb1c3fa50c5f7d9f'
    }
    $extra+=@('--extra','web')
}
if ($Remote) {$extra+=@('--extra','remote')}
Push-Location "$base\services\hub"
try {
    & $uv python install 3.12.14
    if ($LASTEXITCODE) {throw 'Python setup failed'}
    & $uv sync --frozen --no-dev @extra
    if ($LASTEXITCODE) {throw 'Companion setup failed'}
} finally {Pop-Location}
