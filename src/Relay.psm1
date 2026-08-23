Set-StrictMode -Version Latest

function Get-RelayLayout {
    param([Parameter(Mandatory = $true)][string] $ProjectPath)

    $fullProjectPath = [System.IO.Path]::GetFullPath($ProjectPath)
    $root = Join-Path $fullProjectPath '.agent-relay'
    return [pscustomobject]@{
        Project = $fullProjectPath
        Root = $root
        Tasks = Join-Path $root 'tasks'
        Results = Join-Path $root 'results'
        Logs = Join-Path $root 'logs'
        Artifacts = Join-Path $root 'artifacts'
        Sessions = Join-Path $root 'sessions'
        Memory = Join-Path $root 'MEMORY.md'
    }
}

function Initialize-Relay {
    param([Parameter(Mandatory = $true)][string] $ProjectPath)

    $layout = Get-RelayLayout -ProjectPath $ProjectPath
    if (-not (Test-Path -LiteralPath $layout.Project -PathType Container)) {
        throw "Project path does not exist: $($layout.Project)"
    }

    foreach ($path in @($layout.Root, $layout.Tasks, $layout.Results, $layout.Logs, $layout.Artifacts, $layout.Sessions)) {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $layout.Memory -PathType Leaf)) {
        @"
# Relay Memory

Keep durable, current project facts here: objective, constraints, active decisions, and open risks.
Do not put credentials, tokens, or transient terminal logs in this file.
Each relay worker must read this file and any project `.ai/` documents before working.
"@ | Set-Content -LiteralPath $layout.Memory -Encoding UTF8
    }
    return $layout
}

function Get-RelayExecutable {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('claude', 'codex')][string] $Agent,
        [string] $Override
    )

    if ($Override) {
        if (-not (Test-Path -LiteralPath $Override -PathType Leaf)) {
            throw "Configured $Agent executable does not exist: $Override"
        }
        return (Resolve-Path -LiteralPath $Override).Path
    }

    $command = Get-Command $Agent -ErrorAction SilentlyContinue
    if ($null -eq $command) {
        throw "Required CLI '$Agent' was not found on PATH."
    }
    return $command.Source
}

function Test-RelayPrerequisites {
    param(
        [string] $ClaudeExecutable,
        [string] $CodexExecutable
    )

    $results = @()
    foreach ($entry in @(
        [pscustomobject]@{ Agent = 'claude'; Override = $ClaudeExecutable },
        [pscustomobject]@{ Agent = 'codex'; Override = $CodexExecutable }
    )) {
        try {
            $path = Get-RelayExecutable -Agent $entry.Agent -Override $entry.Override
            $results += [pscustomobject]@{ Agent = $entry.Agent; Available = $true; Path = $path; Detail = 'Found' }
        }
        catch {
            $results += [pscustomobject]@{ Agent = $entry.Agent; Available = $false; Path = $null; Detail = $_.Exception.Message }
        }
    }
    return $results
}

function New-RelayTask {
    param(
        [Parameter(Mandatory = $true)]$Layout,
        [Parameter(Mandatory = $true)][ValidateSet('claude', 'codex')][string] $Agent,
        [Parameter(Mandatory = $true)][ValidateSet('review', 'implement')][string] $Mode,
        [Parameter(Mandatory = $true)][string] $Prompt,
        [Parameter(Mandatory = $true)][string] $WorkingDirectory
    )

    $id = ('{0}-{1}-{2}' -f (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssfffZ'), $Agent, [guid]::NewGuid().ToString('N').Substring(0, 8))
    $task = [ordered]@{
        Id = $id
        Agent = $Agent
        Mode = $Mode
        Prompt = $Prompt
        WorkingDirectory = [System.IO.Path]::GetFullPath($WorkingDirectory)
        CreatedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
        Status = 'queued'
    }
    $taskPath = Join-Path $Layout.Tasks ($id + '.json')
    $task | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $taskPath -Encoding UTF8
    return [pscustomobject]@{ Task = [pscustomobject]$task; TaskPath = $taskPath }
}

function New-RelayPrompt {
    param([Parameter(Mandatory = $true)]$Task, [Parameter(Mandatory = $true)]$Layout)

    $permission = if ($Task.Mode -eq 'review') { 'Read and analyze only. Do not edit files.' } else { 'You may edit only files needed for this assigned task. Do not modify unrelated files.' }
    $aiDirectory = Join-Path $Task.WorkingDirectory '.ai'
    $aiInstruction = if (Test-Path -LiteralPath (Join-Path $aiDirectory 'spec-kit.md') -PathType Leaf) {
        "Before reading source code, read $aiDirectory\spec-kit.md, CURRENT_STATE.md, TASKS.md, and relevant DECISIONS.md/HANDOFF.md."
    }
    else {
        'No .ai collaboration layer was found.'
    }
    return @"
You are the $($Task.Agent) worker in a Windows Agent Relay dispatch.
Working directory: $($Task.WorkingDirectory)
Mode: $($Task.Mode). $permission
Task record: $($Layout.Tasks)\$($Task.Id).json
$aiInstruction
Also read $($Layout.Memory), then inspect only task-relevant source files and recent records under $($Layout.Results).
Return a concise final report with: summary, files changed or inspected, commands/tests run, result, and unresolved risks.

Assigned task:
$($Task.Prompt)
"@
}

function Get-RelayArguments {
    param(
        [Parameter(Mandatory = $true)]$Task,
        [Parameter(Mandatory = $true)]$Layout,
        [Parameter(Mandatory = $true)][string] $AgentPrompt,
        [string] $ClaudeSessionId
    )

    $artifactPath = Join-Path $Layout.Artifacts ($Task.Id + '.final.txt')
    if ($Task.Agent -eq 'claude') {
        $permissionMode = if ($Task.Mode -eq 'review') { 'plan' } else { 'acceptEdits' }
        $arguments = @('-p', '--output-format', 'json', '--permission-mode', $permissionMode)
        if ($ClaudeSessionId) {
            $arguments += @('--resume', $ClaudeSessionId)
        }
        $arguments += $AgentPrompt
        return [pscustomobject]@{
            Arguments = $arguments
            FinalMessagePath = $null
        }
    }

    $sandbox = if ($Task.Mode -eq 'review') { 'read-only' } else { 'workspace-write' }
    return [pscustomobject]@{
        Arguments = @('exec', '--cd', $Task.WorkingDirectory, '--sandbox', $sandbox, '--output-last-message', $artifactPath, $AgentPrompt)
        FinalMessagePath = $artifactPath
    }
}

function Get-LastClaudeSessionId {
    param([Parameter(Mandatory = $true)]$Layout)

    $sessionPath = Join-Path $Layout.Sessions 'claude.json'
    if (-not (Test-Path -LiteralPath $sessionPath -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $sessionPath -Raw | ConvertFrom-Json).SessionId } catch { return $null }
}

function Save-ClaudeSessionId {
    param([Parameter(Mandatory = $true)]$Layout, [Parameter(Mandatory = $true)][string] $StdOutPath)

    try {
        $sessionId = (Get-Content -LiteralPath $StdOutPath -Raw | ConvertFrom-Json).session_id
        if ([string]::IsNullOrWhiteSpace($sessionId)) { return $null }
        [pscustomobject]@{ SessionId = $sessionId; UpdatedAtUtc = (Get-Date).ToUniversalTime().ToString('o') } |
            ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Layout.Sessions 'claude.json') -Encoding UTF8
        return $sessionId
    }
    catch { return $null }
}

function Invoke-RelayDispatch {
    param(
        [Parameter(Mandatory = $true)][string] $ProjectPath,
        [Parameter(Mandatory = $true)][string] $ClaudePrompt,
        [Parameter(Mandatory = $true)][string] $CodexPrompt,
        [ValidateSet('review', 'implement')][string] $ClaudeMode = 'review',
        [ValidateSet('review', 'implement')][string] $CodexMode = 'review',
        [string] $ClaudePath,
        [string] $CodexPath,
        [string] $ClaudeExecutable,
        [string] $CodexExecutable,
        [switch] $ResumeClaude,
        [ValidateRange(1, 7200)][int] $TimeoutSeconds = 900
    )

    $layout = Initialize-Relay -ProjectPath $ProjectPath
    $claudeWorkingDirectory = if ($ClaudePath) { [System.IO.Path]::GetFullPath($ClaudePath) } else { $layout.Project }
    $codexWorkingDirectory = if ($CodexPath) { [System.IO.Path]::GetFullPath($CodexPath) } else { $layout.Project }
    foreach ($path in @($claudeWorkingDirectory, $codexWorkingDirectory)) {
        if (-not (Test-Path -LiteralPath $path -PathType Container)) {
            throw "Working directory does not exist: $path"
        }
    }
    if ($ClaudeMode -eq 'implement' -and $CodexMode -eq 'implement' -and $claudeWorkingDirectory -eq $codexWorkingDirectory) {
        throw 'Refusing concurrent writes to one working directory. Use separate Git worktrees and pass -ClaudePath / -CodexPath.'
    }

    $claude = New-RelayTask -Layout $layout -Agent claude -Mode $ClaudeMode -Prompt $ClaudePrompt -WorkingDirectory $claudeWorkingDirectory
    $codex = New-RelayTask -Layout $layout -Agent codex -Mode $CodexMode -Prompt $CodexPrompt -WorkingDirectory $codexWorkingDirectory
    $tasks = @($claude, $codex)
    $claudeSessionId = if ($ResumeClaude) { Get-LastClaudeSessionId -Layout $layout } else { $null }
    $executables = @{ claude = Get-RelayExecutable -Agent claude -Override $ClaudeExecutable; codex = Get-RelayExecutable -Agent codex -Override $CodexExecutable }
    $jobs = @()

    foreach ($entry in $tasks) {
        $task = $entry.Task
        $agentPrompt = New-RelayPrompt -Task $task -Layout $layout
        $resumeId = if ($task.Agent -eq 'claude') { $claudeSessionId } else { $null }
        $invocation = Get-RelayArguments -Task $task -Layout $layout -AgentPrompt $agentPrompt -ClaudeSessionId $resumeId
        $stdoutPath = Join-Path $layout.Logs ($task.Id + '.stdout.log')
        $stderrPath = Join-Path $layout.Logs ($task.Id + '.stderr.log')
        $job = Start-Job -Name $task.Id -ScriptBlock {
            param($Executable, $Arguments, $WorkingDirectory, $StdOutPath, $StdErrPath)
            Set-Location -LiteralPath $WorkingDirectory
            & $Executable @Arguments 1> $StdOutPath 2> $StdErrPath
            $exitCode = if ($null -eq $LASTEXITCODE) { 0 } else { [int]$LASTEXITCODE }
            [pscustomobject]@{ ExitCode = $exitCode }
        } -ArgumentList $executables[$task.Agent], $invocation.Arguments, $task.WorkingDirectory, $stdoutPath, $stderrPath
        $jobs += [pscustomobject]@{ Job = $job; Task = $task; StdOutPath = $stdoutPath; StdErrPath = $stderrPath; FinalMessagePath = $invocation.FinalMessagePath }
    }

    $deadline = (Get-Date).ToUniversalTime().AddSeconds($TimeoutSeconds)
    while (@($jobs | Where-Object { $_.Job.State -eq 'Running' }).Count -gt 0 -and (Get-Date).ToUniversalTime() -lt $deadline) {
        Start-Sleep -Milliseconds 200
    }
    $timedOutJobs = @($jobs | Where-Object { $_.Job.State -eq 'Running' })
    foreach ($entry in $timedOutJobs) {
        Stop-Job -Job $entry.Job -ErrorAction SilentlyContinue
    }

    $records = @()
    foreach ($entry in $jobs) {
        $output = @(Receive-Job -Job $entry.Job -ErrorAction SilentlyContinue)
        $exitCode = if ($output.Count -gt 0 -and $null -ne $output[$output.Count - 1].ExitCode) { [int]$output[$output.Count - 1].ExitCode } else { 1 }
        $timedOut = $false
        foreach ($timedOutEntry in $timedOutJobs) {
            if ($timedOutEntry.Job.Id -eq $entry.Job.Id) {
                $timedOut = $true
                break
            }
        }
        $status = if ($timedOut) { 'timed_out' } elseif ($exitCode -eq 0) { 'completed' } else { 'failed' }
        $result = [ordered]@{
            Id = $entry.Task.Id
            Agent = $entry.Task.Agent
            Mode = $entry.Task.Mode
            Status = $status
            ExitCode = $exitCode
            WorkingDirectory = $entry.Task.WorkingDirectory
            CompletedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
            StdOutPath = $entry.StdOutPath
            StdErrPath = $entry.StdErrPath
            FinalMessagePath = $entry.FinalMessagePath
        }
        if ($entry.Task.Agent -eq 'claude' -and $status -eq 'completed') {
            $result.ClaudeSessionId = Save-ClaudeSessionId -Layout $layout -StdOutPath $entry.StdOutPath
        }
        $resultPath = Join-Path $layout.Results ($entry.Task.Id + '.json')
        $result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $resultPath -Encoding UTF8
        $records += [pscustomobject]$result
        Remove-Job -Job $entry.Job -Force -ErrorAction SilentlyContinue
    }
    return $records
}

function Get-RelayResults {
    param([Parameter(Mandatory = $true)][string] $ProjectPath)

    $layout = Get-RelayLayout -ProjectPath $ProjectPath
    if (-not (Test-Path -LiteralPath $layout.Results -PathType Container)) {
        return @()
    }
    return @(Get-ChildItem -LiteralPath $layout.Results -Filter '*.json' | Sort-Object LastWriteTimeUtc | ForEach-Object {
        Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
    })
}

function Invoke-RelayAsk {
    param(
        [Parameter(Mandatory = $true)][string] $ProjectPath,
        [Parameter(Mandatory = $true)][ValidateSet('claude', 'codex')][string] $Agent,
        [Parameter(Mandatory = $true)][string] $Prompt,
        [ValidateSet('review', 'implement')][string] $Mode = 'review',
        [string] $Executable
    )

    $layout = Initialize-Relay -ProjectPath $ProjectPath
    $taskEntry = New-RelayTask -Layout $layout -Agent $Agent -Mode $Mode -Prompt $Prompt -WorkingDirectory $layout.Project
    $task = $taskEntry.Task
    $invocation = Get-RelayArguments -Task $task -Layout $layout -AgentPrompt (New-RelayPrompt -Task $task -Layout $layout)
    $agentExecutable = Get-RelayExecutable -Agent $Agent -Override $Executable
    $stdoutPath = Join-Path $layout.Logs ($task.Id + '.stdout.log')
    $stderrPath = Join-Path $layout.Logs ($task.Id + '.stderr.log')
    $previousLocation = Get-Location
    try {
        Set-Location -LiteralPath $task.WorkingDirectory
        & $agentExecutable @($invocation.Arguments) 1> $stdoutPath 2> $stderrPath
        $lastExitCodeVariable = Get-Variable -Name LASTEXITCODE -ErrorAction SilentlyContinue
        $exitCode = if ($null -eq $lastExitCodeVariable -or $null -eq $lastExitCodeVariable.Value) { 0 } else { [int]$lastExitCodeVariable.Value }
    }
    finally {
        Set-Location -LiteralPath $previousLocation.Path
    }

    $status = if ($exitCode -eq 0) { 'completed' } else { 'failed' }
    $result = [ordered]@{
        Id = $task.Id; Agent = $task.Agent; Mode = $task.Mode; Status = $status; ExitCode = $exitCode
        WorkingDirectory = $task.WorkingDirectory; CompletedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
        StdOutPath = $stdoutPath; StdErrPath = $stderrPath; FinalMessagePath = $invocation.FinalMessagePath
    }
    $result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $layout.Results ($task.Id + '.json')) -Encoding UTF8
    $reply = if ($Agent -eq 'codex' -and $invocation.FinalMessagePath -and (Test-Path -LiteralPath $invocation.FinalMessagePath)) {
        Get-Content -LiteralPath $invocation.FinalMessagePath -Raw
    } else { Get-Content -LiteralPath $stdoutPath -Raw }
    if ($Agent -eq 'claude' -and $status -eq 'completed') {
        try { $reply = ($reply | ConvertFrom-Json).result } catch { }
    }
    return [pscustomobject]@{ Record = [pscustomobject]$result; Reply = $reply.Trim() }
}

Export-ModuleMember -Function Initialize-Relay, Test-RelayPrerequisites, Invoke-RelayDispatch, Invoke-RelayAsk, Get-RelayResults
