$root=(Resolve-Path "$PSScriptRoot\..\..").Path
'Hub version 0.1.0'
"Python installed = $(Test-Path "$root\services\hub\.venv\Scripts\python.exe")"
"Optional Node installed = $(Test-Path "$root\.tools\node\node-v24.22.3-win-x64\node.exe")"
foreach ($tool in 'ffmpeg','ffprobe','docker') {"$tool installed = $([bool](Get-Command $tool -ErrorAction SilentlyContinue))"}
