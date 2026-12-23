"""Runs the checks in scripts/ui/checks/. Started by scripts/ui-check.sh, which builds the app and waits for the screen."""
import glob, importlib.util, os, signal, subprocess, sys, time
import cua
from horion import Failed, Horion, MAC, saved_frame, Skipped, TakenOver, TMP

HERE = os.path.dirname(os.path.abspath(__file__))
STAMP = os.path.join(TMP, "ui-last-input")


def idle():
    """Seconds since the last key or mouse move. No reading counts as in use."""
    out = subprocess.run(["ioreg", "-c", "IOHIDSystem"], capture_output=True, text=True).stdout
    return next((int(l.split()[-1]) / 1e9 for l in out.splitlines() if "HIDIdleTime" in l), 0)


def someone_is_here(minutes):
    """True when the last input is newer than this many minutes and did not come from the run before this one."""
    ours = os.path.exists(STAMP) and time.time() - os.path.getmtime(STAMP) <= idle() + 3
    return idle() < minutes * 60 and not ours


def checks():
    return {os.path.basename(f)[:-3].replace("_", "-"): f for f in sorted(glob.glob(os.path.join(HERE, "checks", "*.py")))}


def load(path):
    spec = importlib.util.spec_from_file_location("check", path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def cut(raw, out):
    """H.264 without the waits: no still picture stays longer than 0.6 s."""
    still = "mpdecimate=max=0,setpts='if(isnan(PREV_OUTPTS),0,PREV_OUTPTS+min(PTS-PREV_INPTS,0.6/TB))',fps=30"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", raw, "-vf", still + ",scale='min(1600,iw)':-2", "-c:v", "libx264", "-crf", "26",
                    "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-an", out], check=True)
    print(f"video {out} ({os.path.getsize(out) // 1024} KB)")


def play(name, path, hands, video):
    """Runs one check. Returns "passed", "skipped" or "failed"."""
    check, app, recorder, began = load(path), Horion(hands), None, time.time()
    raw = os.path.join(TMP, f"ui-{name}.mov")
    try:
        app.start(*getattr(check, "FLAGS", ()))
        if video:
            if os.path.exists(raw):
                os.remove(raw)
            recorder = subprocess.Popen([MAC, "record", str(app.app.pid), raw], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
            if recorder.stdout.readline().strip() != "recording":
                raise Failed("the window can be recorded (Screen Recording permission)")
        check.check(app)
        print(f"ok    {name}: {check.__doc__.strip().splitlines()[0]} ({time.time() - began:.0f} s)")
        result = "passed"
    except Skipped as e:
        print(f"skip  {name}: {e}")
        result = "skipped"
    except (Failed, RuntimeError, subprocess.TimeoutExpired) as e:
        print(f"FAIL  {name}: not true: {e}")
        try:
            app.evidence(os.path.join(TMP, f"ui-{name}"))
            print(f"      picture and names: artifacts/tmp/ui-{name}.png and .txt")
        except Exception as e:      # the check has failed already; say why there is no picture
            print(f"      no picture: {e}")
        result = "failed"
    finally:
        if recorder:
            recorder.stdin.close()
            try:
                recorder.wait(15)
            except subprocess.TimeoutExpired:
                recorder.kill()
        app.stop()
        open(STAMP, "w").close()
    if video and result == "passed":
        cut(raw, video)
    return result


def main(args):
    video = None
    if args[:1] == ["--video"]:
        if len(args) != 3:
            sys.exit("usage: scripts/ui-check.sh --video <name> <out.mp4>")
        args, video = [args[1]], args[2]
    known = checks()
    unknown = [a for a in args if a not in known]
    if unknown:
        print(f"no check named {', '.join(unknown)}. Checks: {', '.join(known)}")
        return 2
    if someone_is_here(float(os.environ.get("HORION_UI_IDLE_MIN", 5))):
        print("someone uses this Mac: the checks move the real mouse, so they wait for 5 idle minutes. Run this later.")
        return 4
    try:
        hands = cua.find()
    except (cua.NotSetUp, RuntimeError) as e:
        print(e)
        return 3
    installed = installed_horion()
    frame = saved_frame()
    try:
        quit_all(installed)
        others = subprocess.run(["pgrep", "-fl", "Horion.app/Contents/MacOS/Horion"], capture_output=True, text=True).stdout
        if others:
            print(f"{others}another Horion runs and would answer the same shortcuts: quit it, or run this later")
            return 2
        results = []
        for name in args or known:
            result = play(name, known[name], hands, video)
            if result == "failed" and hands.loses_keys:
                print(f"      {name} again: Cua Spaces on this Mac loses a key now and then. When it fails twice, run it on the MacBook Air to be sure.")
                result = play(name, known[name], hands, video)
            results.append(result)
        print(", ".join(f"{results.count(r)} {r}" for r in ("passed", "failed", "skipped") if r in results))
        return 1 if "failed" in results else 0 if "passed" in results else 5
    except TakenOver:
        if os.path.exists(STAMP):
            os.remove(STAMP)      # the last input was theirs, so the next run waits for 5 idle minutes
        print("somebody took the mouse: stopped")
        return 4
    finally:
        saved_frame(frame)
        if installed:
            subprocess.run(["open", "-g", "/Applications/Horion.app"])


def installed_horion():
    """The process ids of the installed Horion."""
    return subprocess.run(["pgrep", "-f", "^/Applications/Horion.app/Contents/MacOS/Horion"], capture_output=True, text=True).stdout.split()


def quit_all(pids):
    """Two Horions would answer the same shortcuts. The installed one starts again at the end."""
    for pid in pids:
        subprocess.run([MAC, "quit", pid])
    end = time.time() + 5
    while installed_horion() and time.time() < end:
        time.sleep(0.25)


# Stopped from outside (the line's time limit, ssh gone): end through every `finally`, so the installed Horion starts again.
def stopped(number, _):
    for s in STOPS:
        signal.signal(s, signal.SIG_IGN)      # a second one does not cut the way out short
    sys.exit(128 + number)


STOPS = signal.SIGTERM, signal.SIGHUP
for s in STOPS:
    signal.signal(s, stopped)
sys.exit(main(sys.argv[1:]))
