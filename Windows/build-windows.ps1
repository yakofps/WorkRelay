$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $compiler)) { throw 'The Windows x64 .NET Framework C# compiler is required.' }
& $compiler /nologo /target:winexe /platform:x64 /optimize+ /reference:System.dll /reference:System.Core.dll /reference:System.Drawing.dll /reference:System.Windows.Forms.dll /out:WorkRelay.exe /win32icon:WorkRelay.ico /resource:WorkRelay-Mark.png,WorkRelay.Mark.png WorkRelay.cs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }