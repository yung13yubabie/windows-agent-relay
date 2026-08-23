$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$temporaryRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("windows-agent-relay-smoke-" + [guid]::NewGuid().ToString('N'))
$projectRoot = Join-Path $temporaryRoot 'project'
$fakeAgent = Join-Path $temporaryRoot 'fake-agent.ps1'

try {
    New-Item -ItemType Directory -Path $projectRoot -Force | Out-Null
    @'
param([Parameter(ValueFromRemainingArguments = $true)][string[]] $Arguments)
Write-Output ("fake-agent received " + ($Arguments -join ' '))
'@ | Set-Content -LiteralPath $fakeAgent -Encoding UTF8

    $module = Join-Path $repositoryRoot 'src\Relay.psm1'
    Import-Module $module -Force

    Initialize-Relay -ProjectPath $projectRoot | Out-Null
    if (-not (Test-Path -LiteralPath (Join-Path $projectRoot '.agent-relay\MEMORY.md'))) {
        throw 'Expected relay memory file to be created.'
    }
    $records = Invoke-RelayDispatch `
        -ProjectPath $projectRoot `
        -ClaudePrompt 'Review the login UI copy.' `
        -CodexPrompt 'Review the save-error UI copy.' `
        -ClaudeExecutable $fakeAgent `
        -CodexExecutable $fakeAgent

    if ($records.Count -ne 2) {
        throw "Expected two result records, received $($records.Count)."
    }

    foreach ($record in $records) {
        if ($record.Status -ne 'completed' -or $record.ExitCode -ne 0) {
            throw "Expected completed zero-exit result for $($record.Agent)."
        }
        if (-not (Test-Path -LiteralPath $record.StdOutPath)) {
            throw "Expected stdout log for $($record.Agent)."
        }
    }

    $taskFiles = @(Get-ChildItem -LiteralPath (Join-Path $projectRoot '.agent-relay\tasks') -Filter '*.json')
    if ($taskFiles.Count -ne 2) {
        throw "Expected two task records, received $($taskFiles.Count)."
    }

    $sharedWriteBlocked = $false
    try {
        Invoke-RelayDispatch `
            -ProjectPath $projectRoot `
            -ClaudePrompt 'Attempt a shared write.' `
            -CodexPrompt 'Attempt a shared write.' `
            -ClaudeMode implement `
            -CodexMode implement `
            -ClaudeExecutable $fakeAgent `
            -CodexExecutable $fakeAgent | Out-Null
    }
    catch {
        $sharedWriteBlocked = $_.Exception.Message -like '*Refusing concurrent writes*'
    }
    if (-not $sharedWriteBlocked) {
        throw 'Expected the relay to reject concurrent writes to one directory.'
    }

    $askResult = Invoke-RelayAsk -ProjectPath $projectRoot -Agent codex -Prompt 'Return a short fake review.' -Executable $fakeAgent
    if ($askResult.Record.Status -ne 'completed' -or $askResult.Reply -notlike '*fake-agent received*') {
        throw 'Expected ask mode to return the worker reply to the host.'
    }

    Write-Output 'PASS: smoke test completed with two isolated fake-agent results.'
}
finally {
    Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
}
