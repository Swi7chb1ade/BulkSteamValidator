<#
.SYNOPSIS
    Bulk Steam Game Validator
.DESCRIPTION
    Validates the files of every installed Steam game, one at a time, from the command line.
    To use the app instead, download BulkSteamValidator.exe from the releases page on GitHub.
    Validated games are recorded in validatedIDs.txt, so you can stop the script and carry on later.
    Games listed in validationBlacklist.txt are never validated.
    Both files are in %AppData%\BulkSteamValidator, and the app uses them too.
.PARAMETER SteamDir
    The folder that contains steam.exe. Found automatically if you leave it out.
.PARAMETER TimeoutMinutes
    How long a game can go without any progress before the script moves on to the next one (1 to 360).
    A game that isn't finished after 6 hours is always left for next time.
.PARAMETER Reset
    Forget which games were already validated and start again.
.EXAMPLE
    .\BulkSteamValidator.ps1
.EXAMPLE
    .\BulkSteamValidator.ps1 -SteamDir "D:\Steam"
.EXAMPLE
    .\BulkSteamValidator.ps1 -WhatIf
    Lists the games that would be validated, without validating them.
.NOTES
    Last edited: 2026-12-29
    Author: Swi7chblade
    Version: 1.2.0

    Exit codes:
    0 = finished, nothing failed (games that Steam refuses to validate don't count)
    1 = could not start, or stopped early
    2 = finished, but some games need another try
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$SteamDir,

    [ValidateRange(1, 360)]
    [int]$TimeoutMinutes = 30,

    [switch]$Reset
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath "$PSScriptRoot\src\Core.ps1")) {
    Write-Host -ForegroundColor Red "The src folder is missing. Download the whole zip and keep its files together"
    exit 1
}
. "$PSScriptRoot\src\Core.ps1"

function Write-Divider {
    Write-Host -ForegroundColor Gray ('=' * 65)
}

#region Find Steam

Write-Divider
if ($PSBoundParameters.ContainsKey('SteamDir')) {
    $foundDir = Resolve-SteamDir $SteamDir
    if (-not $foundDir) {
        Write-Host -ForegroundColor Red "steam.exe not found in '$SteamDir'"
        exit 1
    }
}
else {
    $foundDir = Find-SteamDir

    # Limited attempts, so the script can't get stuck here when nobody is there to answer
    for ($attempt = 1; -not $foundDir -and $attempt -le 3; $attempt++) {
        Write-Host -ForegroundColor Yellow 'Steam not found - please enter the folder that steam.exe is in'
        try { $foundDir = Resolve-SteamDir (Read-Host 'Steam folder (e.g. D:\Steam)') }
        catch { break }
    }
    if (-not $foundDir) {
        Write-Host -ForegroundColor Red 'Steam not found. Use -SteamDir to set the folder that steam.exe is in'
        exit 1
    }
}
Set-SteamDir $foundDir
Write-Host -ForegroundColor Green "Steam found in $SteamDir"

#endregion

#region Find the games

if ($WhatIfPreference) {
    # Read the lists without changing anything, including any from an older version that would be copied
    $oldBlacklist = @("$PSScriptRoot\validationBlacklist.txt" | Where-Object { Test-OldList $_ $blacklistFile })
    $oldValidated = @("$PSScriptRoot\validatedIDs.txt" | Where-Object { Test-OldList $_ $validatedFile })
    $blacklistedIds = if ($oldBlacklist -or (Test-Path -LiteralPath $blacklistFile)) { Get-IdSet (@($blacklistFile) + $oldBlacklist) }
        else { @(Select-ListedId ([regex]::Split($defaultBlacklist, $lineBreak))) }
    $validatedIds = Get-IdSet (@($validatedFile) + $oldValidated)
    if ($oldBlacklist -or $oldValidated) {
        Write-Host -ForegroundColor Yellow "Lists from an older version found. They'll be copied to $dataDir the first time you run this without -WhatIf"
    }
}
else {
    Initialize-DataDir $PSScriptRoot
    $blacklistedIds = Get-IdSet $blacklistFile
    $validatedIds = Get-IdSet $validatedFile
    Write-Host -ForegroundColor Green "Your lists are in $dataDir"
}
if ($Reset) { $validatedIds = @() }

Write-Host -ForegroundColor Green 'Steam library folders:'
$libraryPaths = @(Get-SteamLibraryPath)
$libraryPaths | ForEach-Object { Write-Host -ForegroundColor Cyan "  $_" }

$games = @(Find-SteamGame $libraryPaths)
if ($games.Count -eq 0) {
    Write-Host -ForegroundColor Red 'No installed games found'
    exit 1
}

$toValidate = @()
$skipped = @{ Validated = 0; Blacklisted = 0; NotInstalled = 0 }
foreach ($game in $games) {
    if ($blacklistedIds -contains $game.Id) { $skipped.Blacklisted++ }
    elseif ($validatedIds -contains $game.Id) { $skipped.Validated++ }
    elseif (-not $game.Installed) { $skipped.NotInstalled++ }
    else { $toValidate += $game }
}

Write-Divider
Write-Host -ForegroundColor Green "$($toValidate.Count) of $($games.Count) games to validate"
Write-Host "  Already validated:   $($skipped.Validated)"
Write-Host "  Blacklisted:         $($skipped.Blacklisted)"
Write-Host "  Not fully installed: $($skipped.NotInstalled)"
if ($toValidate.Count -eq 0) {
    if ($Reset) { Write-Host -ForegroundColor Yellow 'Nothing was reset, because there are no games to validate' }
    if ($skipped.Validated) { Write-Host 'Use -Reset to validate everything again' }
    exit 0
}

#endregion

#region Validate

$toValidate = @($toValidate | Where-Object { $PSCmdlet.ShouldProcess("$($_.Name) ($($_.Id))", 'Validate') })
if ($toValidate.Count -eq 0) { exit 0 }

$number = 0
$validatedCount = 0
$notValidated = @()
$refused = @()
$notSaved = $false
$stopReason = $null

Invoke-ValidationRun $toValidate -Reset:$Reset | ForEach-Object {
    $step = $_
    $label = "$($step.Game.Name) ($($step.Game.Id))"
    switch ($step.Event) {
        'WaitingForSteam' { Write-Host "Waiting up to $signInMinutes minutes for Steam to start and be signed in" }
        'Started' {
            $number++
            Write-Divider
            Write-Host "[$number/$($toValidate.Count)] Validating $label"
        }
        'Finished' {
            if ($step.Status -eq 'Validated') {
                $validatedCount++
                Write-Host -ForegroundColor Green "Validated - $($step.Detail)"
            }
            elseif ($step.Status -eq 'Refused') {
                $refused += $label
                Write-Host -ForegroundColor Yellow "Skipped - $($step.Detail)"
            }
            else {
                $notValidated += "$label - $($step.Detail)"
                Write-Host -ForegroundColor Yellow "Not validated - $($step.Detail)"
            }
        }
        'NotSaved' {
            $notSaved = $true
            Write-Warning $step.Detail
        }
        'Stopped' { $stopReason = $step.Detail }
    }
}

Write-Divider
Write-Host -ForegroundColor Green "Validated $validatedCount of $($toValidate.Count) games"
if ($refused) {
    Write-Host "Steam doesn't validate these games, because they update themselves:"
    $refused | ForEach-Object { Write-Host "  $_" }
}
if ($notValidated) {
    Write-Host -ForegroundColor Yellow 'Not validated (these will be tried again next time):'
    $notValidated | ForEach-Object { Write-Host -ForegroundColor Yellow "  $_" }
}
if ($stopReason) {
    Write-Host -ForegroundColor Red "Stopped early: $stopReason"
    exit 1
}
if ($notValidated -or $notSaved) { exit 2 }
exit 0

#endregion
