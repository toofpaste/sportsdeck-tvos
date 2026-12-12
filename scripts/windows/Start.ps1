param([string]$Address='127.0.0.1',[int]$Port=8765)
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot\..\..").Path
$python="$root\services\hub\.venv\Scripts\python.exe"
if (!(Test-Path $python)) { & "$PSScriptRoot\Bootstrap.ps1" }
$env:Path="$root\.tools\node\node-v24.22.3-win-x64;$env:Path"
$store=Join-Path $env:LOCALAPPDATA 'SportsDeck'
New-Item -ItemType Directory -Force -Path $store | Out-Null
$userSid=[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
& icacls $store /inheritance:r /grant:r "*$($userSid):(OI)(CI)F" | Out-Null
if ($LASTEXITCODE) {throw 'Cannot secure SportsDeck storage'}
$proc=Start-Process -NoNewWindow -PassThru -FilePath $python -ArgumentList @('hub.py','--host',$Address,'--port',$Port) -WorkingDirectory "$root\services\hub" 
Set-Content -Path "$root\.tools\hub.pid" -Value $proc.Id
Wait-Process -Id $proc.Id
