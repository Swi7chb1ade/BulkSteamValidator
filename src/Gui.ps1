# The app window. BulkSteamValidator.exe contains this script and the other files in this folder, and runs it.
# To run it without building the exe: powershell -STA -ExecutionPolicy Bypass -File src\Gui.ps1

param(
    [string]$AppDir,        # The folder the app is in
    [hashtable]$AppFiles    # The contents of the files built into the exe, by name
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$appName = 'Bulk Steam Validator'
$appVersion = '1.2.0'
$projectUrl = 'https://github.com/Swi7chb1ade/BulkSteamValidator'

function Show-Message {
    param([string]$Text, [string]$Buttons = 'OK', [string]$Icon = 'Warning')

    if ($window -and $window.IsVisible) {
        # Belongs to the editor if it's open, or it could be used behind the message
        $owner = @($window.OwnedWindows | Where-Object { $_.IsVisible }) + $window | Select-Object -First 1
        [Windows.MessageBox]::Show($owner, $Text, $appName, $Buttons, $Icon)
    }
    else { [Windows.MessageBox]::Show($Text, $appName, $Buttons, $Icon) }
}

# There is no console to show errors in, so use a message box
trap {
    [void](Show-Message "Something went wrong:`r`n`r`n$_" -Icon Error)
    if ($AppFiles) { $AppFiles['Failed'] = $true } # Tells the exe to return an error code
    exit 1
}

if (-not $AppFiles) {
    $AppDir = Split-Path $PSScriptRoot -Parent
    $AppFiles = @{}
    foreach ($name in 'Core.ps1', 'MainWindow.xaml', 'BlacklistWindow.xaml', 'Types.cs', 'app.ico') { $AppFiles[$name] = [IO.File]::ReadAllBytes("$PSScriptRoot\$name") }
}

function Get-AppText {
    param([string]$Name)

    (New-Object IO.StreamReader (New-Object IO.MemoryStream (, $AppFiles[$Name]))).ReadToEnd()
}

# Two windows would interrupt each other's validations, so only allow one
$isFirst = $false
$mutex = New-Object Threading.Mutex $true, 'Swi7chb1ade.BulkSteamValidator', ([ref]$isFirst)
if (-not $isFirst) {
    [void](Show-Message "$appName is already open." -Icon Information)
    exit
}

$coreScript = Get-AppText 'Core.ps1'
. ([scriptblock]::Create($coreScript))

# These are already compiled into the exe
if (-not ('GameRow' -as [type])) { Add-Type -TypeDefinition (Get-AppText 'Types.cs') }

Initialize-DataDir $AppDir

# Give the app its own taskbar button, instead of sharing PowerShell's
[void][NativeWindow]::SetCurrentProcessExplicitAppUserModelID('Swi7chb1ade.BulkSteamValidator')

#region Window and colours

function Import-Xaml {
    param([string]$Text)

    [Windows.Markup.XamlReader]::Parse($Text)
}

# Use the same light or dark mode as Windows apps
function Set-WindowTheme {
    param([Windows.Window]$Target)

    foreach ($name in $colours.Keys) {
        $brush = if ($colours[$name] -is [string]) { [Windows.Media.BrushConverter]::new().ConvertFromString($colours[$name]) }
        else { $colours[$name] }
        $Target.Resources[$name] = $brush
    }
    $Target.Icon = $iconImage
    $Target.add_SourceInitialized({
        param($source)
        $dark = [int]$isDark
        $handle = (New-Object Windows.Interop.WindowInteropHelper $source).Handle
        [void][NativeWindow]::DwmSetWindowAttribute($handle, 20, [ref]$dark, 4) # 20 = dark title bar
    })
}

$personalize = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$isDark = (Get-ItemProperty -LiteralPath $personalize -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme -eq 0

if ([Windows.SystemParameters]::HighContrast) {
    $system = [Windows.SystemColors]
    $colours = @{
        WindowBrush = $system::WindowBrush; CardBrush = $system::WindowBrush; ControlBrush = $system::WindowBrush
        HoverBrush = $system::WindowBrush; StrokeBrush = $system::WindowTextBrush; TextBrush = $system::WindowTextBrush
        MutedBrush = $system::WindowTextBrush; AccentBrush = $system::HighlightBrush; OnAccentBrush = $system::HighlightTextBrush
        GoodBrush = $system::WindowTextBrush; WarnBrush = $system::WindowTextBrush
    }
}
elseif ($isDark) {
    $colours = @{
        WindowBrush = '#202020'; CardBrush = '#2B2B2B'; ControlBrush = '#373737'; HoverBrush = '#3D3D3D'; StrokeBrush = '#454545'
        TextBrush = '#FFFFFF'; MutedBrush = '#B4B4B4'; AccentBrush = '#4CC2FF'; OnAccentBrush = '#000000'
        GoodBrush = '#6CCB5F'; WarnBrush = '#FFC44D'
    }
}
else {
    $colours = @{
        WindowBrush = '#F3F3F3'; CardBrush = '#FFFFFF'; ControlBrush = '#FBFBFB'; HoverBrush = '#F0F0F0'; StrokeBrush = '#D9D9D9'
        TextBrush = '#1B1B1B'; MutedBrush = '#5F5F5F'; AccentBrush = '#0067C0'; OnAccentBrush = '#FFFFFF'
        GoodBrush = '#0F7B0F'; WarnBrush = '#8A5100'
    }
}

$iconStream = New-Object IO.MemoryStream (, $AppFiles['app.ico'])
$iconImage = [Windows.Media.Imaging.BitmapFrame]::Create($iconStream, 'None', 'OnLoad')
$logoImage = $iconImage.Decoder.Frames | Sort-Object PixelWidth | Select-Object -Last 1

$window = Import-Xaml (Get-AppText 'MainWindow.xaml')
Set-WindowTheme $window

$controls = 'Taskbar', 'AboutButton', 'Notice', 'NoticeText', 'FindSteamButton', 'Toolbar', 'SelectAll', 'SearchBox', 'SearchHint', 'EditButton',
    'StatusPanel', 'ProgressTrack', 'Progress', 'StatusTitle', 'StatusDetail', 'StartButton', 'StopButton', 'GameList', 'EmptyText'
foreach ($name in $controls) { Set-Variable -Name $name -Value $window.FindName($name) }

# Fit small or scaled screens, or the title bar or buttons would be out of reach
function Limit-WindowSize {
    param([Windows.Window]$Target)

    $screen = [Windows.SystemParameters]::WorkArea
    $Target.MinWidth = [math]::Min($Target.MinWidth, $screen.Width)
    $Target.MinHeight = [math]::Min($Target.MinHeight, $screen.Height)
    $Target.Width = [math]::Min($Target.Width, $screen.Width)
    $Target.Height = [math]::Min($Target.Height, $screen.Height)
}

#endregion

#region Game list

$rows = New-Object 'System.Collections.ObjectModel.ObservableCollection[GameRow]'
$rowById = @{}
$imageQueue = New-Object 'System.Collections.Generic.Queue[GameRow]'
$run = $null # The validation in progress
$pressedRow = $null # The game the mouse button went down on
$buttonsSwapped = $null # Time since Validate and Stop last changed places
$tickChangesSeen = 0
$settingSelectAll = $false # True while the script itself changes the select all box

function Format-Count {
    param([int]$Count)

    if ($Count -eq 1) { '1 game' } else { "$Count games" }
}

# Find the games and fill the list
function Update-GameList {
    $rows.Clear()
    $rowById.Clear()
    $imageQueue.Clear()
    $Notice.Visibility = 'Collapsed'
    $FindSteamButton.Visibility = 'Collapsed'
    $EmptyText.Visibility = 'Collapsed'
    $Toolbar.Visibility = if ($SteamDir) { 'Visible' } else { 'Collapsed' }

    if (-not $SteamDir) {
        $NoticeText.Text = "Steam wasn't found on this PC."
        $FindSteamButton.Visibility = 'Visible'
        $Notice.Visibility = 'Visible'
        Update-Selection
        return
    }

    # Problems such as an unplugged drive come back as warnings (stream 3)
    $found = @(& {
        $blacklistedIds = Get-IdSet $blacklistFile
        $validatedIds = Get-IdSet $validatedFile
        foreach ($game in Find-SteamGame @(Get-SteamLibraryPath)) {
            $row = [GameRow]@{ Id = $game.Id; Name = $game.Name; Game = $game }
            if ($blacklistedIds -contains $game.Id) { $row.SetState('Blacklisted', '') }
            elseif (-not $game.Installed) { $row.SetState('NotInstalled', '') }
            elseif ($validatedIds -contains $game.Id) { $row.SetState('Validated', '') }
            else { $row.IsChecked = $true }
            $row
        }
    } 3>&1)

    $warnings = @()
    foreach ($item in $found) {
        if ($item -is [GameRow]) {
            $rows.Add($item)
            $rowById[$item.Id] = $item
            $imageQueue.Enqueue($item)
        }
        else { $warnings += "$item" }
    }
    if ($warnings) {
        $NoticeText.Text = $warnings -join "`r`n"
        $Notice.Visibility = 'Visible'
    }
    if ($rows.Count -eq 0) {
        $EmptyText.Text = 'No installed games found.'
        $EmptyText.Visibility = 'Visible'
    }
    Update-Selection
}

# Update the tick box, count and start button to match the ticked games
function Update-Selection {
    $script:tickChangesSeen = [GameRow]::TickChanges
    $ticked = @($rows | Where-Object { $_.IsChecked }).Count
    $shown = @($GameList.Items | Where-Object { $_.CanSelect })
    $shownTicked = @($shown | Where-Object { $_.IsChecked }).Count

    $SelectAll.IsEnabled = $shown.Count -gt 0
    $script:settingSelectAll = $true
    $SelectAll.IsChecked = if ($shownTicked -eq 0) { $false } elseif ($shownTicked -eq $shown.Count) { $true } else { $null }
    $script:settingSelectAll = $false
    $SelectAll.Content = "$ticked of $($rows.Count) selected"
    [Windows.Automation.AutomationProperties]::SetName($SelectAll, "Select all, $ticked of $($rows.Count) selected")

    $StartButton.Content = if ($ticked) { "Validate $(Format-Count $ticked)" } else { 'Choose games to validate' }
    $StartButton.IsEnabled = $ticked -gt 0
}

function Switch-Row {
    param([GameRow]$Row)

    if ($Row -and $Row.CanSelect) {
        $Row.IsChecked = -not $Row.IsChecked
        Update-Selection
    }
}

# Match the list to the blacklist file
function Update-BlacklistedRow {
    $blacklistedIds = Get-IdSet $blacklistFile
    $validatedIds = Get-IdSet $validatedFile
    foreach ($row in $rows) {
        if ($blacklistedIds.Contains($row.Id)) {
            if ($row.State -ne 'Blacklisted') { $row.SetState('Blacklisted', '') }
        }
        elseif ($row.State -eq 'Blacklisted') {
            $row.SetState($(if (-not $row.Game.Installed) { 'NotInstalled' } elseif ($validatedIds.Contains($row.Id)) { 'Validated' } else { 'New' }), '')
        }
    }
    Update-Selection
}

function Switch-Blacklist {
    param([GameRow]$Row)

    if (-not $Row -or -not $Row.CanBlacklist) { return }
    try {
        if ($Row.State -eq 'Blacklisted') { Remove-ListedGame $blacklistFile $Row.Game }
        else { Add-ListedGame $blacklistFile $Row.Game }
        Update-BlacklistedRow
    }
    catch { [void](Show-Message "Couldn't update the blacklist:`r`n`r`n$($_.Exception.Message)") }
}

# Load a few pictures at a time from Steam's own cache, so the window stays responsive
function Read-NextImage {
    for ($i = 0; $i -lt 4 -and $imageQueue.Count; $i++) {
        $row = $imageQueue.Dequeue()
        $folder = "$SteamDir\appcache\librarycache\$($row.Id)"
        if (-not (Test-Path -LiteralPath $folder)) { continue }
        try {
            $file = Get-ChildItem -LiteralPath $folder -Filter '*header*.jpg' -File -Recurse | Select-Object -First 1
            if (-not $file) { continue }
            $image = New-Object Windows.Media.Imaging.BitmapImage
            $image.BeginInit()
            $image.CacheOption = 'OnLoad'
            $image.DecodePixelWidth = 172
            $image.UriSource = [Uri]$file.FullName
            $image.EndInit()
            $image.Freeze()
            $row.Image = $image
        }
        catch { continue } # The picture is only decoration
    }
}

# Find the game that a click or key press belongs to, and whether it was on the blacklist button
function Get-EventTarget {
    param($Source)

    $onButton = $false
    while ($Source -and $Source -isnot [Windows.Controls.ListBoxItem]) {
        if ($Source -is [Windows.Controls.Button]) { $onButton = $true }
        $Source = if ($Source -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($Source) }
        else { [Windows.LogicalTreeHelper]::GetParent($Source) }
    }
    [PSCustomObject]@{ Row = $(if ($Source) { $Source.DataContext }); OnButton = $onButton }
}

#endregion

#region Validation

# Show the status, and have screen readers announce it
function Set-Status {
    param([string]$Title, [string]$Detail)

    $StatusTitle.Text = $Title
    $StatusDetail.Text = $Detail
    [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($StatusTitle).RaiseAutomationEvent('LiveRegionChanged')
}

function Start-Run {
    if ($run) { return }

    # The blacklist may have been edited since the window opened
    try { Update-BlacklistedRow }
    catch {
        [void](Show-Message "Couldn't read the blacklist:`r`n`r`n$($_.Exception.Message)")
        return
    }
    $chosen = @($rows | Where-Object { $_.IsChecked })
    if (-not $chosen) { return }

    foreach ($row in $rows) { $row.Locked = $true }
    foreach ($row in $chosen) { $row.SetState('Waiting', '') }

    # Validate in the background, so the window keeps working
    $shell = [PowerShell]::Create()
    [void]$shell.AddScript({
        param($CoreScript, $SteamDir, $Games, $TimeoutMinutes)
        $ErrorActionPreference = 'Stop'
        . ([scriptblock]::Create($CoreScript))
        Set-SteamDir $SteamDir
        Invoke-ValidationRun $Games
    }).AddArgument($coreScript).AddArgument($SteamDir).AddArgument(@($chosen | ForEach-Object { $_.Game })).AddArgument(30)

    $output = New-Object 'System.Management.Automation.PSDataCollection[psobject]'
    $inputData = New-Object 'System.Management.Automation.PSDataCollection[psobject]'
    $inputData.Complete()
    $script:run = @{
        Shell = $shell; Output = $output; Chosen = $chosen; Total = $chosen.Count; Done = 0; Validated = 0
        Row = $null; RowStarted = $null; Problem = $null; NotSaved = $null; Refused = 0; Stopping = $false; HadFocus = $false
        Handle = $shell.BeginInvoke($inputData, $output)
    }

    $SelectAll.IsEnabled = $false
    $EditButton.IsEnabled = $false
    $script:buttonsSwapped = [Diagnostics.Stopwatch]::StartNew()
    $hadFocus = $StartButton.IsKeyboardFocused
    $StartButton.Visibility = 'Collapsed'
    $StopButton.Visibility = 'Visible'
    $StopButton.IsEnabled = $true
    if ($hadFocus) { [void]$StopButton.Focus() }
    $StopButton.Content = 'Stop'
    $ProgressTrack.Visibility = 'Visible'
    $StatusPanel.Visibility = 'Visible'
    $Progress.Value = 0
    Set-Status 'Starting' ''
    $Taskbar.ProgressState = 'Normal'
    $Taskbar.ProgressValue = 0
}

# Handle everything the background validation has reported since last time
function Update-Run {
    foreach ($step in $run.Output.ReadAll()) {
        $row = if ($step.Game) { $rowById[$step.Game.Id] }
        switch ($step.Event) {
            'WaitingForSteam' {
                Set-Status 'Waiting for Steam' "Sign in to Steam if it asks. This waits up to $signInMinutes minutes."
            }
            'Started' {
                $run.Row = $row
                $run.RowStarted = [DateTime]::UtcNow
                $row.SetState('Working', '')
                $GameList.ScrollIntoView($row)
                Set-Status "Validating $($row.Name)" "Game $($run.Done + 1) of $($run.Total)"
            }
            'Finished' {
                $run.Row = $null
                $run.Done++
                $detail = $step.Detail.Substring(0, 1).ToUpper() + $step.Detail.Substring(1)
                if ($step.Status -eq 'Validated') {
                    $run.Validated++
                    $row.SetState('Validated', "Validated. $detail")
                    $row.IsChecked = $false
                }
                elseif ($step.Status -eq 'Refused') {
                    $run.Refused++
                    $row.SetState('Skipped', "Not validated. $detail")
                    $row.IsChecked = $false
                }
                else { $row.SetState('Failed', "Not validated. $detail") }
                $Progress.Value = $run.Done / $run.Total
                $Taskbar.ProgressValue = $Progress.Value
            }
            'Stopped' { $run.Problem = $step.Detail }
            'NotSaved' { $run.NotSaved = $step.Detail }
        }
    }

    if ($run.Row -and -not $run.Stopping) {
        $minutes = [math]::Floor(([DateTime]::UtcNow - $run.RowStarted).TotalMinutes)
        $time = if ($minutes -ge 1) { ", $minutes min so far" } else { '' }
        $StatusDetail.Text = "Game $($run.Done + 1) of $($run.Total)$time"
    }

    if ($run.Handle.IsCompleted -and $run.Output.Count -eq 0) { Complete-Run }
}

function Complete-Run {
    $finished = $run
    $interrupted = $finished.Row
    try { $finished.Shell.EndInvoke($finished.Handle) }
    catch {
        if (-not $finished.Stopping) { $finished.Problem = $_.Exception.GetBaseException().Message }
    }
    $finished.Shell.Dispose()
    $script:run = $null

    $validatedIds = try { Get-IdSet $validatedFile } catch { @() }
    foreach ($row in $finished.Chosen) {
        if ($row.State -notin 'Waiting', 'Working') { continue }
        $row.SetState($(if ($validatedIds -contains $row.Id) { 'Validated' } else { 'New' }), '')
    }
    foreach ($row in $rows) { $row.Locked = $false }

    $summary = "Validated $($finished.Validated) of $(Format-Count $finished.Total)."
    $left = $finished.Total - $finished.Validated - $finished.Refused
    if ($finished.Problem) {
        $title = 'Stopped early'
        $detail = "$($finished.Problem.TrimEnd('.')).`r`n$summary"
    }
    elseif ($finished.Stopping) {
        $title = 'Stopped'
        $detail = if ($interrupted) { "$summary Steam may still finish checking $($interrupted.Name)." } else { $summary }
    }
    elseif ($left) {
        $title = $summary.TrimEnd('.')
        $detail = "The list shows what went wrong. $(if ($left -eq 1) { 'That game is' } else { 'Those games are' }) still ticked, so you can try again."
    }
    else {
        $title = "Validated $(Format-Count $finished.Validated)"
        $detail = if ($finished.Refused) { "Steam doesn't validate $(Format-Count $finished.Refused) you chose. The list shows which." } else { 'All done.' }
    }
    if ($finished.NotSaved) { $detail += "`r`n$($finished.NotSaved)" }
    Set-Status $title $detail

    $ProgressTrack.Visibility = 'Collapsed'
    $Taskbar.ProgressState = 'None'
    $script:buttonsSwapped = [Diagnostics.Stopwatch]::StartNew()
    $hadFocus = $StopButton.IsKeyboardFocused -or $finished.HadFocus
    $StopButton.Visibility = 'Collapsed'
    $StartButton.Visibility = 'Visible'
    $EditButton.IsEnabled = $true
    Update-Selection
    if ($hadFocus) { [void]$(if ($StartButton.IsEnabled) { $StartButton.Focus() } else { $GameList.Focus() }) }
}

# Stop waiting for Steam. The current game isn't recorded, so it is validated again next time
function Stop-Run {
    if (-not $run -or $run.Stopping) { return }
    $run.Stopping = $true
    $run.HadFocus = $StopButton.IsKeyboardFocused
    $StopButton.IsEnabled = $false
    $StopButton.Content = 'Stopping'
    [void]$run.Shell.BeginStop($null, $null)
}

#endregion

# Save the text in the editor. Returns false if it wasn't saved, for example because a line isn't an AppID
function Save-Blacklist {
    $text = $BlacklistBox.Text
    $lines = [regex]::Split($text, $lineBreak)
    $breaks = [regex]::Matches($text, $lineBreak)
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*([0-9]+\s*)?(#.*)?$') { continue }
        $quote = $lines[$i].Trim()
        if ($quote.Length -gt 40) { $quote = $quote.Substring(0, 40) + '...' }
        $BlacklistError.Text = "Line $($i + 1) isn't an AppID: $quote"
        $BlacklistError.Visibility = 'Visible'
        $BlacklistBox.Select($(if ($i) { $breaks[$i - 1].Index + $breaks[$i - 1].Length } else { 0 }), $lines[$i].Length)
        [void]$BlacklistBox.Focus()
        $BlacklistBox.ScrollToLine($BlacklistBox.GetLineIndexFromCharacterIndex($BlacklistBox.SelectionStart))
        # Have screen readers announce it
        [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($BlacklistError).RaiseAutomationEvent('LiveRegionChanged')
        return $false
    }
    $BlacklistError.Visibility = 'Collapsed'

    if ((Get-BlacklistText) -cne $blacklistOpened) {
        $answer = Show-Message "The blacklist was changed by something else while you were editing it.`r`n`r`nReplace those changes with yours?" -Buttons YesNo
        if ($answer -ne 'Yes') { return $false }
    }

    Write-ListLine $blacklistFile $lines
    return $true
}

function Get-BlacklistText {
    if (Test-Path -LiteralPath $blacklistFile) { @(Read-ListLine $blacklistFile) -join "`r`n" } else { '' }
}

function Show-BlacklistEditor {
    try { $script:blacklistOpened = Get-BlacklistText }
    catch {
        [void](Show-Message "Couldn't read the blacklist:`r`n`r`n$($_.Exception.Message)")
        return
    }

    $editor = Import-Xaml (Get-AppText 'BlacklistWindow.xaml')
    $editor.Resources.MergedDictionaries.Add($window.Resources) # The same look as the main window
    Set-WindowTheme $editor
    $editor.Owner = $window
    $script:BlacklistBox = $editor.FindName('BlacklistBox')
    $script:BlacklistError = $editor.FindName('BlacklistError')
    $BlacklistBox.Text = $blacklistOpened
    Limit-WindowSize $editor
    $editor.FindName('SaveButton').add_Click({
        param($source)
        try { if (Save-Blacklist) { [Windows.Window]::GetWindow($source).DialogResult = $true } }
        catch { [void](Show-Message "Couldn't save the blacklist:`r`n`r`n$($_.Exception.Message)") }
    })
    [void]$BlacklistBox.Focus()
    if (-not $editor.ShowDialog()) { return }

    # Every line is now an AppID or a note, so warnings about the old ones no longer apply
    $NoticeText.Text = @($NoticeText.Text -split "`r`n" | Where-Object { $_ -notlike '*validationBlacklist.txt*' }) -join "`r`n"
    if (-not $NoticeText.Text) { $Notice.Visibility = 'Collapsed' }
    try { Update-BlacklistedRow } catch { [void](Show-Message "Couldn't read the blacklist:`r`n`r`n$($_.Exception.Message)") }
}

function Show-About {
    $about = Import-Xaml @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="About" Width="380" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" UseLayoutRounding="True"
        Background="{DynamicResource WindowBrush}" Foreground="{DynamicResource TextBrush}">
    <Window.Resources>
        <Style TargetType="Hyperlink"><Setter Property="Foreground" Value="{DynamicResource AccentBrush}" /></Style>
    </Window.Resources>
    <StackPanel Margin="28,20,28,28">
        <Image x:Name="Logo" Width="56" Height="56" HorizontalAlignment="Left" RenderOptions.BitmapScalingMode="HighQuality" />
        <TextBlock Text="$appName" FontSize="20" FontWeight="SemiBold" Margin="0,14,0,0" />
        <TextBlock Text="Version $appVersion" Margin="0,2,0,0" Foreground="{DynamicResource MutedBrush}" />
        <TextBlock Text="Checks the files of your installed Steam games, one after another." Margin="0,14,0,0" TextWrapping="Wrap" />
        <TextBlock Margin="0,16,0,0"><Hyperlink NavigateUri="$projectUrl">View on GitHub</Hyperlink></TextBlock>
        <TextBlock Margin="0,8,0,0"><Hyperlink NavigateUri="$projectUrl/blob/main/CHANGELOG.md">Change notes</Hyperlink></TextBlock>
        <TextBlock Margin="0,8,0,0"><Hyperlink NavigateUri="$projectUrl/issues">Report a problem</Hyperlink></TextBlock>
        <TextBlock Margin="0,8,0,0"><Hyperlink NavigateUri="$projectUrl/blob/main/LICENSE">License: Unlicense (public domain)</Hyperlink></TextBlock>
        <TextBlock Text="Not affiliated with or endorsed by Valve." Margin="0,18,0,0" FontSize="12" Foreground="{DynamicResource MutedBrush}" />
        <Button x:Name="CloseButton" Content="Close" MinWidth="88" Margin="0,20,0,0" HorizontalAlignment="Right" IsCancel="True" IsDefault="True" />
    </StackPanel>
</Window>
"@
    Set-WindowTheme $about
    $about.Owner = $window
    $about.FindName('Logo').Source = $logoImage
    $about.FindName('CloseButton').Style = $window.FindResource([Windows.Controls.Button])
    $about.AddHandler([Windows.Documents.Hyperlink]::RequestNavigateEvent, [Windows.Navigation.RequestNavigateEventHandler] {
        param($source, $e)
        Start-Process $e.Uri.AbsoluteUri
        $e.Handled = $true
    })
    [void]$about.ShowDialog()
}

#region Events

$AboutButton.add_Click({ Show-About })
$EditButton.add_Click({ Show-BlacklistEditor })
# Validate and Stop share the same place, so ignore the second click of a double-click
function Test-DoubleClick { $buttonsSwapped -and $buttonsSwapped.ElapsedMilliseconds -lt 600 }
$StartButton.add_Click({ if (-not (Test-DoubleClick)) { Start-Run } })
$StopButton.add_Click({ if (-not (Test-DoubleClick)) { Stop-Run } })

$FindSteamButton.add_Click({
    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Title = 'Find steam.exe'
    $dialog.Filter = 'Steam|steam.exe'
    if ($dialog.ShowDialog($window)) {
        Set-SteamDir (Resolve-SteamDir $dialog.FileName)
        Update-GameList
    }
})

# These events also fire for screen readers, unlike Click
$selectAllChanged = {
    if ($settingSelectAll) { return }
    # The box has already changed by now, so work out what to do from the games instead
    $shown = @($GameList.Items | Where-Object { $_.CanSelect })
    $tick = @($shown | Where-Object { -not $_.IsChecked }).Count -gt 0
    foreach ($row in $shown) { $row.IsChecked = $tick }
    Update-Selection
}
$SelectAll.add_Checked($selectAllChanged)
$SelectAll.add_Unchecked($selectAllChanged)

$SearchBox.add_TextChanged({
    $SearchHint.Visibility = if ($SearchBox.Text) { 'Collapsed' } else { 'Visible' }
    $view.Refresh()
    if ($rows.Count) {
        $EmptyText.Text = 'No games match your search.'
        $EmptyText.Visibility = if ($GameList.Items.Count) { 'Collapsed' } else { 'Visible' }
    }
    if (-not $run) { Update-Selection }
})

# Only count a click if the button goes down and up on the same game. Maximising the window by
# double-clicking its title bar, for example, sends just the second half to whatever is under the mouse
$GameList.add_PreviewMouseLeftButtonDown({
    param($source, $e)
    $target = Get-EventTarget $e.OriginalSource
    $script:pressedRow = if (-not $target.OnButton) { $target.Row }
})
$window.add_PreviewMouseLeftButtonUp({
    param($source, $e)
    $pressed = $pressedRow
    $script:pressedRow = $null
    if (-not $pressed) { return }
    $target = Get-EventTarget $e.OriginalSource
    if (-not $target.OnButton -and $target.Row -eq $pressed) { Switch-Row $pressed }
})
$GameList.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler] {
    param($source, $e)
    if ($e.OriginalSource.Tag -eq 'Blacklist') { Switch-Blacklist $e.OriginalSource.DataContext }
})
$GameList.add_PreviewKeyDown({
    param($source, $e)
    if ($e.Key -ne 'Space') { return }
    $target = Get-EventTarget $e.OriginalSource
    if (-not $target.OnButton) {
        Switch-Row $target.Row
        $e.Handled = $true
    }
})

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(200)
$timer.add_Tick({
    if ($imageQueue.Count) { Read-NextImage }
    if ($run) { Update-Run }
    elseif ($tickChangesSeen -ne [GameRow]::TickChanges) { Update-Selection }
})

$window.add_Closing({
    param($source, $e)
    if (-not $run) { return }
    $answer = Show-Message "A game is still being validated. Close anyway?`r`n`r`nIt will be validated again next time." -Buttons YesNo -Icon Question
    if ($answer -ne 'Yes') { $e.Cancel = $true }
    elseif ($run) { $run.Shell.Stop() }
})

# Keep the window open if something unexpected goes wrong
$window.Dispatcher.add_UnhandledException({
    param($source, $e)
    $e.Handled = $true
    [void](Show-Message "Something went wrong:`r`n`r`n$($e.Exception.GetBaseException().Message)" -Icon Error)
})

#endregion

$GameList.ItemsSource = $rows
$view = [Windows.Data.CollectionViewSource]::GetDefaultView($rows)
$view.Filter = [Predicate[object]] {
    param($row)
    $row.Name.IndexOf($SearchBox.Text.Trim(), [StringComparison]::CurrentCultureIgnoreCase) -ge 0
}

$foundDir = Find-SteamDir
if ($foundDir) { Set-SteamDir $foundDir }
Update-GameList

# Open in the middle of the main screen
Limit-WindowSize $window
$screen = [Windows.SystemParameters]::WorkArea
$window.Left = $screen.Left + ($screen.Width - $window.Width) / 2
$window.Top = $screen.Top + ($screen.Height - $window.Height) / 2

$timer.Start()
[void]$window.ShowDialog()
$timer.Stop()
$mutex.Dispose()
