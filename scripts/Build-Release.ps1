# Builds BulkSteamValidator.exe, with every file the app needs inside it.
# It uses the C# compiler that is part of Windows, so there is nothing to install.
param(
    [string]$OutDir = "$(Split-Path $PSScriptRoot)\publish"
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$framework = "$env:windir\Microsoft.NET\Framework64\v4.0.30319"
$powerShellDll = Get-ChildItem "$env:windir\Microsoft.NET\assembly\GAC_MSIL\System.Management.Automation\*\System.Management.Automation.dll" |
    Select-Object -First 1

$version = [regex]::Match([IO.File]::ReadAllText("$root\src\Gui.ps1"), "\`$appVersion = '([\d.]+)'").Groups[1].Value
if (-not $version) { throw 'No version found in src\Gui.ps1' }

$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
[void][IO.Directory]::CreateDirectory($OutDir)
$exe = "$OutDir\BulkSteamValidator.exe"
$infoFile = [IO.Path]::GetTempFileName()
Push-Location -LiteralPath $root # The compiler can't handle some folder names, so give it paths from here
try {
    [IO.File]::WriteAllText($infoFile, @"
using System.Reflection;
[assembly: AssemblyTitle("Bulk Steam Validator")]
[assembly: AssemblyProduct("Bulk Steam Validator")]
[assembly: AssemblyCompany("Swi7chb1ade")]
[assembly: AssemblyVersion("$version")]
[assembly: AssemblyFileVersion("$version")]
[assembly: AssemblyInformationalVersion("$version")]
[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.8")]
"@)

    $arguments = @(
        '/nologo', '/target:winexe', '/platform:anycpu', '/optimize+', '/warnaserror+', '/codepage:65001', "/out:$exe"
        '/win32icon:src\app.ico', '/win32manifest:src\app.manifest'
        "/reference:$($powerShellDll.FullName)", "/reference:$framework\WPF\PresentationFramework.dll"
        "/reference:$framework\WPF\PresentationCore.dll", "/reference:$framework\WPF\WindowsBase.dll", "/reference:$framework\System.Xaml.dll"
        foreach ($name in 'Gui.ps1', 'Core.ps1', 'MainWindow.xaml', 'app.ico') { "/resource:src\$name,$name" }
        '/resource:validationBlacklist.txt,validationBlacklist.txt'
        'src\Program.cs', 'src\Types.cs', $infoFile
    )
    & "$framework\csc.exe" $arguments
    if ($LASTEXITCODE) { throw 'Building the exe failed' }
}
finally {
    Pop-Location
    [IO.File]::Delete($infoFile)
}

Write-Host "Built $exe, version $version ($([math]::Round((Get-Item -LiteralPath $exe).Length / 1KB)) KB)"
