@echo off
rem Builds Dashboard Widget with the C# compiler that comes with Windows, installs it for you only (no admin rights
rem needed), adds Start menu and desktop shortcuts, and opens it. Run it again to update.
setlocal
set "NET=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319"
if not exist "%NET%\csc.exe" set "NET=%WINDIR%\Microsoft.NET\Framework\v4.0.30319"
if not exist "%NET%\csc.exe" (
  echo This needs .NET Framework 4.8, which normally comes with Windows 10 and 11.
  goto failed
)
set "APP=%LOCALAPPDATA%\Programs\Dashboard Widget"
if not exist "%APP%" mkdir "%APP%"

echo Building...
"%NET%\csc.exe" /nologo /codepage:65001 /optimize+ /target:winexe /out:"%APP%\new.exe" /win32icon:"%~dp0AppIcon.ico" /lib:"%NET%\WPF" ^
  /r:PresentationFramework.dll /r:PresentationCore.dll /r:WindowsBase.dll /r:"%NET%\System.Xaml.dll" /r:UIAutomationTypes.dll ^
  /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Management.dll /r:System.Web.Extensions.dll "%~dp0Widget.cs"
if errorlevel 1 goto failed

taskkill /f /im "Dashboard Widget.exe" >nul 2>&1 && ping -n 2 127.0.0.1 >nul
move /y "%APP%\new.exe" "%APP%\Dashboard Widget.exe" >nul
if errorlevel 1 goto failed
powershell -NoProfile -Command "$s = New-Object -ComObject WScript.Shell; foreach ($d in 'Programs', 'Desktop') { $l = $s.CreateShortcut([Environment]::GetFolderPath($d) + '\Dashboard Widget.lnk'); $l.TargetPath = $env:APP + '\Dashboard Widget.exe'; $l.Save() }"
start "" "%APP%\Dashboard Widget.exe"
echo Done. The widget is on your screen, with shortcuts on your desktop and in the Start menu.
if not defined CI timeout /t 8
exit /b 0

:failed
echo It wasn't installed. The message above says why.
if not defined CI pause
exit /b 1
