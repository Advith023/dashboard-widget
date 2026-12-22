# PICKUP NOTES: Dashboard Widget

## 2026-12-22 · Built, working, confirmed by Advith
- Started inside the control panel folder, then moved here as its own private repo.
- The desktop icon toggles the list. Opening it used to do nothing visible when the widget was already showing.
- `DragPanel` handles dragging, because the buttons cover the widget and swallowed it. Under 4 points of movement is a click.
- Ports are checked directly instead of polling the panel's `/api/state`, which would trigger its internet checks all day.
- "Practise setup" (Finance Calculator v2) is cleared every time it starts, including from the widget.

## Ideas / not done
- No automated tests in the repo; checked by hand and with throwaway test copies.
- "Open at login" exists but has not been tested.
