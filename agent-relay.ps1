[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)][ValidateSet('init', 'check', 'dispatch', 'collect')][string] $Action,
    [string] $ProjectPath = (Get-Location).Path,
    [string] $ClaudePrompt,
    [string] $CodexPrompt,
    [ValidateSet('review', 'implement')][string] $ClaudeMode = 'review',
    [ValidateSet('review', 'implement')][string] $CodexMode = 'review',
    [string] $ClaudePath,
    [string] $CodexPath,
    [switch] $ResumeClaude,
    [ValidateRange(1, 7200)][int] $TimeoutSeconds = 900
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\Relay.psm1') -Force

switch ($Action) {
    'init' {
        $layout = Initialize-Relay -ProjectPath $ProjectPath
        Write-Output "Initialized relay storage at $($layout.Root)"
    }
    'check' {
        Test-RelayPrerequisites | Format-Table -AutoSize
    }
    'dispatch' {
        if ([string]::IsNullOrWhiteSpace($ClaudePrompt) -or [string]::IsNullOrWhiteSpace($CodexPrompt)) {
            throw 'dispatch requires both -ClaudePrompt and -CodexPrompt.'
        }
        Invoke-RelayDispatch `
            -ProjectPath $ProjectPath `
            -ClaudePrompt $ClaudePrompt `
            -CodexPrompt $CodexPrompt `
            -ClaudeMode $ClaudeMode `
            -CodexMode $CodexMode `
            -ClaudePath $ClaudePath `
            -CodexPath $CodexPath `
            -ResumeClaude:$ResumeClaude `
            -TimeoutSeconds $TimeoutSeconds | Format-Table Id, Agent, Mode, Status, ExitCode -AutoSize
    }
    'collect' {
        $results = Get-RelayResults -ProjectPath $ProjectPath
        if ($results.Count -eq 0) {
            Write-Output 'No relay results found.'
        }
        else {
            $results | Format-Table Id, Agent, Mode, Status, ExitCode, CompletedAtUtc -AutoSize
        }
    }
}
