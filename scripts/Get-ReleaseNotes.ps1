# Checks that a tag matches the app's version, then writes that version's
# CHANGELOG.md section to a file for use as the GitHub release notes.
param(
    [Parameter(Mandatory)] [string]$Tag,
    [Parameter(Mandatory)] [string]$OutFile
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$version = $Tag -replace '^v', ''

$appVersion = [regex]::Match([IO.File]::ReadAllText("$root\src\Gui.ps1"), "\`$appVersion = '([\d.]+)'").Groups[1].Value
if ($appVersion -ne $version) { throw "Tag $Tag does not match version $appVersion in src\Gui.ps1" }

$scriptVersion = [regex]::Match([IO.File]::ReadAllText("$root\BulkSteamValidator.ps1"), '(?m)^\s*Version: ([\d.]+)').Groups[1].Value
if ($scriptVersion -ne $version) { throw "Tag $Tag does not match version $scriptVersion in BulkSteamValidator.ps1" }

$changelog = [IO.File]::ReadAllText("$root\CHANGELOG.md")
$pattern = '(?ms)^## ' + [regex]::Escape($version) + '\s*$(.*?)(?=^## |\z)'
$notes = [regex]::Match($changelog, $pattern).Groups[1].Value.Trim()
if (-not $notes) { throw "CHANGELOG.md has no notes for version $version" }

$fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
[IO.File]::WriteAllText($fullPath, $notes)
