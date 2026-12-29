# Finds and validates Steam games. Used by both the app window (Gui.ps1) and the command line (BulkSteamValidator.ps1)

# The app and the command line share these lists. They're kept here so they stay when the app is moved or updated
$dataDir = "$env:APPDATA\BulkSteamValidator"
$validatedFile = "$dataDir\validatedIDs.txt"        # AppIDs already validated
$blacklistFile = "$dataDir\validationBlacklist.txt" # AppIDs that are never validated
$importedFile = "$dataDir\importedLists.txt"        # Lists from older versions that were already copied here
$lineBreak = '\r\n|[\n\r\v\f\x85\u2028\u2029]'     # Everything a text box or editor shows as a new line

# The blacklist that new users start with
$defaultBlacklist = @'
# Games that are never validated. One Steam AppID per line; anything after a # is a note.
15620 # Warhammer 40,000: Dawn of War II - Anniversary Edition (Classic)
19900 # Far Cry 2
20570 # Warhammer 40,000: Dawn of War II - Chaos Rising
50130 # Mafia II (Classic)
50620 # Darksiders
218230 # PlanetSide 2
220240 # Far Cry 3
'@
$signInMinutes = 5         # How long to wait for Steam to start and sign in
$startSeconds = 60         # How long Steam has to start a validation (asked again halfway through)
$maxHoursPerGame = 6       # Upper limit per game, even if Steam still looks busy
$maxStartFailures = 3      # Stop after this many games in a row that Steam doesn't start
$steamClosedSeconds = 60   # How long Steam can be gone (it may be restarting to update itself)

# Tidy up a folder typed by the user or read from the registry. Returns nothing if steam.exe isn't in it
function Resolve-SteamDir {
    param([string]$Path)

    $dir = $Path.Trim().Trim('"', "'").TrimEnd('\', '/') -replace '[\\/]steam\.exe$', ''
    if ($dir -and (Test-Path -LiteralPath "$dir\steam.exe" -PathType Leaf)) {
        (Get-Item -LiteralPath "$dir\steam.exe").DirectoryName
    }
}

function Get-SteamRegistryValue {
    param([string]$SubKey, [string]$Name)

    (Get-ItemProperty -LiteralPath "HKCU:\Software\Valve\Steam$SubKey" -Name $Name -ErrorAction SilentlyContinue).$Name
}

function Find-SteamDir {
    $dir = Resolve-SteamDir (Get-SteamRegistryValue -Name 'SteamPath')
    if (-not $dir) { $dir = Resolve-SteamDir "${env:ProgramFiles(x86)}\Steam" }
    $dir
}

function Set-SteamDir {
    param([string]$Path)

    $script:SteamDir = $Path
    $script:logFile = "$Path\logs\content_log.txt"
    $script:previousLogFile = "$Path\logs\content_log.previous.txt"
}

# Get the first value of a key from the text of a Steam .vdf or .acf file
function Get-VdfValue {
    param([string]$Text, [string]$Key, [switch]$All)

    $found = [regex]::Matches($Text, "(?m)^\s*`"$Key`"\s+`"((?:\\.|[^`"\\])*)`"")
    $values = foreach ($match in $found) { $match.Groups[1].Value -replace '\\(.)', '$1' }
    if ($All) { $values } else { [string]($values | Select-Object -First 1) }
}

# Get the lines of a list file, whichever way it was saved
function Read-ListLine {
    param([string]$Path)

    $strictUtf8 = New-Object Text.UTF8Encoding $false, $true
    try { $text = [IO.File]::ReadAllText($Path, $strictUtf8) }
    catch [Text.DecoderFallbackException] {
        # Not all of it is UTF-8, so decode each line by itself, using this PC's older encoding where needed
        $ansi = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)
        $latin1 = [Text.Encoding]::GetEncoding(28591) # Keeps every byte as it is
        $text = @(foreach ($line in [regex]::Split($latin1.GetString([IO.File]::ReadAllBytes($Path)), '\r\n|[\n\r]')) {
            $bytes = $latin1.GetBytes($line)
            try { $strictUtf8.GetString($bytes) } catch { $ansi.GetString($bytes) }
        }) -join "`r`n"
    }
    [regex]::Split($text.TrimStart([char]0xFEFF), $lineBreak)
}

# Save the lines of a list file
function Write-ListLine {
    param([string]$Path, [string[]]$Lines)

    # Write a new file before touching the old one, so the list can't be lost part way through
    $text = ($Lines -join "`r`n").TrimEnd()
    [IO.File]::WriteAllText("$Path.new", $(if ($text) { "$text`r`n" } else { '' }))
    try { [IO.File]::Copy("$Path.new", $Path, $true) }
    finally { [IO.File]::Delete("$Path.new") }
}

# Get the AppIDs from the lines of a list: one per line, with optional # comments
function Select-ListedId {
    param([string[]]$Lines, [string]$FileName)

    foreach ($line in $Lines) {
        if ($line -match '^\s*([0-9]+)\s*(#.*)?$') { $Matches[1] }
        elseif ($line -notmatch '^\s*(#.*)?$') {
            Write-Warning "Ignoring a line that isn't an AppID in ${FileName}: $line"
        }
    }
}

# Read one or more lists of AppIDs into a set. Files that don't exist are left out
function Get-IdSet {
    param([string[]]$Path)

    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($file in $Path) {
        if (-not (Test-Path -LiteralPath $file)) { continue }
        Select-ListedId (Read-ListLine $file) (Split-Path $file -Leaf) | ForEach-Object { [void]$set.Add($_) }
    }
    , $set # The comma stops PowerShell from unpacking the set
}

# Create a list file if needed, and get it ready to add to. Fails if the file can't be written to
function Initialize-IdList {
    param([string]$Path)

    if (Test-Path -LiteralPath $Path) {
        $bytes = [IO.File]::ReadAllBytes($Path)
        if ($bytes.Count -ge 2 -and "$($bytes[0]) $($bytes[1])" -in '255 254', '254 255') {
            # Convert a UTF-16 file to UTF-8, or the lines added later couldn't be read back
            [IO.File]::WriteAllText($Path, [IO.File]::ReadAllText($Path))
            $bytes = [IO.File]::ReadAllBytes($Path)
        }
        $needsNewLine = $bytes.Count -gt 0 -and $bytes[-1] -ne 10 # 10 = line feed
    }
    [IO.File]::AppendAllText($Path, $(if ($needsNewLine) { "`r`n" } else { '' }))
}

function Add-ListedGame {
    param([string]$Path, $Game)

    Initialize-IdList $Path
    [IO.File]::AppendAllText($Path, "$($Game.Id) # $($Game.Name)`r`n")
}

# Remove games from a list file, keeping every other line
function Remove-ListedGame {
    param([string]$Path, [object[]]$Games)

    if (-not (Test-Path -LiteralPath $Path)) { return }
    $ids = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($game in $Games) { [void]$ids.Add($game.Id) }

    $lines = @(Read-ListLine $Path)
    $keep = @($lines | Where-Object { -not ($_ -match '^\s*([0-9]+)\s*(#.*)?$' -and $ids.Contains($Matches[1])) })
    if ($keep.Count -lt $lines.Count) { Write-ListLine $Path $keep }
}

# Create a list file. Returns false, and changes nothing, if there already is one
function New-ListFile {
    param([string]$Path, [string[]]$Lines)

    $bytes = [Text.Encoding]::UTF8.GetBytes(($Lines -join "`r`n").TrimEnd() + "`r`n")
    try { $stream = [IO.File]::Open($Path, [IO.FileMode]::CreateNew) }
    catch {
        if (Test-Path -LiteralPath $Path) { return $false }
        throw
    }
    try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    return $true
}

# A list from an older version is recognised by its contents, so it's still known after the app is moved
function Get-ListRecord {
    param([string]$Path)

    $sha = [Security.Cryptography.SHA256]::Create()
    try { "$([BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($Path))) -replace '-') $(Split-Path $Path -Leaf)" }
    finally { $sha.Dispose() }
}

# Whether there is a list from an older version that still has to be copied
function Test-OldList {
    param([string]$OldPath, [string]$NewPath)

    if (-not (Test-Path -LiteralPath $OldPath)) { return $false }
    # If the blacklist has gone missing, use the old one again rather than leave its games unprotected
    if ($NewPath -eq $blacklistFile -and -not (Test-Path -LiteralPath $NewPath)) { return $true }
    -not (Test-Path -LiteralPath $importedFile) -or [IO.File]::ReadAllLines($importedFile) -notcontains (Get-ListRecord $OldPath)
}

# Copy a list that an older version kept next to the app, adding to any list that is already in the new place.
# The old file is left alone, because another Windows account or PC may still need it
function Copy-OldList {
    param([string]$OldPath, [string]$NewPath)

    if (-not (Test-OldList $OldPath $NewPath)) { return }
    $record = Get-ListRecord $OldPath
    $oldLines = @(Read-ListLine $OldPath)
    if (-not (New-ListFile $NewPath $oldLines)) {
        $known = Get-IdSet $NewPath 3>$null
        $newLines = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($line in Read-ListLine $NewPath) { [void]$newLines.Add($line) }
        $missing = @(foreach ($line in $oldLines) {
            if ($line -match '^\s*([0-9]+)\s*(#.*)?$') { if (-not $known.Contains($Matches[1])) { $line } }
            elseif ($line.Trim() -and -not $newLines.Contains($line)) { $line }
        })
        if ($missing) {
            Initialize-IdList $NewPath
            [IO.File]::AppendAllText($NewPath, ($missing -join "`r`n") + "`r`n")
        }
    }
    [IO.File]::AppendAllText($importedFile, "$record`r`n") # Last, so it's tried again if anything above fails
}

# Get the lists ready: create their folder, copy lists from older versions, and start a new blacklist if there is none
function Initialize-DataDir {
    param([string]$OldDir)

    [void][IO.Directory]::CreateDirectory($dataDir)
    if ([IO.Path]::GetFullPath($OldDir).TrimEnd('\') -ne [IO.Path]::GetFullPath($dataDir)) {
        Copy-OldList "$OldDir\validationBlacklist.txt" $blacklistFile
        Copy-OldList "$OldDir\validatedIDs.txt" $validatedFile
    }
    [void](New-ListFile $blacklistFile ([regex]::Split($defaultBlacklist, $lineBreak)))
}

# Get every available Steam library folder, starting with the Steam folder itself
function Get-SteamLibraryPath {
    $paths = @($SteamDir)
    $vdfFile = "$SteamDir\steamapps\libraryfolders.vdf"
    if (Test-Path -LiteralPath $vdfFile) {
        $paths += Get-VdfValue -Text (Get-Content -LiteralPath $vdfFile -Raw -Encoding UTF8) -Key 'path' -All
    }
    else {
        Write-Warning "$vdfFile not found - only checking the main Steam folder"
    }

    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($path in $paths) {
        if (-not $path) { continue }
        $path = [IO.Path]::GetFullPath("$path\").TrimEnd('\')
        if (-not $seen.Add($path)) { continue }
        if (Test-Path -LiteralPath "$path\steamapps") { $path }
        else { Write-Warning "$path is not available - skipping" }
    }
}

# Read the game details from each manifest in a library
function Get-SteamGame {
    param([string]$LibraryPath)

    $manifests = Get-ChildItem -LiteralPath "$LibraryPath\steamapps" -Filter 'appmanifest_*.acf' -File |
        Where-Object { $_.Name -match '^appmanifest_\d+\.acf$' }

    foreach ($manifest in $manifests) {
        try { $text = Get-Content -LiteralPath $manifest.FullName -Raw -Encoding UTF8 }
        catch {
            Write-Warning "Can't read $($manifest.FullName) - skipping"
            continue
        }
        $id = Get-VdfValue -Text $text -Key 'appid'
        if ($id -notmatch '\A[0-9]+\z') {
            Write-Warning "$($manifest.FullName) is empty or damaged - skipping"
            continue
        }

        $state = Get-VdfValue -Text $text -Key 'StateFlags'
        [PSCustomObject]@{
            Id         = $id
            Name       = (Get-VdfValue -Text $text -Key 'name') -replace '[\x00-\x1F\x7F]+', ' ' # Names are saved as one line
            InstallDir = Get-VdfValue -Text $text -Key 'installdir'
            Installed  = ($state -match '^\d+$') -and ([long]$state -band 4) # 4 = fully installed
        }
    }
}

# Get the games in all the given libraries, sorted by name
function Find-SteamGame {
    param([string[]]$LibraryPath)

    $games = @{}
    foreach ($path in $LibraryPath) {
        foreach ($game in Get-SteamGame $path) {
            # A game can be listed in two libraries after a move, so prefer the installed copy
            if (-not $games[$game.Id] -or -not $games[$game.Id].Installed) { $games[$game.Id] = $game }
        }
    }
    $games.Values | Sort-Object Name, Id
}

function Test-SteamReady {
    $steamPid = Get-SteamRegistryValue -SubKey '\ActiveProcess' -Name 'pid'
    $user = Get-SteamRegistryValue -SubKey '\ActiveProcess' -Name 'ActiveUser'
    if (-not $steamPid -or -not $user) { return $false }
    (Get-Process -Id $steamPid -ErrorAction SilentlyContinue).ProcessName -eq 'steam'
}

# UTC, so waits aren't affected by daylight saving
function Get-UtcNow { (Get-Date).ToUniversalTime() }

# Start Steam if needed, then wait until someone is signed in
function Wait-SteamReady {
    $ConfirmPreference = 'None'
    if (Test-SteamReady) { return $true }

    if (-not (Get-Process -Name 'steam' -ErrorAction SilentlyContinue)) {
        Start-Process -FilePath "$SteamDir\steam.exe"
    }

    for ($waited = 0; $waited -lt $signInMinutes * 60; $waited += 2) {
        Start-Sleep -Seconds 2
        if (Test-SteamReady) {
            Start-Sleep -Seconds 10 # Give the Steam window time to finish loading
            return $true
        }
    }
    return $false
}

# Total bytes read and written by Steam. This keeps rising while it checks or downloads files
function Get-SteamIoBytes {
    $total = [double]0
    Get-CimInstance -ClassName Win32_Process -Filter "Name='steam.exe'" -ErrorAction SilentlyContinue |
        ForEach-Object { $total += [double]$_.ReadTransferCount + [double]$_.WriteTransferCount }
    $total
}

# Open a log that Steam is still writing to. Returns nothing if it can't be opened right now
function Open-SteamLog {
    param([string]$Path)

    try {
        $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
        [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
    }
    catch { $null }
}

# Return the complete lines after $script:logPosition, and move the position past them
function Read-SteamLogStream {
    param([IO.FileStream]$Stream)

    $length = $Stream.Length - $script:logPosition
    if ($length -le 0) { return }

    $buffer = New-Object byte[] $length
    [void]$Stream.Seek($script:logPosition, [IO.SeekOrigin]::Begin)
    $count = $Stream.Read($buffer, 0, $buffer.Length)

    # Leave a half-written last line for next time
    while ($count -gt 0 -and $buffer[$count - 1] -ne 10) { $count-- } # 10 = line feed
    if ($count -eq 0) { return }
    $script:logPosition += $count
    [Text.Encoding]::UTF8.GetString($buffer, 0, $count) -split "`r?`n"
}

function Get-NewSteamLogLine {
    $stream = Open-SteamLog $logFile
    if (-not $stream) { return }
    try {
        if ($stream.Length -lt $script:logPosition) {
            # Steam started a new log, so read the end of the old one first
            $previous = Open-SteamLog $previousLogFile
            if ($previous) {
                try { Read-SteamLogStream $previous } finally { $previous.Dispose() }
            }
            $script:logPosition = 0
        }
        Read-SteamLogStream $stream
    }
    finally { $stream.Dispose() }
}

# Ignore everything already in the log. Returns false if the log exists but can't be opened
function Skip-SteamLog {
    $script:logPosition = 0
    for ($try = 1; $try -le 5; $try++) {
        if (-not (Test-Path -LiteralPath $logFile)) { return $true }
        $stream = Open-SteamLog $logFile
        if ($stream) {
            $script:logPosition = $stream.Length
            $stream.Dispose()
            return $true
        }
        Start-Sleep -Seconds 1
    }
    return $false
}

# Whether Steam's log shows that an update of this game is still running
function Test-GameUpdating {
    param([string]$Id)

    $stream = Open-SteamLog $logFile
    if (-not $stream) { return $false }
    try { $text = (New-Object IO.StreamReader $stream).ReadToEnd() } finally { $stream.Dispose() }

    # Find the last line that says either way. Steam logs its version when it starts, which ends anything from before
    $idle = "Client version:|AppID $Id (?:scheduler finished|App update changed : None|state changed : (?!.*Update Running))"
    $busy = "AppID $Id (?:App update changed : Running|update started :|state changed : .*Update Running)"
    $last = [regex]::Match($text, "($idle)|$busy", 'IgnoreCase, RightToLeft')
    $last.Success -and -not $last.Groups[1].Success
}

# Record validated games. If the file is locked, they stay in $script:unsavedGames for the next attempt
function Save-ValidatedGame {
    for ($try = 1; $script:unsavedGames -and $try -le 5; $try++) {
        try {
            [IO.File]::AppendAllText($validatedFile, $script:unsavedGames)
            $script:unsavedGames = ''
        }
        catch { Start-Sleep -Seconds 1 }
    }
}

# Validate one game and wait for Steam to log the result.
# Returns a Status of Validated, Failed, Refused, NotStarted or SteamClosed, and a Detail to show the user
function Invoke-SteamValidation {
    param($Game)

    $ConfirmPreference = 'None' # The user has already confirmed this game
    function New-Result($Status, $Detail) { [PSCustomObject]@{ Status = $Status; Detail = $Detail } }

    $id = $Game.Id
    $startPattern = "Start validating appID $id\b(?: on BuildID (\d+))?"
    $refusedPattern = "appID $id is marked `"NoUpdatesAfterInstall`""
    $updatePattern = "AppID $id finished update, .*\(BuildID (\d+)\)"
    # "staying in schedule" means Steam isn't done yet, so only "removed from schedule" counts
    $finishPattern = "AppID $id scheduler finished : removed from schedule \(result (.+), state 0x([0-9a-f]+)\)"
    $mismatchPattern = 'Validation: full scan in "(.+)" found (\d+)/\d+ mismatching files'

    if (-not (Skip-SteamLog)) { return New-Result 'Failed' "can't open Steam's log, $logFile" }
    Start-Process "steam://validate/$id"

    $requested = $lastProgress = $steamSeen = $ioChecked = $lastCheck = $began = Get-UtcNow
    $ioBytes = Get-SteamIoBytes
    $started = $false
    $askedAgain = $false
    $wasUpdating = $false
    $mismatches = 0
    $oldBuild = $null
    $updated = ''

    while ($true) {
        Start-Sleep -Seconds 2
        $now = Get-UtcNow

        # Don't count time the PC spent asleep, or a change to the clock
        $gap = $now - $lastCheck
        if ($gap.TotalSeconds -gt 30 -or $gap.TotalSeconds -lt 0) {
            $began += $gap
            $requested += $gap
            $lastProgress += $gap
            $steamSeen += $gap
            $ioChecked += $gap
        }
        $lastCheck = $now

        foreach ($line in Get-NewSteamLogLine) {
            if (-not $started) {
                if ($line -match $refusedPattern) { return New-Result 'Refused' "Steam doesn't validate this game, because it updates itself" }
                $started = $line -match $startPattern
                if ($started) { $oldBuild = $Matches[1] }
                if ($started -or $line -match "AppID $id\b") { $lastProgress = $now }
            }
            elseif ($line -match $finishPattern) {
                $result = $Matches[1]
                $installed = [Convert]::ToInt64($Matches[2], 16) -band 4
                if ($result -ne 'No Error') { return New-Result 'Failed' "Steam reported: $result" }
                if (-not $installed) { return New-Result 'Failed' 'Steam no longer lists it as fully installed' }
                if ($mismatches) {
                    $files = if ($mismatches -eq 1) { "1 file didn't match and was replaced" } else { "$mismatches files didn't match and were replaced" }
                    return New-Result 'Validated' "$files$updated"
                }
                return New-Result 'Validated' "Steam found no problems$updated"
            }
            elseif ($line -match $updatePattern) {
                # Steam installs a waiting update as part of validating
                if ($oldBuild -and $Matches[1] -ne $oldBuild) { $updated = ', and installed an update' }
                $lastProgress = $now
            }
            elseif ($line -match $mismatchPattern) {
                # This line has no AppID, so match it to the game by its folder
                $count = [int]$Matches[2]
                if ($Matches[1].EndsWith("\$($Game.InstallDir)", [StringComparison]::OrdinalIgnoreCase)) { $mismatches = $count }
                $lastProgress = $now
            }
            elseif ($line -match "AppID $id\b") { $lastProgress = $now }
        }

        if (Get-Process -Name 'steam' -ErrorAction SilentlyContinue) { $steamSeen = $now }
        else {
            if (($now - $steamSeen).TotalSeconds -ge $steamClosedSeconds) {
                return New-Result 'SteamClosed' 'Steam closed before it finished'
            }
            if (-not $started) {
                # Ask again if Steam comes back. Asking now would reopen it
                $requested = $now
                $askedAgain = $false
                $wasUpdating = $false
            }
            continue
        }

        # Checking a large game can take a long time without logging anything, so look at disk activity too
        if (($now - $ioChecked).TotalSeconds -ge 15) {
            $newBytes = Get-SteamIoBytes
            if ([math]::Abs($newBytes - $ioBytes) -ge 1MB) { $lastProgress = $now }
            $ioBytes = $newBytes
            $ioChecked = $now
        }
        $stalled = ($now - $lastProgress).TotalMinutes -ge $TimeoutMinutes
        $tooLong = ($now - $began).TotalHours -ge $maxHoursPerGame

        if (-not $started) {
            # Steam ignores the request while it is updating the game, so wait for that, then ask again
            if (Test-GameUpdating $id) {
                if ($stalled -or $tooLong) { return New-Result 'Failed' 'Steam was still updating it' }
                $wasUpdating = $true
                continue
            }
            if ($wasUpdating) {
                Start-Process "steam://validate/$id"
                $wasUpdating = $false
                $askedAgain = $false
                $requested = $now
                continue
            }

            $waited = ($now - $requested).TotalSeconds
            if ($waited -ge $startSeconds) { return New-Result 'NotStarted' "Steam didn't start validating it" }
            if ($waited -ge ($startSeconds / 2) -and -not $askedAgain) {
                Start-Process "steam://validate/$id"
                $askedAgain = $true
            }
            continue
        }

        if ($stalled) { return New-Result 'Failed' "no progress for $TimeoutMinutes minutes" }
        if ($tooLong) { return New-Result 'Failed' "not finished after $maxHoursPerGame hours" }
    }
}

# Validate each game in turn. Outputs an object with an Event for each step, so the caller can show progress:
#   WaitingForSteam
#   Started   (Game)
#   Finished  (Game, Status, Detail)
#   NotSaved  (Detail)
#   Stopped   (Detail) - ended early
function Invoke-ValidationRun {
    param([object[]]$Games, [switch]$Reset)

    $ConfirmPreference = 'None' # The user has already confirmed
    function New-Event($Name, $Game, $Status, $Detail) {
        [PSCustomObject]@{ Event = $Name; Game = $Game; Status = $Status; Detail = $Detail }
    }

    # The app and the command line would interrupt each other's validations. Windows removes this name when the run ends
    $isOnlyRun = $false
    $runMutex = New-Object Threading.Mutex $false, 'Swi7chb1ade.BulkSteamValidator.Run', ([ref]$isOnlyRun)
    try {
        if ($isOnlyRun) { Invoke-GameList $Games -Reset:$Reset }
        else { New-Event 'Stopped' -Detail 'Bulk Steam Validator is already validating games. Wait for it to finish, then try again' }
    }
    finally { $runMutex.Dispose() }
}

# Does the work of Invoke-ValidationRun
function Invoke-GameList {
    param([object[]]$Games, [switch]$Reset)

    # Find out now, not after the first game, if progress can't be saved
    try { Initialize-IdList $validatedFile }
    catch { return New-Event 'Stopped' -Detail "Can't write to $validatedFile. Check that it isn't read-only or open in another program" }

    if (-not (Test-SteamReady)) {
        New-Event 'WaitingForSteam'
        if (-not (Wait-SteamReady)) {
            return New-Event 'Stopped' -Detail 'Steam is not signed in. Sign in to Steam, then try again'
        }
    }

    # When validating again, forget the old results first, so games that aren't reached or fail are tried again next time
    try {
        if ($Reset) { [IO.File]::WriteAllText($validatedFile, '') }
        else { Remove-ListedGame $validatedFile $Games }
    }
    catch { return New-Event 'Stopped' -Detail "Can't update $validatedFile. Close any other program that is using it, then try again" }

    $script:unsavedGames = ''
    $notStarted = @() # Games in a row that Steam didn't start
    $stopReason = $null

    foreach ($game in $Games) {
        New-Event 'Started' $game

        if ((Get-SteamRegistryValue -SubKey "\Apps\$($game.Id)" -Name 'Running') -eq 1) {
            $result = [PSCustomObject]@{ Status = 'Running'; Detail = 'the game is running' }
        }
        else { $result = Invoke-SteamValidation $game }

        if ($result.Status -eq 'Validated') {
            # Only recorded once Steam confirms it, so an interrupted game is validated again next time
            $script:unsavedGames += "$($game.Id) # $($game.Name)`r`n"
            Save-ValidatedGame
        }
        New-Event 'Finished' $game $result.Status $result.Detail

        if ($result.Status -eq 'SteamClosed') {
            $stopReason = 'Steam closed'
            break
        }
        if ($result.Status -eq 'NotStarted') { $notStarted += $game.Name } else { $notStarted = @() }
        if ($notStarted.Count -ge $maxStartFailures) {
            $stopReason = "Steam didn't start validating $maxStartFailures games in a row: $($notStarted -join ', '). " +
                'Check that Steam is open, signed in and not in Big Picture mode. If it keeps happening with the same games, blacklist them'
            break
        }
    }

    Save-ValidatedGame
    if ($script:unsavedGames) {
        New-Event 'NotSaved' -Detail "Couldn't save these to $validatedFile, so they will be validated again next time:`r`n$($script:unsavedGames.TrimEnd())"
    }
    if ($stopReason) { New-Event 'Stopped' -Detail $stopReason }
}
