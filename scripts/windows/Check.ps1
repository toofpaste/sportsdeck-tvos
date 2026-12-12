$ErrorActionPreference='Stop'
Get-ChildItem "$PSScriptRoot\*.ps1" | ForEach-Object {
    $issues=$null
    [System.Management.Automation.Language.Parser]::ParseFile($_.FullName,[ref]$null,[ref]$issues) | Out-Null
    if ($issues.Count) {throw $issues}
}
