"""XPlanet: the Earth as it is now, lit by the Sun, drawn by xplanet (/usr/bin/xplanet, GPL-2.0-or-later, a separate
program this one runs) in a window of its own.

xplanet writes a BMP of the window's size, which is shown as a pixel surface (wimp.Surface); it is drawn again every
few minutes, when the window is resized, and from the menu (Refresh). The menu (the menu button over the window)
has Info, View (the Earth by day and night from above the user's time zone, from the Sun, from the Moon, or a
rectangular map of the whole Earth), Refresh, Set as background (a PNG of the desktop's size in ~/.cache/xplanet,
handed to the desktop by `filer backdrop`) and Quit. Closing the window ends the program.

To keep the backdrop current without this program, a crontab line (Configure's Scheduled tasks, or crontab -e) does
what Set as background does:
    */10 * * * * xplanet -num_times 1 -geometry 1920x1080 -output ~/.cache/xplanet/earth.png && filer backdrop ~/.cache/xplanet/earth.png
"""
import os
import subprocess
import sys
import time

from ossys import toolbox, wimp

XPLANET = "/usr/bin/xplanet"
REFRESH_S = 300               # the picture is drawn again this often
RESIZED_MS = 300              # and this long after the window was last resized
VIEWS = ("earth", "sun", "moon", "map")
TITLES = {"earth": "Earth", "sun": "Earth from the Sun", "moon": "Earth from the Moon", "map": "Earth"}


def view_args(view):
    """xplanet's arguments for a view (beyond the size and the file)."""
    if view == "sun":
        return ["-origin", "sun"]
    if view == "moon":
        return ["-origin", "moon"]
    if view == "map":
        return ["-projection", "rectangular"]
    # From above the user's time zone: its offset from UTC, at 15 degrees an hour, and a little north of the equator,
    # so that where they are is in the middle and the line between day and night is wherever it now is.
    longitude = time.localtime().tm_gmtoff / 3600 * 15
    return ["-longitude", f"{longitude:.1f}", "-latitude", "15"]


def scratch():
    """A directory for the pictures drawn for the window, in the part of /tmp that confined programs do not have (OSSys's ADR 0178)."""
    path = "/tmp/.ossys/xplanet"
    os.makedirs(path, mode=0o700, exist_ok=True)
    return path


def read_bmp(path):
    """The pixels of a BMP xplanet wrote (24 bits, rows from the bottom), as (width, height, RGBX rows from the top)."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:2] != b"BM" or int.from_bytes(data[28:30], "little") != 24:
        raise ValueError("not a 24-bit BMP")
    at, w, h = (int.from_bytes(data[i:i + 4], "little", signed=True) for i in (10, 18, 22))
    stride = (w * 3 + 3) // 4 * 4
    out = bytearray(w * h * 4)
    for y in range(abs(h)):
        start = at + (abs(h) - 1 - y if h > 0 else y) * stride
        row = data[start:start + w * 3]
        o = y * w * 4
        # (BGR to RGBX, a channel at a time: slices, not a loop over pixels.)
        out[o:o + w * 4:4] = row[2::3]
        out[o + 1:o + w * 4:4] = row[1::3]
        out[o + 2:o + w * 4:4] = row[0::3]
    return w, abs(h), out


class XPlanet:
    def __init__(self):
        self.tb = toolbox.load(os.path.join(os.path.dirname(os.path.abspath(__file__)), "Res"))
        self.view = "earth"
        self.size = (600, 480)
        self.window = wimp.create_canvas("XPlanet", *self.size)
        self.surface = wimp.Surface(self.window, *self.size)
        self.tb.attach_menu(self.window, "menu")
        self.job = None             # xplanet drawing for the window: (process, file, size)
        self.again = False          # drawn again once that one is done (asked for meanwhile)
        self.due = 0.0              # when to draw next (time.monotonic())
        self.ticks()

    def ticks(self):
        for v in VIEWS:
            self.tb.entry("views", v, ticked=v == self.view)

    # ---- drawing ----

    def draw(self):
        """Starts xplanet on a picture of the window's size (another after it, if one is running)."""
        if self.job:
            self.again = True
            return
        # (A width of a multiple of four: BMP rows have no padding then. The rest of the window is black.)
        w, h = max(16, self.size[0] // 4 * 4), max(16, self.size[1])
        out = os.path.join(scratch(), f"view-{os.getpid()}.bmp")
        try:
            p = subprocess.Popen([XPLANET, "-num_times", "1", "-geometry", f"{w}x{h}", "-output", out, *view_args(self.view)],
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        except OSError as e:
            self.tb.say(f"xplanet could not be started: {e.strerror or e}.")
            return
        self.job = (p, out, (w, h))
        self.due = time.monotonic() + REFRESH_S

    def finished(self):
        """xplanet has ended: its picture shown, or what it said."""
        p, out, _ = self.job
        self.job = None
        said = p.stderr.read().decode(errors="replace").strip() if p.stderr else ""
        if p.returncode != 0:
            self.tb.say(f"xplanet could not draw the Earth: {said or 'status ' + str(p.returncode)}")
        else:
            try:
                w, h, pixels = read_bmp(out)
            except (OSError, ValueError) as e:
                self.tb.say(f"The picture xplanet drew could not be read: {e}.")
            else:
                self.show(w, h, pixels)
        try:
            os.unlink(out)
        except OSError:
            pass
        if self.again:
            self.again = False
            self.draw()

    def show(self, w, h, pixels):
        sw, sh = self.size
        if (self.surface.width, self.surface.height) != (sw, sh):
            self.surface.resize(sw, sh)
        px = self.surface.pixels
        px[:] = bytes(len(px))
        for y in range(min(h, sh)):
            n = min(w, sw) * 4
            px[y * sw * 4:y * sw * 4 + n] = pixels[y * w * 4:y * w * 4 + n]
        self.surface.present()
        self.window.set_title(f"XPlanet: {TITLES[self.view]} at {time.strftime('%H:%M')}")

    # ---- the menu ----

    def set_view(self, view):
        if view in VIEWS and view != self.view:
            self.view = view
            self.ticks()
            self.draw()

    def set_background(self):
        """A PNG of the desktop's size in ~/.cache/xplanet, made the desktop's background by `filer backdrop`."""
        try:
            w, h = int(wimp.theme("desktop-width")), int(wimp.theme("desktop-height"))
        except (ValueError, TypeError):
            w, h = 1920, 1080
        folder = os.path.join(os.environ.get("HOME", "/home"), ".cache", "xplanet")
        path = os.path.join(folder, "earth.png")
        try:
            os.makedirs(folder, exist_ok=True)
            drawn = subprocess.run([XPLANET, "-num_times", "1", "-geometry", f"{w}x{h}", "-output", path, *view_args(self.view)],
                                   stdin=subprocess.DEVNULL, capture_output=True, timeout=120)
            if drawn.returncode != 0:
                return self.tb.say(f"xplanet could not draw the background: {drawn.stderr.decode(errors='replace').strip()}")
            set_ = subprocess.run(["/bin/filer", "backdrop", path, "--scaled"], stdin=subprocess.DEVNULL, capture_output=True, timeout=60)
            if set_.returncode != 0:
                self.tb.say(f"The background could not be set: {set_.stderr.decode(errors='replace').strip()}")
        except (OSError, subprocess.TimeoutExpired) as e:
            self.tb.say(f"The background could not be made: {e}.")

    # ---- the loop ----

    def run(self):
        self.draw()
        resized = None
        while True:
            # (While xplanet draws, look for it every tenth of a second; else wake for the next drawing or resize.)
            now = time.monotonic()
            wake = [self.due] + ([resized] if resized else [])
            wait = 100 if self.job else max(0, int((min(wake) - now) * 1000))
            event = wimp.poll(min(wait, 60_000))
            if self.job and self.job[0].poll() is not None:
                self.finished()
            now = time.monotonic()
            if resized and now >= resized:
                resized = None
                self.draw()
            elif not self.job and now >= self.due:
                self.draw()
            kind, target = event["kind"], event.get("target")
            if kind == "none":
                continue
            if kind == "window-resized" and target == self.window.id():
                size = (max(16, event["x"]), max(16, event["y"]))
                if size != self.size:
                    self.size = size
                    resized = time.monotonic() + RESIZED_MS / 1000
                continue
            if kind == "window-closed" and target == self.window.id():
                return
            if kind == "key-press" and target == self.window.id() and event.get("text") == "F5":
                self.draw()
                continue
            e = self.tb.event(event)
            if e is None or not e.name:
                continue
            if e.name == "view":
                self.set_view(e.component)
            elif e.name == "refresh":
                self.draw()
            elif e.name == "backdrop":
                self.set_background()
            elif e.name == "quit":
                return


def main():
    if not os.path.exists(XPLANET):
        wimp.create_box("Message from XPlanet", f"{XPLANET} is not in this system.")
        return
    XPlanet().run()


if __name__ == "__main__":
    main()
