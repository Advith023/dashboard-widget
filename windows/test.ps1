# Clicks through the installed widget and checks what happens. Made for GitHub's test machines: it replaces the widget's
# own list, so don't run it on a computer where you use the widget.
$ErrorActionPreference = 'Stop'
if (-not $env:CI) { throw 'This replaces your list of dashboards, so it only runs on a test machine.' }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type 'using System; using System.Runtime.InteropServices; public static class M {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(int f, int x, int y, int d, int e); }'
$A = [Windows.Automation.AutomationElement]; $T = [Windows.Automation.TreeScope]
$HomeDir = "$env:USERPROFILE\.dashboard-widget"; $List = "$HomeDir\dashboards.json"
$Exe = "$env:LOCALAPPDATA\Programs\Dashboard Widget\Dashboard Widget.exe"
$Shots = "$PWD\shots"; mkdir $Shots -Force | Out-Null
$script:bad = 0
function Check($name, $ok) { if ($ok) { "PASS $name" } else { "FAIL $name"; $script:bad++ } }
function Until($seconds, $test) { $end = (Get-Date).AddSeconds($seconds); do { try { if (& $test) { return $true } } catch {}; Start-Sleep -Milliseconds 200 } while ((Get-Date) -lt $end); $false }
function Cond($p, $v) { New-Object Windows.Automation.PropertyCondition $p, $v }
function Win($name) { $A::RootElement.FindFirst($T::Children, (Cond $A::NameProperty $name)) }
function Find($in, $name) { $in.FindFirst($T::Descendants, (Cond $A::NameProperty $name)) }
function Part($name) {   # waits, because the list is redrawn whenever something changes
  $end = (Get-Date).AddSeconds(5)
  do { try { $e = Find (Win 'Dashboards') $name; if ($e) { return $e } } catch {}; Start-Sleep -Milliseconds 100 } while ((Get-Date) -lt $end)
  throw "Can't find $name" }
function Press($el) { $el.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 500 }
function Fill($form, $id, $text) { $form.FindFirst($T::Descendants, (Cond $A::AutomationIdProperty $id)).GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).SetValue($text) }
function Detail($name) { (Part "Open $name").Current.HelpText }
function Listening($port) { [bool](Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue) }
function Shot($el, $file) {
  $r = $el.Current.BoundingRectangle; $b = New-Object Drawing.Bitmap ([int]$r.Width), ([int]$r.Height)
  [Drawing.Graphics]::FromImage($b).CopyFromScreen([int]$r.X, [int]$r.Y, 0, 0, $b.Size); $b.Save("$Shots\$file.png") }
function Mouse($el, [int]$dx, [int]$dy, [switch]$right) {   # a real mouse press, moved by dx, dy before letting go
  $r = $el.Current.BoundingRectangle; $x = [int]($r.X + $r.Width / 2); $y = [int]($r.Y + $r.Height / 2)
  $null = [M]::SetCursorPos($x, $y); Start-Sleep -Milliseconds 200
  if ($right) { [M]::mouse_event(8, 0, 0, 0, 0); [M]::mouse_event(16, 0, 0, 0, 0) } else {
    [M]::mouse_event(2, 0, 0, 0, 0); Start-Sleep -Milliseconds 100
    if ($dx -or $dy) { $null = [M]::SetCursorPos($x - 4, $y + 3); Start-Sleep -Milliseconds 40; foreach ($i in 1..10) { $null = [M]::SetCursorPos($x + $dx * $i / 10, $y + $dy * $i / 10); Start-Sleep -Milliseconds 40 } }
    [M]::mouse_event(4, 0, 0, 0, 0) }
  Start-Sleep -Milliseconds 600 }
function Click-At($x, $y) { $null = [M]::SetCursorPos($x, $y); Start-Sleep -Milliseconds 700
  [M]::mouse_event(2, 0, 0, 0, 0); [M]::mouse_event(4, 0, 0, 0, 0); Start-Sleep -Milliseconds 700 }
function Menu($down) {   # right-clicks the widget, then clicks this far down the menu, which UI Automation can't see into
  Mouse (Part 'Add a dashboard') 0 0 -right; $p = [Windows.Forms.Cursor]::Position
  Click-At ($p.X + 70) ($p.Y + $down); $p }
function Screen($file) {
  $s = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $b = New-Object Drawing.Bitmap $s.Width, $s.Height
  [Drawing.Graphics]::FromImage($b).CopyFromScreen(0, 0, 0, 0, $b.Size); $b.Save("$Shots\$file.png") }

try {
  Check 'opens after installing' (Until 20 { Win 'Dashboards' })
  Check 'starts empty' ((Find (Win 'Dashboards') 'Add a dashboard') -and -not (Test-Path $List))
  Shot (Win 'Dashboards') 'empty'

  Press (Part 'Add a dashboard')
  $null = Until 5 { Win 'Add a dashboard' }; $f = Win 'Add a dashboard'
  Shot $f 'add'
  Fill $f 'name' 'My files'; Press (Find $f 'Add')
  Check 'unfinished address is refused' ((Win 'Add a dashboard') -and -not (Test-Path $List))
  $folder = "$env:TEMP\my & project"; mkdir $folder -Force | Out-Null
  Fill $f 'url' 'http://localhost:18600'; Fill $f 'command' 'echo "a & b" & python -m http.server 18600 --bind 127.0.0.1'; Fill $f 'folder' $folder
  Press (Find $f 'Add')
  Check 'form saves and closes' ((-not (Win 'Add a dashboard')) -and (Get-Content $List -Raw | ConvertFrom-Json).name -eq 'My files')
  Press (Part 'Add a dashboard'); $null = Until 5 { Win 'Add a dashboard' }; $f = Win 'Add a dashboard'
  Fill $f 'name' 'Again'; Fill $f 'url' 'http://localhost:18600'; Press (Find $f 'Add')
  Check 'duplicate address is refused' ([bool](Win 'Add a dashboard'))
  Press (Find $f 'Cancel')

  Mouse (Part 'Open My files') 0 0
  Check 'a real click starts it' (Until 30 { (Detail 'My files') -like '*running' })
  Check 'the page answers' ((Invoke-WebRequest 'http://localhost:18600' -UseBasicParsing).StatusCode -eq 200)
  Check 'stop button appears' (Until 5 { Find (Win 'Dashboards') 'Stop My files' })
  Check 'output goes to the log' ((Get-Content "$HomeDir\logs\My files.log" -Raw) -like '*a & b*')

  Get-Process 'Dashboard Widget' | Stop-Process -Force; Start-Sleep 1
  Check 'server survives the widget closing' (Listening 18600)
  Start-Process $Exe; $null = Until 20 { Win 'Dashboards' }
  Check 'can still stop it after a restart' (Until 10 { Find (Win 'Dashboards') 'Stop My files' })
  Press (Part 'Stop My files')
  Check 'stop button stops it' (Until 10 { (-not (Listening 18600)) -and (Detail 'My files') -eq 'localhost:18600' })

  $out = Start-Process python '-m http.server 18601 --bind ::1' -PassThru -WindowStyle Hidden
  @(@{name = 'Sales dashboard'; url = 'http://localhost:18600'; command = 'python -m http.server 18600' },
    @{name = 'Outside'; url = 'http://localhost:18601'; command = 'python -m http.server 18601' },
    @{name = 'Broken'; url = 'http://localhost:18602'; command = 'no_such_command_xyz' },
    @{name = 'Bad folder'; url = 'http://localhost:18603'; command = 'python -V'; folder = 'C:\nope' },
    @{name = 'Watch only'; url = 'http://localhost:18604' }) | ConvertTo-Json | Set-Content $List -Encoding UTF8
  Check 'edits to the file show up' (Until 10 { Find (Win 'Dashboards') 'Open Outside' })
  Check 'sees one started elsewhere (IPv6)' (Until 10 { (Detail 'Outside') -like '*running' })
  Check 'no stop button for it' (-not (Find (Win 'Dashboards') 'Stop Outside'))
  foreach ($n in 'Broken', 'Bad folder', 'Watch only') { Press (Part "Open $n") }
  Check 'broken command is explained' (Until 10 { (Detail 'Broken') -like 'Stopped while starting*' })
  Check 'missing folder is explained' ((Detail 'Bad folder') -eq 'Folder not found')
  Check 'missing command is explained' ((Detail 'Watch only') -like 'Not running*')
  Shot (Win 'Dashboards') 'states'

  $before = (Win 'Dashboards').Current.BoundingRectangle
  Mouse (Part 'Open Sales dashboard') -400 120
  $after = (Win 'Dashboards').Current.BoundingRectangle
  Check 'drags from a button' ([math]::Abs($before.X - 400 - $after.X) -lt 15 -and [math]::Abs($before.Y + 120 - $after.Y) -lt 15)
  Check 'dragging is not a click' ((-not (Listening 18600)) -and (Detail 'Sales dashboard') -eq 'localhost:18600')

  Start-Process $Exe
  Check 'opening the app again hides it' (Until 8 { -not (Win 'Dashboards') }); Start-Sleep 1
  Start-Process $Exe
  Check 'and again shows it' (Until 8 { Win 'Dashboards' }); Start-Sleep 2

  $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  $null = Menu 150
  Check 'open at login turns on' ((Get-ItemProperty $run).'Dashboard Widget' -eq "`"$Exe`"")
  $null = Menu 150
  Check 'open at login turns off' (-not (Get-ItemProperty $run).'Dashboard Widget')
  $p = Menu 34; Click-At ($p.X + 270) ($p.Y + 56)
  Check 'menu removes a dashboard' (Until 5 { (Get-Content $List -Raw) -notlike '*Outside*' })
  Check 'the outside server was left alone' (-not $out.HasExited)

  Mouse (Part 'Add a dashboard') 0 0 -right; Screen 'menu'; Click-At 60 600; Screen 'menu-closed'

  '[{oops' | Set-Content $List
  Check 'a mistake in the file is explained' (Until 10 { (Win 'Dashboards').FindAll($T::Descendants, [Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -like "There's a mistake*" } })

  # Picture for the README, with made-up dashboards.
  Get-Process 'Dashboard Widget' | Stop-Process -Force
  $a1 = Start-Process python '-m http.server 8501' -PassThru -WindowStyle Hidden
  @(@{name = 'Sales dashboard'; url = 'http://localhost:8501' }, @{name = 'Weather forecast'; url = 'http://localhost:8502'; command = 'python -m http.server 8502' },
    @{name = 'Team notes'; url = 'http://localhost:3000' }) | ConvertTo-Json | Set-Content $List -Encoding UTF8
  $back = New-Object Windows.Forms.Form -Property @{ FormBorderStyle = 'None'; WindowState = 'Maximized'; TopMost = $true; BackColor = 'White' }
  $back.Show(); [Windows.Forms.Application]::DoEvents()
  Start-Process $Exe; $null = Until 20 { Win 'Dashboards' }; Press (Part 'Open Weather forecast')
  $null = Until 15 { Find (Win 'Dashboards') 'Stop Weather forecast' }; $null = [M]::SetCursorPos(5, 5)
  Start-Sleep 3; Shot (Win 'Dashboards') 'windows'
  Press (Part 'Add a dashboard'); $null = Until 5 { Win 'Add a dashboard' }; Shot (Win 'Add a dashboard') 'windows-add'
} catch { "FAIL stopped early: $_ $($_.ScriptStackTrace)"; $script:bad++; Screen 'screen' }
Get-WinEvent -FilterHashtable @{LogName = 'Application'; ProviderName = '.NET Runtime', 'Application Error'} -MaxEvents 3 -ErrorAction SilentlyContinue | ForEach-Object { $_.Message }
"$script:bad failed"; exit $script:bad
