[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)][ValidateSet('init', 'check', 'dispatch', 'ask', 'collect')][string] $Action,
    [string] $ProjectPath = (Get-Location).Path,
    [string] $ClaudePrompt,
    [string] $CodexPrompt,
    [ValidateSet('review', 'implement')][string] $ClaudeMode = 'review',
    [ValidateSet('review', 'implement')][string] $CodexMode = 'review',
    [string] $ClaudePath,
    [string] $CodexPath,
    [ValidateSet('claude', 'codex')][string] $Agent,
    [string] $Prompt,
    [ValidateSet('review', 'implement')][string] $Mode = 'review',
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
    'ask' {
        if ([string]::IsNullOrWhiteSpace($Agent) -or [string]::IsNullOrWhiteSpace($Prompt)) {
            throw 'ask requires -Agent claude|codex and -Prompt.'
        }
        $answer = Invoke-RelayAsk -ProjectPath $ProjectPath -Agent $Agent -Prompt $Prompt -Mode $Mode
        Write-Output ("`n--- " + $answer.Record.Agent + " reply ---")
        Write-Output $answer.Reply
        if ($answer.Record.Status -ne 'completed') {
            throw "Worker failed. See $($answer.Record.StdErrPath)"
        }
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
