$root=(Resolve-Path "$PSScriptRoot\..\..").Path
$processId=[int](Get-Content "$root\.tools\hub.pid")
$process=Get-CimInstance Win32_Process -Filter "ProcessId=$processId"
if ($process -and $process.CommandLine -match 'hub\.py' -and $process.CommandLine.Contains($root)) {
    Stop-Process -Id $processId
} else {Write-Host 'SportsDeck is already stopped or this process belongs to another installation.'}
