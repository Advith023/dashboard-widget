<div align="center">

<img src="icon.png" width="88" alt="">

# Dashboard Widget

**All your localhost dashboards in one small Mac widget. Click one, and it starts and opens.**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/dark.png">
  <img src="images/light.png" width="260" alt="The widget: a list of dashboards, with green dots beside the ones that are running">
</picture>

</div>

No more hunting for the right folder, remembering the command and guessing the port. It works with anything that runs at a
`localhost` address: Streamlit, Jupyter, Flask, Django, Vite, Next.js, Grafana and so on.

## Install

You need macOS 14 or later. Paste this into Terminal:

```bash
git clone https://github.com/Advith023/dashboard-widget.git
cd dashboard-widget
./build.sh
```

The widget appears on your screen, and the app is in your Applications folder. If your Mac doesn't have Apple's free Command
Line Tools yet, run `xcode-select --install` first.

## Add your first dashboard

Click **Add a dashboard** and fill in the form.

<img src="images/add.png" width="400" alt="The form: name, address, start command and project folder">

Nothing to hand? Try this one, which shows your home folder in the browser:

| Field | Value |
|---|---|
| Name | `My files` |
| Address | `http://localhost:8000` |
| Start command | `python3 -m http.server 8000 --bind 127.0.0.1` |
| Project folder | leave empty |

Click **My files** in the widget. It starts, the dot turns green and the page opens.

## Use it

| To | Do this |
|---|---|
| Open a dashboard | Click its name. If it isn't running, it starts first |
| Stop one | Click the stop button beside it. You only see this for dashboards the widget started |
| Move the widget | Drag it from anywhere |
| Hide or show it | Open the app again, or use its menu bar icon |
| Remove a dashboard, see logs, open at login, quit | Right-click the widget |

## Start commands to copy

| Tool | Start command | Address |
|---|---|---|
| Streamlit | `streamlit run app.py --server.headless true` | `http://localhost:8501` |
| Streamlit in a virtual environment | `.venv/bin/streamlit run app.py --server.headless true` | `http://localhost:8501` |
| Jupyter | `jupyter lab --no-browser` | `http://localhost:8888` |
| Flask | `flask run --port 5001` | `http://localhost:5001` |
| Django | `python manage.py runserver` | `http://localhost:8000` |
| Vite | `npm run dev` | `http://localhost:5173` |
| Next.js | `npm run dev` | `http://localhost:3000` |

Set the project folder to wherever you would normally run the command.

## Edit the list as text

Your dashboards are in `~/.dashboard-widget/dashboards.json`. Right-click the widget and choose **Edit list as text**. Changes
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
can't start it.

## If something goes wrong

- **"Stopped while starting" or "Took too long":** right-click, choose **Show logs** and open the file with the dashboard's
  name. Usually the command fails in Terminal too, or the port in the address is different from the one the tool uses.
- **"Folder not found":** the project has moved. Fix its folder with **Edit list as text**.
- **"Not running, and no start command":** start it yourself, or add a `command`.

## Good to know

- **Private:** it has no accounts or tracking, and only connects to your own Mac.
- **Small:** one Swift file, with nothing else to install.
- **Your commands are yours:** it runs exactly what you put in the list, so only add commands you trust.
- **Update:** run `git pull` and then `./build.sh`. Your list is kept.
- **Uninstall:** quit the widget, then delete the app and the `~/.dashboard-widget` folder.

## Make it your own

It's under the [MIT licence](LICENSE), so you can use it, change it and share it. The app is all in `Widget.swift`; run
`./build.sh` to see your changes. `make_icon.swift` draws the icon.

Found a problem or have an idea? [Open an issue](https://github.com/Advith023/dashboard-widget/issues). If it saves you time,
a star helps other people find it.
