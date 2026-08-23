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
    }
}

function Initialize-Relay {
    param([Parameter(Mandatory = $true)][string] $ProjectPath)

    $layout = Get-RelayLayout -ProjectPath $ProjectPath
    if (-not (Test-Path -LiteralPath $layout.Project -PathType Container)) {
        throw "Project path does not exist: $($layout.Project)"
    }

    foreach ($path in @($layout.Root, $layout.Tasks, $layout.Results, $layout.Logs, $layout.Artifacts)) {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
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
    return @"
You are the $($Task.Agent) worker in a Windows Agent Relay dispatch.
Working directory: $($Task.WorkingDirectory)
Mode: $($Task.Mode). $permission
Task record: $($Layout.Tasks)\$($Task.Id).json
Return a concise final report with: summary, files changed or inspected, commands/tests run, result, and unresolved risks.

Assigned task:
$($Task.Prompt)
"@
}

function Get-RelayArguments {
    param(
        [Parameter(Mandatory = $true)]$Task,
        [Parameter(Mandatory = $true)]$Layout,
        [Parameter(Mandatory = $true)][string] $AgentPrompt
    )

    $artifactPath = Join-Path $Layout.Artifacts ($Task.Id + '.final.txt')
    if ($Task.Agent -eq 'claude') {
        $permissionMode = if ($Task.Mode -eq 'review') { 'plan' } else { 'acceptEdits' }
        return [pscustomobject]@{
            Arguments = @('-p', '--output-format', 'json', '--permission-mode', $permissionMode, $AgentPrompt)
            FinalMessagePath = $null
        }
    }

    $sandbox = if ($Task.Mode -eq 'review') { 'read-only' } else { 'workspace-write' }
    return [pscustomobject]@{
        Arguments = @('exec', '--cd', $Task.WorkingDirectory, '--sandbox', $sandbox, '--output-last-message', $artifactPath, $AgentPrompt)
        FinalMessagePath = $artifactPath
    }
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
    $executables = @{ claude = Get-RelayExecutable -Agent claude -Override $ClaudeExecutable; codex = Get-RelayExecutable -Agent codex -Override $CodexExecutable }
    $jobs = @()

    foreach ($entry in $tasks) {
        $task = $entry.Task
        $agentPrompt = New-RelayPrompt -Task $task -Layout $layout
        $invocation = Get-RelayArguments -Task $task -Layout $layout -AgentPrompt $agentPrompt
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

Export-ModuleMember -Function Initialize-Relay, Test-RelayPrerequisites, Invoke-RelayDispatch, Get-RelayResults
