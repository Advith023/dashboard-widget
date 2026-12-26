// Dashboard Widget for Windows: a small floating list of your local dashboards. Click one to open it (started first if
// needed). The list is %USERPROFILE%\.dashboard-widget\dashboards.json, the same format as on the Mac.
// install.bat builds this with the C# 5 compiler that comes with Windows, so newer C# syntax won't work here.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Management;
using System.Net.NetworkInformation;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Win32;
using Forms = System.Windows.Forms;
using Path = System.IO.Path;

[assembly: AssemblyTitle("Dashboard Widget")]
[assembly: AssemblyVersion("1.1.0.0")]

static class Files
{
    public static readonly string UserHome = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
    public static readonly string Home = Path.Combine(UserHome, ".dashboard-widget");
    public static readonly string List = Path.Combine(Home, "dashboards.json");
    public static readonly string Logs = Path.Combine(Home, "logs");
    static readonly string settings = Path.Combine(Home, "settings.json");
    static readonly JavaScriptSerializer json = new JavaScriptSerializer();

    public static void Write(string path, string text)
    {
        Directory.CreateDirectory(Home);
        string temp = path + ".new";
        File.WriteAllText(temp, text);
        if (File.Exists(path)) File.Replace(temp, path, null); else File.Move(temp, path);
    }

    public static Dictionary<string, string> LoadSettings()
    {
        try { return json.Deserialize<Dictionary<string, string>>(File.ReadAllText(settings)) ?? new Dictionary<string, string>(); }
        catch { return new Dictionary<string, string>(); }
    }

    public static void SaveSettings(Dictionary<string, string> s)
    {
        try { Write(settings, json.Serialize(s)); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
}

/// One entry in dashboards.json. Without a command, the widget only watches and opens it.
class Dashboard
{
    public string name, url, folder, command;

    /// The port, or 0 if the address isn't a finished web address on this computer.
    public int Port
    {
        get
        {
            Uri u;
            if (!Uri.TryCreate(url, UriKind.Absolute, out u) || (u.Scheme != "http" && u.Scheme != "https")) return 0;
            if (!new[] { "localhost", "127.0.0.1", "[::1]" }.Contains(u.Host)) return 0;
            string address = url.Substring(url.IndexOf("://") + 3).Split('/', '?', '#')[0];
            return address.EndsWith(":") ? 0 : u.Port;          // "http://localhost:" is unfinished, not port 80
        }
    }

    public bool CanStart { get { return !string.IsNullOrWhiteSpace(command); } }

    public static List<Dashboard> Load()
    {
        if (!File.Exists(Files.List)) return new List<Dashboard>();
        var list = new JavaScriptSerializer().Deserialize<List<Dashboard>>(File.ReadAllText(Files.List));
        if (list == null || list.Any(d => d == null || d.name == null || d.url == null)) throw new FormatException();
        return list;
    }

    public static void Save(List<Dashboard> list)
    {
        var json = new JavaScriptSerializer();
        var entries = list.Select(d =>
        {
            var lines = new[] { new[] { "name", d.name }, new[] { "url", d.url }, new[] { "folder", d.folder }, new[] { "command", d.command } }
                .Where(p => p[1] != null).Select(p => "    \"" + p[0] + "\": " + json.Serialize(p[1]));
            return "  {\r\n" + string.Join(",\r\n", lines) + "\r\n  }";
        });
        Files.Write(Files.List, list.Count == 0 ? "[]\r\n" : "[\r\n" + string.Join(",\r\n", entries) + "\r\n]\r\n");
    }
}

enum State { Off, Starting, On, Stopping, Failed }

class Status
{
    public State State;
    public string Why;
    public bool CanStop;
}

/// Starts, finds and stops the dashboards' processes.
static class Runner
{
    public static HashSet<int> OpenPorts()
    {
        return new HashSet<int>(IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners().Select(e => e.Port));
    }

    public static string FullPath(string folder)
    {
        string f = Environment.ExpandEnvironmentVariables((folder ?? "").Trim());
        if (f == "" || f == "~") return Files.UserHome;
        return f.StartsWith("~/") || f.StartsWith("~\\") ? Path.Combine(Files.UserHome, f.Substring(2)) : f;
    }

    /// Runs the command as Command Prompt would, with no window and its output in a log file.
    /// The command and log path go in through variables read after parsing, so quotes and & in them are safe.
    public static Process Start(Dashboard d)
    {
        Directory.CreateDirectory(Files.Logs);
        string log = Path.Combine(Files.Logs, string.Join("-", d.name.Split(Path.GetInvalidFileNameChars())) + ".log");
        File.WriteAllText(log, "> " + d.command + "\r\n");
        var info = new ProcessStartInfo(Environment.GetEnvironmentVariable("ComSpec") ?? "cmd.exe",
            "/d /v:on /s /c \"cmd /d /v:off /s /c \"!DASHBOARD_COMMAND!\" >>\"!DASHBOARD_LOG!\" 2>&1 <nul\"");
        info.WorkingDirectory = FullPath(d.folder);
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.EnvironmentVariables["DASHBOARD_COMMAND"] = d.command;
        info.EnvironmentVariables["DASHBOARD_LOG"] = log;
        info.EnvironmentVariables["PYTHONUNBUFFERED"] = "1";
        info.EnvironmentVariables["PYTHONIOENCODING"] = "utf-8";
        return Process.Start(info);
    }

    /// Identifies a process even if Windows later gives its number to another one.
    public static string Tag(Process p) { return p.Id + " " + p.StartTime.ToUniversalTime().Ticks; }

    public static bool Alive(string tag)
    {
        try
        {
            using (var p = Process.GetProcessById(int.Parse(tag.Split(' ')[0]))) return !p.HasExited && Tag(p) == tag;
        }
        catch { return false; }
    }

    /// Ends the process and everything it started.
    public static void Stop(string tag)
    {
        if (!Alive(tag)) return;
        var all = new List<Tuple<int, int, DateTime>>();        // id, parent, start time
        using (var search = new ManagementObjectSearcher("SELECT ProcessId, ParentProcessId, CreationDate FROM Win32_Process"))
            foreach (ManagementObject o in search.Get())
                if (o["CreationDate"] != null)
                    all.Add(Tuple.Create((int)(uint)o["ProcessId"], (int)(uint)o["ParentProcessId"],
                                         ManagementDateTimeConverter.ToDateTime((string)o["CreationDate"])));
        int root = int.Parse(tag.Split(' ')[0]);
        var tree = all.Where(p => p.Item1 == root).ToList();
        for (int i = 0; i < tree.Count; i++)                    // a child can't be older than its parent
            tree.AddRange(all.Where(p => p.Item2 == tree[i].Item1 && p.Item3 >= tree[i].Item3 && !tree.Contains(p)).ToList());
        foreach (var p in tree)
            try { using (var process = Process.GetProcessById(p.Item1)) process.Kill(); }
            catch { }                                           // already gone
    }
}

static class Look
{
    static readonly bool dark = Equals(Registry.GetValue(
        @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1), 0);
    public static readonly Brush Back = Colour(dark ? "#2B2B2B" : "#F5F5F5"), Text = Colour(dark ? "#F2F2F2" : "#1F1F1F"),
        Muted = Colour(dark ? "#ABABAB" : "#666666"), Line = Colour(dark ? "#484848" : "#D2D2D2"),
        Box = Colour(dark ? "#1F1F1F" : "#FFFFFF"), Red = Colour(dark ? "#FF8A80" : "#C62828"), Accent = Colour("#257DE0");
    static readonly string hover = dark ? "#22FFFFFF" : "#14000000";

    public static Brush Colour(string hex) { return (Brush)new BrushConverter().ConvertFromString(hex); }

    static readonly Style flat = (Style)XamlReader.Parse(
        @"<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' TargetType='Button'>
            <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Button'>
              <Border x:Name='b' CornerRadius='6' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}'
                      BorderThickness='{TemplateBinding BorderThickness}' Padding='{TemplateBinding Padding}'>
                <ContentPresenter HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}' VerticalAlignment='Center'/></Border>
              <ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'>
                <Setter TargetName='b' Property='Background' Value='" + hover + @"'/></Trigger></ControlTemplate.Triggers>
            </ControlTemplate></Setter.Value></Setter></Style>");

    public static Button Button(object content, string name, Action click)
    {
        var b = new Button { Style = flat, Content = content, Background = Brushes.Transparent, Foreground = Text, BorderThickness = new Thickness(0),
                             Padding = new Thickness(6, 4, 6, 4), ToolTip = name, HorizontalContentAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetName(b, name);
        b.Click += delegate { click(); };
        return b;
    }

    public static TextBlock Label(string text, double size, Brush colour)
    {
        return new TextBlock { Text = text, FontSize = size, Foreground = colour, TextTrimming = TextTrimming.CharacterEllipsis };
    }

    public static TextBlock Icon(string glyph, double size)     // Segoe MDL2 Assets comes with Windows 10 and 11
    {
        return new TextBlock { Text = glyph, FontFamily = new FontFamily("Segoe MDL2 Assets"), FontSize = size, Foreground = Muted,
                               VerticalAlignment = VerticalAlignment.Center };
    }
}

class AddForm : Window
{
    readonly TextBox name = Field("name", ""), url = Field("url", "http://localhost:"), command = Field("command", ""), folder = Field("folder", "");
    readonly TextBlock error = Look.Label("", 12.5, Look.Red);

    public AddForm()
    {
        Title = "Add a dashboard";
        Width = 420;
        SizeToContent = SizeToContent.Height;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Topmost = true;
        Background = Look.Back;
        FontFamily = new FontFamily("Segoe UI");
        var form = new StackPanel { Margin = new Thickness(20, 14, 20, 20) };
        Add(form, "Name", name, "For example: Sales dashboard");
        Add(form, "Address", url, "What you type in the browser to see it, such as http://localhost:8501");
        Add(form, "Start command (optional)", command, "What you type in Command Prompt to start it, such as streamlit run app.py");
        var choose = Bordered("Choose...", Choose);
        choose.Margin = new Thickness(8, 0, 0, 0);
        DockPanel.SetDock(choose, Dock.Right);
        var row = new DockPanel();
        row.Children.Add(choose);
        row.Children.Add(folder);
        Add(form, "Project folder (optional)", row, "Where you run that command");
        error.TextWrapping = TextWrapping.Wrap;
        error.Margin = new Thickness(0, 10, 0, 0);
        form.Children.Add(error);
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 6, 0, 0) };
        var cancel = Bordered("Cancel", Close);
        cancel.IsCancel = true;
        var add = Bordered("Add", Save);
        add.IsDefault = true;
        add.Background = add.BorderBrush = Look.Accent;
        add.Foreground = Brushes.White;
        add.Margin = new Thickness(8, 0, 0, 0);
        buttons.Children.Add(cancel);
        buttons.Children.Add(add);
        form.Children.Add(buttons);
        Content = form;
        Loaded += delegate { Activate(); name.Focus(); };
    }

    static TextBox Field(string id, string text)
    {
        var box = new TextBox { Text = text, FontSize = 13, Padding = new Thickness(6, 5, 6, 5), Background = Look.Box, Foreground = Look.Text,
                                CaretBrush = Look.Text, BorderBrush = Look.Line };
        AutomationProperties.SetAutomationId(box, id);
        return box;
    }

    static Button Bordered(string text, Action click)
    {
        var b = Look.Button(text, text, click);
        b.ToolTip = null;
        b.BorderBrush = Look.Line;
        b.BorderThickness = new Thickness(1);
        b.Padding = new Thickness(16, 5, 16, 5);
        return b;
    }

    static void Add(Panel form, string label, UIElement box, string hint)
    {
        var title = Look.Label(label, 13, Look.Text);
        title.FontWeight = FontWeights.SemiBold;
        title.Margin = new Thickness(0, 10, 0, 4);
        form.Children.Add(title);
        form.Children.Add(box);
        var help = Look.Label(hint, 11.5, Look.Muted);
        help.TextWrapping = TextWrapping.Wrap;
        help.Margin = new Thickness(0, 3, 0, 0);
        form.Children.Add(help);
    }

    void Choose()
    {
        using (var dialog = new Forms.FolderBrowserDialog())
            if (dialog.ShowDialog() == Forms.DialogResult.OK) folder.Text = dialog.SelectedPath;
    }

    static string Optional(TextBox box) { return box.Text.Trim() == "" ? null : box.Text.Trim(); }

    void Save()
    {
        var d = new Dashboard { name = name.Text.Trim(), url = url.Text.Trim(), folder = Optional(folder), command = Optional(command) };
        if (d.name == "") { error.Text = "Give it a name."; return; }
        if (d.Port == 0) { error.Text = "The address should look like http://localhost:8501"; return; }
        try
        {
            var list = Dashboard.Load();
            if (list.Any(x => x.url == d.url)) { error.Text = "That address is already in the list."; return; }
            list.Add(d);
            Dashboard.Save(list);
            Close();
        }
        catch { error.Text = "Couldn't save. Check dashboards.json for mistakes."; }
    }
}

class Widget : Window
{
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    readonly Dictionary<string, string> settings = Files.LoadSettings();
    readonly Dictionary<string, Status> status = new Dictionary<string, Status>();
    readonly StackPanel rows = new StackPanel();
    readonly Border frame;
    readonly Forms.NotifyIcon tray = new Forms.NotifyIcon();
    readonly Forms.ContextMenuStrip menu = new Forms.ContextMenuStrip();
    List<Dashboard> items = new List<Dashboard>();
    string message, drawn;
    AddForm form;
    Point? pressed;

    bool Collapsed { get { return Get("collapsed") == "1"; } }
    string Get(string key) { string v; return settings.TryGetValue(key, out v) ? v : null; }
    void Set(string key, string value)
    {
        if (value == null) settings.Remove(key); else settings[key] = value;
        Files.SaveSettings(settings);
    }

    public Widget()
    {
        Title = "Dashboards";
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ShowInTaskbar = false;
        ShowActivated = false;
        ResizeMode = ResizeMode.NoResize;
        SizeToContent = SizeToContent.Height;
        Width = 276;
        Topmost = Get("onTop") != "0";
        FontFamily = new FontFamily("Segoe UI");
        frame = new Border { Child = rows, Background = Look.Back, BorderBrush = Look.Line, BorderThickness = new Thickness(1),
                             CornerRadius = new CornerRadius(12), Padding = new Thickness(6), Margin = new Thickness(4) };
        Content = frame;
        Place();

        menu.Opening += (s, e) => { FillMenu(); e.Cancel = false; };
        tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location);
        tray.Text = "Dashboards";
        tray.ContextMenuStrip = menu;
        tray.MouseClick += (s, e) => { if (e.Button == Forms.MouseButtons.Left) Toggle(); };
        tray.Visible = true;
        MouseRightButtonUp += delegate { menu.Show(Forms.Cursor.Position); };
        Closed += delegate { tray.Dispose(); Application.Current.Shutdown(); };

        // Drag from anywhere, buttons included. Moving less than 4 points is still a click.
        PreviewMouseLeftButtonDown += (s, e) => pressed = e.GetPosition(this);
        PreviewMouseLeftButtonUp += delegate { pressed = null; };
        PreviewMouseMove += (s, e) =>
        {
            if (pressed == null || e.LeftButton != MouseButtonState.Pressed || (e.GetPosition(this) - pressed.Value).Length < 4) return;
            pressed = null;
            Mouse.Capture(null);
            DragMove();
            Set("left", Left.ToString("R", System.Globalization.CultureInfo.InvariantCulture));
            Set("top", Top.ToString("R", System.Globalization.CultureInfo.InvariantCulture));
        };
        Refresh();
        Poll();
    }

    /// Last position if it is still on a screen, otherwise the top-right corner.
    void Place()
    {
        double x, y;
        var any = System.Globalization.NumberStyles.Float;
        var plain = System.Globalization.CultureInfo.InvariantCulture;
        var all = new Rect(SystemParameters.VirtualScreenLeft, SystemParameters.VirtualScreenTop, SystemParameters.VirtualScreenWidth, SystemParameters.VirtualScreenHeight);
        if (double.TryParse(Get("left"), any, plain, out x) && double.TryParse(Get("top"), any, plain, out y) && all.Contains(new Rect(x, y, Width, 40)))
        {
            Left = x;
            Top = y;
            return;
        }
        Left = SystemParameters.WorkArea.Right - Width - 12;
        Top = SystemParameters.WorkArea.Top + 12;
    }

    async void Poll()
    {
        while (true)
        {
            Refresh();
            await CheckPorts();
            await Task.Delay(3000);
        }
    }

    Status Of(Dashboard d)
    {
        Status s;
        if (!status.TryGetValue(d.url, out s)) status[d.url] = s = new Status();
        return s;
    }

    async Task CheckPorts()
    {
        var tags = items.ToDictionary(d => d.url, d => Get("started " + d.Port));
        var found = await Task.Run(() =>
        {
            try { return Tuple.Create(Runner.OpenPorts(), tags.ToDictionary(t => t.Key, t => t.Value != null && Runner.Alive(t.Value))); }
            catch (NetworkInformationException) { return null; }
        });
        if (found == null) return;
        foreach (var d in items)
        {
            var s = Of(d);
            bool up = found.Item1.Contains(d.Port), ours;
            found.Item2.TryGetValue(d.url, out ours);
            if (s.State == State.Starting || s.State == State.Stopping) continue;   // the action in progress sets the result
            s.CanStop = ours;
            if (up) s.State = State.On; else if (s.State != State.Failed) s.State = State.Off;
        }
        Draw();
    }

    void Refresh()
    {
        try
        {
            var seen = new HashSet<string>();
            string skipped = null;
            var list = new List<Dashboard>();
            foreach (var d in Dashboard.Load())
                if (d.Port != 0 && seen.Add(d.url)) list.Add(d); else skipped = d.name;
            items = list;
            message = skipped == null ? null : skipped + ": the address must be unique and look like http://localhost:8501";
        }
        catch (IOException) { }                                 // being saved right now: try again next time
        catch { message = "There's a mistake in dashboards.json. Right-click here and choose Edit list as text."; }
        Draw();
    }

    void Draw()
    {
        // Redrawing only on a change keeps clicks and tooltips from being interrupted.
        string now = Collapsed + "|" + message + "|" + string.Join("|", items.Select(d => d.name + d.url + Of(d).State + Of(d).Why + Of(d).CanStop));
        if (now == drawn) return;
        drawn = now;
        rows.Children.Clear();

        var header = new DockPanel();
        var hide = Look.Button(Look.Icon("\uE8BB", 10), "Hide", Hide);
        hide.ToolTip = "Hide. Open the app again to bring it back";
        DockPanel.SetDock(hide, Dock.Right);
        header.Children.Add(hide);
        var arrow = Look.Button(Look.Icon(Collapsed ? "\uE70D" : "\uE70E", 10), Collapsed ? "Show dashboards" : "Shrink",
                                () => { Set("collapsed", Collapsed ? null : "1"); Draw(); });
        DockPanel.SetDock(arrow, Dock.Right);
        header.Children.Add(arrow);
        var title = Look.Label("Dashboards", 14, Look.Text);
        title.FontWeight = FontWeights.SemiBold;
        title.Margin = new Thickness(10, 4, 0, 6);
        header.Children.Add(title);
        rows.Children.Add(header);
        if (Collapsed) return;

        foreach (var d in items) rows.Children.Add(Row(d));
        if (items.Count == 0 && message == null) rows.Children.Add(Note("Nothing here yet. Add a dashboard and it will open from here with one click.", Look.Muted));
        if (message != null) rows.Children.Add(Note(message, Look.Red));
        rows.Children.Add(new Border { Height = 1, Background = Look.Line, Margin = new Thickness(0, 5, 0, 5) });
        var add = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4, 1, 0, 1) };
        add.Children.Add(Look.Icon("\uE710", 11));
        var text = Look.Label("Add a dashboard", 13, Look.Text);
        text.Margin = new Thickness(9, 0, 0, 0);
        add.Children.Add(text);
        rows.Children.Add(Look.Button(add, "Add a dashboard", ShowForm));
    }

    static TextBlock Note(string text, Brush colour)
    {
        var t = Look.Label(text, 12, colour);
        t.TextWrapping = TextWrapping.Wrap;
        t.Margin = new Thickness(10, 3, 10, 3);
        return t;
    }

    UIElement Row(Dashboard d)
    {
        var s = Of(d);
        string place = "localhost:" + d.Port, detail = place, dot = "#8A8A8A";
        if (s.State == State.On) { detail = place + " \u00B7 running"; dot = "#30BE5A"; }
        if (s.State == State.Starting) { detail = "Starting..."; dot = "#F09020"; }
        if (s.State == State.Stopping) { detail = "Stopping..."; dot = "#F09020"; }
        if (s.State == State.Failed) { detail = s.Why; dot = "#E04040"; }

        var row = new DockPanel();
        if (s.State == State.On && s.CanStop)
        {
            var stop = Look.Button(Look.Icon("\uE71A", 13), "Stop " + d.name, () => Stop(d));
            DockPanel.SetDock(stop, Dock.Right);
            row.Children.Add(stop);
        }
        var words = new StackPanel { Margin = new Thickness(10, 0, 0, 0) };
        var name = Look.Label(d.name, 13, Look.Text);
        name.FontWeight = FontWeights.Medium;
        words.Children.Add(name);
        words.Children.Add(Look.Label(detail, 11.5, Look.Muted));
        var line = new DockPanel();
        line.Children.Add(new Ellipse { Width = 8, Height = 8, Fill = Look.Colour(dot), Margin = new Thickness(4, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center });
        line.Children.Add(words);
        var open = Look.Button(line, "Open " + d.name, () => Open(d));
        AutomationProperties.SetHelpText(open, detail);
        row.Children.Add(open);
        return row;
    }

    void Fail(Dashboard d, string why) { var s = Of(d); s.State = State.Failed; s.Why = why; Draw(); }

    void Browse(Dashboard d)
    {
        try { Process.Start(d.url); } catch { message = "Couldn't open the browser"; Draw(); }
    }

    async void Open(Dashboard d)
    {
        var s = Of(d);
        if (s.State == State.Starting || s.State == State.Stopping) return;
        if (Runner.OpenPorts().Contains(d.Port)) { Browse(d); return; }
        if (!d.CanStart) { Fail(d, "Not running, and no start command"); return; }
        if (!Directory.Exists(Runner.FullPath(d.folder))) { Fail(d, "Folder not found"); return; }
        s.State = State.Starting;
        Draw();
        Process p;
        try { p = Runner.Start(d); Set("started " + d.Port, Runner.Tag(p)); }
        catch { Fail(d, "Couldn't start it"); return; }
        for (int i = 0; i < 180; i++)                           // up to 90 seconds
        {
            await Task.Delay(500);
            if (Runner.OpenPorts().Contains(d.Port))
            {
                s.State = State.On;
                await CheckPorts();
                Browse(d);
                return;
            }
            // A command may finish cleanly and leave the server running (docker compose up -d), so keep waiting then.
            if (p.HasExited && p.ExitCode != 0) { Fail(d, "Stopped while starting. See its log"); return; }
        }
        Fail(d, "Took too long. See its log");
    }

    async void Stop(Dashboard d)
    {
        var s = Of(d);
        string key = "started " + d.Port, tag = Get(key);
        if (tag == null || s.State == State.Stopping) return;
        s.State = State.Stopping;
        Draw();
        bool open = true;
        string problem = null;
        try
        {
            await Task.Run(() => Runner.Stop(tag));
            for (int i = 0; i < 20 && open; i++) { await Task.Delay(250); open = Runner.OpenPorts().Contains(d.Port); }
        }
        catch { problem = "Couldn't stop it"; }
        if (problem != null) { Fail(d, problem); return; }
        Set(key, null);
        s.CanStop = false;
        s.State = open ? State.On : State.Off;
        Draw();
    }

    void ShowForm()
    {
        if (form != null) { form.Activate(); return; }
        form = new AddForm();
        form.Closed += delegate { form = null; Refresh(); };
        form.Show();
    }

    public void Toggle()
    {
        if (IsVisible && Topmost && !Collapsed) { Hide(); return; }
        Set("collapsed", null);
        Draw();
        Place();
        Show();
        Activate();
        Flash();
    }

    /// Blue outline that blinks three times, so the widget is easy to spot.
    public async void Flash()
    {
        for (int i = 0; i < 3; i++)
        {
            frame.BorderBrush = Look.Accent;
            await Task.Delay(350);
            frame.BorderBrush = Look.Line;
            await Task.Delay(200);
        }
    }

    void FillMenu()
    {
        foreach (var old in menu.Items.Cast<Forms.ToolStripItem>().ToList()) old.Dispose();
        menu.Items.Clear();
        menu.Items.Add("Add a dashboard...", null, delegate { ShowForm(); });
        if (items.Count > 0)
        {
            var remove = new Forms.ToolStripMenuItem("Remove from list");
            foreach (var d in items)
            {
                string url = d.url;
                remove.DropDownItems.Add(d.name.Replace("&", "&&"), null, delegate { Remove(url); });
            }
            menu.Items.Add(remove);
        }
        menu.Items.Add("Edit list as text", null, delegate
        {
            if (!File.Exists(Files.List)) Dashboard.Save(new List<Dashboard>());
            Process.Start("notepad.exe", "\"" + Files.List + "\"");
        });
        menu.Items.Add("Show logs", null, delegate { Directory.CreateDirectory(Files.Logs); Process.Start("explorer.exe", "\"" + Files.Logs + "\""); });
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add(IsVisible ? "Hide widget" : "Show widget", null, delegate { if (IsVisible) Hide(); else { Place(); Show(); } });
        Tick("Keep on top of other windows", Topmost, () => { Topmost = !Topmost; Set("onTop", Topmost ? null : "0"); });
        Tick("Open at login", OpensAtLogin, () => { OpensAtLogin = !OpensAtLogin; });
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add("Quit", null, delegate { Close(); });
    }

    void Tick(string text, bool on, Action click)
    {
        menu.Items.Add(new Forms.ToolStripMenuItem(text, null, delegate { click(); }) { Checked = on });
    }

    void Remove(string url)
    {
        try { Dashboard.Save(Dashboard.Load().Where(d => d.url != url).ToList()); Refresh(); }
        catch { message = "Couldn't change dashboards.json"; Draw(); }
    }

    static bool OpensAtLogin
    {
        get { using (var key = Registry.CurrentUser.OpenSubKey(RunKey)) return key != null && key.GetValue("Dashboard Widget") != null; }
        set
        {
            using (var key = Registry.CurrentUser.CreateSubKey(RunKey))
                if (value) key.SetValue("Dashboard Widget", "\"" + Assembly.GetExecutingAssembly().Location + "\"");
                else key.DeleteValue("Dashboard Widget", false);
        }
    }
}

static class Program
{
    [STAThread]
    static void Main()
    {
        // Opening the app a second time tells the first one to show or hide its list.
        bool first;
        using (var signal = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\DashboardWidget.Toggle", out first))
        {
            if (!first) { signal.Set(); return; }
            Forms.Application.EnableVisualStyles();
            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            var widget = new Widget();
            var wait = ThreadPool.RegisterWaitForSingleObject(signal, delegate { app.Dispatcher.BeginInvoke(new Action(widget.Toggle)); }, null, -1, false);
            widget.Show();
            widget.Flash();
            app.Run();
            wait.Unregister(null);
        }
    }
}
