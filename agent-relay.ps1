[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)][ValidateSet('init', 'check', 'dispatch', 'ask', 'host', 'workspace', 'collect')][string] $Action,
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
    'host' {
        $claudePath = (Get-Command claude -ErrorAction Stop).Source
        $fullProjectPath = [System.IO.Path]::GetFullPath($ProjectPath)
        $hostPrompt = @"
You are the primary coordinator. Before working, read .agent-relay\MEMORY.md and project .ai documents when present. When you need Codex, run this exact command and integrate its reply yourself:
powershell -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath ask -ProjectPath $fullProjectPath -Agent codex -Prompt "focused task"
Default to review mode. Do not ask the user to manually copy replies between agents.
"@
        Push-Location -LiteralPath $fullProjectPath
        try { & $claudePath $hostPrompt } finally { Pop-Location }
    }
    'workspace' {
        $fullProjectPath = [System.IO.Path]::GetFullPath($ProjectPath)
        Initialize-Relay -ProjectPath $fullProjectPath | Out-Null
        $wtPath = (Get-Command wt.exe -ErrorAction Stop).Source
        $scriptPath = $PSCommandPath
        $arguments = @(
            '--window', 'new',
            'new-tab', '-d', $fullProjectPath, '--title', 'Claude Host', 'powershell.exe', '-NoExit', '-ExecutionPolicy', 'Bypass', '-File', $scriptPath, 'host', '-ProjectPath', $fullProjectPath,
            ';', 'split-pane', '-H', '-d', $fullProjectPath, '--title', 'Codex', 'cmd.exe', '/k', 'codex',
            ';', 'split-pane', '-V', '-d', $fullProjectPath, '--title', 'Relay', 'powershell.exe', '-NoExit', '-Command', 'Get-ChildItem .agent-relay\results -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Format-Table -AutoSize'
        )
        Start-Process -FilePath $wtPath -ArgumentList $arguments | Out-Null
        Write-Output 'Opened Windows Terminal workspace: Claude Host, Codex, and Relay panes.'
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
