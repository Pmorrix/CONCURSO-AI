[CmdletBinding()]
param(
    [string]$UnityPath = "C:\Program Files\Unity\Hub\Editor\6000.3.17f1\Editor\Unity.exe",
    [string]$ProjectPath = "",
    [string]$BuildRoot = "",
    [string]$BuildName = "ConcursoAI",
    [string]$DeployPath = $env:CONCURSO_AI_DEPLOY_PATH,
    [switch]$Development,
    [switch]$CleanBuild,
    [switch]$SkipDeploy,
    [switch]$MirrorDeploy,
    [string]$RemoteComputerName = "",
    [string]$RemoteLaunchPath = "",
    [string]$KillProcessName = "ConcursoAI"
)

$ErrorActionPreference = "Stop"

function Resolve-FullPath {
    param([string]$PathValue, [string]$BasePath)

    if ([System.IO.Path]::IsPathRooted($PathValue)) {
        return [System.IO.Path]::GetFullPath($PathValue)
    }

    return [System.IO.Path]::GetFullPath((Join-Path $BasePath $PathValue))
}

function Remove-DirectoryContentsSafely {
    param([string]$TargetPath, [string]$ProjectRoot)

    if (-not (Test-Path -LiteralPath $TargetPath)) {
        return
    }

    $resolvedTarget = [System.IO.Path]::GetFullPath($TargetPath).TrimEnd('\')
    $resolvedProject = [System.IO.Path]::GetFullPath($ProjectRoot).TrimEnd('\')
    $driveRoot = [System.IO.Path]::GetPathRoot($resolvedTarget).TrimEnd('\')

    if ($resolvedTarget -eq $resolvedProject -or $resolvedTarget -eq $driveRoot) {
        throw "Refusing to clean unsafe build directory: $resolvedTarget"
    }

    Get-ChildItem -LiteralPath $resolvedTarget -Force | Remove-Item -Recurse -Force
}

function ConvertTo-ProcessArgument {
    param([string]$Value)

    if ($null -eq $Value) {
        return '""'
    }

    if ($Value -match '[\s"]') {
        return '"' + ($Value -replace '"', '\"') + '"'
    }

    return $Value
}

if ([string]::IsNullOrWhiteSpace($ProjectPath)) {
    $ProjectPath = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
}
else {
    $ProjectPath = Resolve-FullPath $ProjectPath (Get-Location).Path
}

if ([string]::IsNullOrWhiteSpace($BuildRoot)) {
    $BuildRoot = Join-Path $ProjectPath "Builds\Windows"
}
else {
    $BuildRoot = Resolve-FullPath $BuildRoot $ProjectPath
}

$UnityPath = Resolve-FullPath $UnityPath (Get-Location).Path
$ProjectPath = [System.IO.Path]::GetFullPath($ProjectPath)
$BuildRoot = [System.IO.Path]::GetFullPath($BuildRoot)
$logRoot = Join-Path $ProjectPath "Builds\Logs"
$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$logPath = Join-Path $logRoot "build_$timestamp.log"
$exePath = Join-Path $BuildRoot "$BuildName.exe"

if (-not (Test-Path -LiteralPath $UnityPath)) {
    throw "Unity executable not found: $UnityPath"
}

New-Item -ItemType Directory -Force -Path $BuildRoot | Out-Null
New-Item -ItemType Directory -Force -Path $logRoot | Out-Null

if ($CleanBuild) {
    Write-Host "Cleaning build folder: $BuildRoot"
    Remove-DirectoryContentsSafely -TargetPath $BuildRoot -ProjectRoot $ProjectPath
}

$unityArgs = @(
    "-batchmode",
    "-nographics",
    "-quit",
    "-projectPath", $ProjectPath,
    "-executeMethod", "ConcursoAI.Editor.BuildAutomation.BuildWindows",
    "-buildOutputPath", $BuildRoot,
    "-buildName", $BuildName,
    "-logFile", $logPath
)

if ($Development) {
    $unityArgs += "-development"
}

Write-Host "Building $BuildName with Unity..."
Write-Host "Log: $logPath"
$unityArgumentLine = ($unityArgs | ForEach-Object { ConvertTo-ProcessArgument $_ }) -join " "
$unityProcess = Start-Process -FilePath $UnityPath -ArgumentList $unityArgumentLine -Wait -PassThru -WindowStyle Hidden
$exitCode = $unityProcess.ExitCode

if ($exitCode -ne 0) {
    throw "Unity build failed with exit code $exitCode. See log: $logPath"
}

if (-not (Test-Path -LiteralPath $exePath)) {
    throw "Build finished but executable was not found: $exePath"
}

Write-Host "Build ready: $exePath"

if (-not $SkipDeploy -and -not [string]::IsNullOrWhiteSpace($DeployPath)) {
    $copyMode = if ($MirrorDeploy) { "/MIR" } else { "/E" }
    Write-Host "Copying build to: $DeployPath"
    & robocopy $BuildRoot $DeployPath $copyMode /R:2 /W:2 /NFL /NDL /NP
    $robocopyExit = $LASTEXITCODE
    if ($robocopyExit -gt 7) {
        throw "Robocopy failed with exit code $robocopyExit."
    }

    $global:LASTEXITCODE = 0
    Write-Host "Deploy copy finished."
}
elseif (-not $SkipDeploy) {
    Write-Host "No DeployPath provided. Set CONCURSO_AI_DEPLOY_PATH or pass -DeployPath to copy automatically."
}

if (-not [string]::IsNullOrWhiteSpace($RemoteComputerName) -and -not [string]::IsNullOrWhiteSpace($RemoteLaunchPath)) {
    Write-Host "Launching remote build on $RemoteComputerName..."
    Invoke-Command -ComputerName $RemoteComputerName -ArgumentList $RemoteLaunchPath,$KillProcessName -ScriptBlock {
        param($ExePath, $ProcessName)

        Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Stop-Process -Force
        Start-Process -FilePath $ExePath -WorkingDirectory (Split-Path $ExePath)
    }
}

Write-Host "Done."
