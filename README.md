<div align="center">

<img src="icon.png" width="88" alt="">

# Dashboard Widget

**All your localhost dashboards in one small widget for Mac and Windows. Click one, and it starts and opens.**

Free and open source · **[Install on a Mac](#install-on-a-mac)** · **[Install on Windows](#install-on-windows)**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/dark.png">
  <img src="images/light.png" width="260" alt="The widget: a list of dashboards, with green dots beside the ones that are running">
</picture>

</div>

No more hunting for the right folder, remembering the command and guessing the port. It works with anything that runs at a
`localhost` address: Streamlit, Jupyter, Flask, Django, Vite, Next.js, Grafana and so on.

## Install on a Mac

You need macOS 14 or later. Paste this into Terminal:

```bash
git clone https://github.com/Advith023/dashboard-widget.git
cd dashboard-widget
./build.sh
```

The widget appears on your screen, and the app is in your Applications folder. If your Mac doesn't have Apple's free Command
Line Tools yet, run `xcode-select --install` first.

## Install on Windows

<img src="images/windows.png" width="268" alt="The widget on Windows">

You need Windows 10 or 11. There's nothing else to install, and you don't need admin rights.

1. [Download the ZIP](https://github.com/Advith023/dashboard-widget/archive/refs/heads/main.zip), right-click it and choose
   **Extract All**.
2. Open the `windows` folder inside and double-click **install.bat**.

The widget appears on your screen, with shortcuts on your desktop and in the Start menu. Windows may warn you about a file from
the internet. `install.bat` is short, so you can open it in Notepad and read it first. To go ahead, choose **More info**, then
**Run anyway**.

If you use Git, you can clone the repo and run `windows\install.bat` instead.

## Add your first dashboard

Click **Add a dashboard** and fill in the form.

<img src="images/add.png" width="400" alt="The form: name, address, start command and project folder">

Nothing to hand? Try this one, which shows your home folder in the browser:

| Field | Value |
|---|---|
| Name | `My files` |
| Address | `http://localhost:8000` |
| Start command on a Mac | `python3 -m http.server 8000 --bind 127.0.0.1` |
| Start command on Windows | `python -m http.server 8000 --bind 127.0.0.1` (needs Python) |
| Project folder | leave empty |

Click **My files** in the widget. It starts, the dot turns green and the page opens.

## Use it

| To | Do this |
|---|---|
| Open a dashboard | Click its name. If it isn't running, it starts first |
| Stop one | Click the stop button beside it. You only see this for dashboards the widget started |
| Move the widget | Drag it from anywhere |
| Hide or show it | Open the app again, or use its icon in the menu bar (Mac) or beside the clock (Windows) |
| Remove a dashboard, see logs, open at login, quit | Right-click the widget |

## Start commands to copy

| Tool | Start command | Address |
|---|---|---|
| Streamlit | `streamlit run app.py --server.headless true` | `http://localhost:8501` |
| Streamlit in a virtual environment, Mac | `.venv/bin/streamlit run app.py --server.headless true` | `http://localhost:8501` |
| Streamlit in a virtual environment, Windows | `.venv\Scripts\streamlit run app.py --server.headless true` | `http://localhost:8501` |
| Jupyter | `jupyter lab --no-browser` | `http://localhost:8888` |
| Flask | `flask run --port 5001` | `http://localhost:5001` |
| Django | `python manage.py runserver` | `http://localhost:8000` |
| Vite | `npm run dev` | `http://localhost:5173` |
| Next.js | `npm run dev` | `http://localhost:3000` |

Set the project folder to wherever you would normally run the command.

## Edit the list as text

Your dashboards are in `.dashboard-widget/dashboards.json` in your home folder. The format is the same on Mac and Windows. Right-click the widget and choose **Edit list as text**. Changes
show up within a few seconds.

```json
[
  {
    "name": "Sales dashboard",
    "url": "http://localhost:8501",
    "folder": "~/Projects/sales",
    "command": "streamlit run app.py --server.headless true"
  }
]
```

`folder` and `command` are optional. Without a command, the widget shows whether the dashboard is running and opens it, but
can't start it. On Windows, write folders with `/` or `\\`, for example `C:/Projects/sales`.

## If something goes wrong

- **"Stopped while starting" or "Took too long":** right-click, choose **Show logs** and open the file with the dashboard's
  name. Usually the command fails in Terminal or Command Prompt too, or the port in the address is different from the one the tool uses.
- **"Folder not found":** the project has moved. Fix its folder with **Edit list as text**.
- **"Not running, and no start command":** start it yourself, or add a `command`.

## Good to know

- **Private:** it has no accounts or tracking, and only connects to your own computer.
- **Small:** one Swift file on the Mac, one C# file on Windows, and no other packages.
- **Your commands are yours:** it runs exactly what you put in the list, so only add commands you trust.
- **Update:** get the latest version (`git pull`, or a new ZIP) and install it again. Your list is kept.
- **Uninstall on a Mac:** turn off **Open at login** if you use it, quit the widget, then delete the app and the
  `~/.dashboard-widget` folder.
- **Uninstall on Windows:** turn off **Open at login** if you use it, quit the widget, then delete the shortcuts and the folders
  `%LOCALAPPDATA%\Programs\Dashboard Widget` and `%USERPROFILE%\.dashboard-widget`.

## Make it your own

It's under the [MIT licence](LICENSE), so you can use it, change it and share it. The Mac app is in `Widget.swift`; run
`./build.sh` to see your changes. The Windows app is in `windows/Widget.cs`; run `windows\install.bat`. GitHub builds both after
every change and clicks through the Windows one.

Found a problem or have an idea? [Open an issue](https://github.com/Advith023/dashboard-widget/issues). If it saves you time,
a star helps other people find it.
