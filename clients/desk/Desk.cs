// Tells hob which app is in front on this PC, and when no one is there
// (DAYBOOK.md, "Computers"). Its name only: no window titles, no keystrokes, no
// pictures. The Mac's is desk.js, and the two keep the same rules. If the person
// asked for it, also which sites Firefox has been to (Firefox.cs).
//
// Loaded by desk.ps1 with Add-Type (Windows PowerShell 5.1: C# 5, no newer syntax).
//
// Whether anyone is there is read from raw input and not GetLastInputInfo,
// because a KVM an agent drives (KVM.md), or its mouse jiggler, is not a
// person at the desk: input from the devices in `ignore` does not count. Only
// that there was input is looked at, never which key.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace HobDesk {
  public class Span { public string App; public DateTime From, To; }

  public class Watcher : NativeWindow {
    const int TICK = 5, REPORT = 60, IDLE = 5 * 60, BROWSE = 10 * 60;  // seconds
    const int ASLEEP = 30;                           // a longer gap between ticks: the PC slept
    const int MOST = 900, OLDEST = 6 * 86400;        // spans in a report, and how far back; hob takes 1000, and 7 days
    const int LOG_LIMIT = 256 * 1024;
    static readonly Regex Never = new Regex("brave", RegexOptions.IgnoreCase);       // never sent, whatever hob says
    static readonly Regex Nobody = new Regex("^(LockApp|LogonUI|scrnsave)$|\\.scr$", RegexOptions.IgnoreCase);

    const int WM_INPUT = 0x00FF;
    const uint RID_HEADER = 0x10000005, RIDI_DEVICENAME = 0x20000007, RIDEV_INPUTSINK = 0x100, QUERY_LIMITED = 0x1000;

    [StructLayout(LayoutKind.Sequential)]
    struct RAWINPUTDEVICE { public ushort UsagePage, Usage; public uint Flags; public IntPtr Target; }
    [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] devices, uint count, uint size);
    [DllImport("user32.dll")] static extern uint GetRawInputData(IntPtr raw, uint command, IntPtr data, ref uint size, uint headerSize);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint GetRawInputDeviceInfo(IntPtr device, uint command, IntPtr data, ref uint size);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
    delegate bool EachWindow(IntPtr window, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EachWindow each, IntPtr data);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr process, uint flags, StringBuilder name, ref uint size);

    readonly string url, token, log;
    readonly string[] ignore;
    readonly Dictionary<IntPtr, bool> ignored = new Dictionary<IntPtr, bool>();
    readonly Dictionary<string, string> names = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
    readonly IntPtr header;
    readonly int headerSize = 8 + 2 * IntPtr.Size;   // RAWINPUTHEADER: dwType, dwSize, hDevice, wParam

    // All of this is the window's own thread's; the sending thread only posts and hands its answer back.
    HashSet<string> hidden = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    List<Span> spans = new List<Span>();
    bool wanted, failing, sending, browsing;
    string browseError;
    DateTime since, last, reported = DateTime.MinValue, browsed = DateTime.MinValue, input = DateTime.MinValue;   // no one is there until there is input
    readonly SynchronizationContext here;

    public Watcher(string url, string token, string ignore, string log) {
      this.url = url; this.token = token; this.log = log;
      var ids = new List<string>();
      foreach (string id in ignore.Split(',')) if (id.Trim() != "") ids.Add(id.Trim().ToUpperInvariant());
      this.ignore = ids.ToArray();
      since = last = DateTime.UtcNow;
      here = new WindowsFormsSynchronizationContext();
      header = Marshal.AllocHGlobal(headerSize);
      CreateHandle(new CreateParams());
      var devices = new RAWINPUTDEVICE[2];
      devices[0].UsagePage = 1; devices[0].Usage = 6; devices[0].Flags = RIDEV_INPUTSINK; devices[0].Target = Handle;   // keyboards
      devices[1].UsagePage = 1; devices[1].Usage = 2; devices[1].Flags = RIDEV_INPUTSINK; devices[1].Target = Handle;   // mice
      if (!RegisterRawInputDevices(devices, 2, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE))))
        throw new Exception("RegisterRawInputDevices failed: " + Marshal.GetLastWin32Error());
      timer.Interval = TICK * 1000;
      timer.Tick += delegate { try { Tick(); } catch (Exception e) { Log("error: " + e.Message); } };
      timer.Start();
      Log("started");
    }

    public void Log(string text) {
      try {
        if (File.Exists(log) && new FileInfo(log).Length > LOG_LIMIT) File.Delete(log);
        File.AppendAllText(log, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " " + text + Environment.NewLine);
      } catch { }
    }

    protected override void WndProc(ref Message m) {
      if (m.Msg == WM_INPUT) {
        try {
          uint size = (uint)headerSize;
          if (GetRawInputData(m.LParam, RID_HEADER, header, ref size, (uint)headerSize) == headerSize) {
            IntPtr device = Marshal.ReadIntPtr(header, 8);
            if (device != IntPtr.Zero && !Ignored(device)) input = DateTime.UtcNow;   // no device: sent by a program
          }
        } catch (Exception e) { Log("error: " + e.Message); }
      }
      base.WndProc(ref m);
    }

    bool Ignored(IntPtr device) {
      bool no;
      if (ignored.TryGetValue(device, out no)) return no;
      uint chars = 0;
      string name = "";
      GetRawInputDeviceInfo(device, RIDI_DEVICENAME, IntPtr.Zero, ref chars);
      if (chars > 0) {
        IntPtr p = Marshal.AllocHGlobal((int)chars * 2 + 2);
        try { if ((int)GetRawInputDeviceInfo(device, RIDI_DEVICENAME, p, ref chars) > 0) name = Marshal.PtrToStringUni(p).ToUpperInvariant(); }
        finally { Marshal.FreeHGlobal(p); }
      }
      no = Array.Exists(ignore, delegate(string id) { return name.Contains(id); });
      ignored[device] = no;
      return no;
    }

    void Tick() {
      DateTime now = DateTime.UtcNow;
      string app = wanted ? Front(now) : null;
      double gap = (now - last).TotalSeconds;
      if (app != null && gap > 0 && gap <= ASLEEP) {
        Span before = spans.Count > 0 ? spans[spans.Count - 1] : null;
        if (before != null && before.App == app && before.To == last) before.To = now;
        else spans.Add(new Span { App = app, From = last, To = now });
      }
      last = now;
      if (!sending && (now < reported || (now - reported).TotalSeconds >= REPORT)) Report(now, app);
    }

    // The app in front, or null when no one is at this PC, or it is one not to tell of.
    string Front(DateTime now) {
      if ((now - input).TotalSeconds >= IDLE) return null;
      IntPtr window = GetForegroundWindow();
      if (window == IntPtr.Zero) return null;
      uint pid;
      GetWindowThreadProcessId(window, out pid);
      string path = PathOf(pid);
      if (path != null && Path.GetFileName(path).Equals("ApplicationFrameHost.exe", StringComparison.OrdinalIgnoreCase)) {
        // A Store app's window belongs to this; the app itself is a child of it.
        string inner = null;
        EnumChildWindows(window, delegate(IntPtr child, IntPtr data) {
          uint other;
          GetWindowThreadProcessId(child, out other);
          if (other != pid) inner = PathOf(other);
          return inner == null;
        }, IntPtr.Zero);
        path = inner;
      }
      if (path == null) return null;
      string file = Path.GetFileNameWithoutExtension(path);
      string name = NameOf(path, file);
      return Nobody.IsMatch(file) || Nobody.IsMatch(path) || Never.IsMatch(path) || Never.IsMatch(name) || hidden.Contains(name) ? null : name;
    }

    static string PathOf(uint pid) {
      IntPtr process = OpenProcess(QUERY_LIMITED, false, pid);
      if (process == IntPtr.Zero) return null;
      try {
        var name = new StringBuilder(1024);
        uint size = (uint)name.Capacity;
        return QueryFullProcessImageName(process, 0, name, ref size) ? name.ToString() : null;
      } finally { CloseHandle(process); }
    }

    // What the program calls itself, or its file's name.
    string NameOf(string path, string file) {
      string name;
      if (names.TryGetValue(path, out name)) return name;
      try { name = (FileVersionInfo.GetVersionInfo(path).FileDescription ?? "").Trim(); } catch { name = ""; }
      if (file.Equals("steamwebhelper", StringComparison.OrdinalIgnoreCase)) name = "Steam";   // its window is this one's
      if (name == "") name = file;
      if (name.Length > 200) name = name.Substring(0, 200);
      names[path] = name;
      return name;
    }

    static string Stamp(DateTime at) { return at.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'"); }

    void Report(DateTime now, string app) {
      reported = now;
      if (spans.Count > MOST) { spans.RemoveRange(0, spans.Count - MOST); since = spans[0].From; }
      if ((now - since).TotalSeconds > OLDEST || since >= now) { since = now.AddSeconds(-1); spans.Clear(); }
      var body = new Dictionary<string, object>();
      if (wanted) {
        var list = new List<object>();
        foreach (Span s in spans)
          if (!hidden.Contains(s.App))
            list.Add(new Dictionary<string, object> { { "activity", s.App }, { "from", Stamp(s.From) }, { "to", Stamp(s.To) } });
        body["from"] = Stamp(since); body["to"] = Stamp(now); body["front"] = app; body["spans"] = list;
      }
      byte[] bytes = Encoding.UTF8.GetBytes(new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.Serialize(body));
      sending = true;
      ThreadPool.QueueUserWorkItem(delegate {
        string text;
        int status = Post("report", bytes, out text);
        here.Post(delegate { Answered(now, status, text); }, null);
      });
    }

    // Firefox's visits since hob last forgot any, all of them each time: one
    // deleted in Firefox is then deleted by hob. null: hob wants none.
    void Browse(Dictionary<string, object> asked) {
      DateTime now = DateTime.UtcNow;
      if (asked == null) { browsed = DateTime.MinValue; return; }
      if (browsing || (now >= browsed && (now - browsed).TotalSeconds < BROWSE)) return;
      DateTime from = DateTime.Parse((string)asked["from"], CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal);
      if (from >= now) return;
      var never = new List<string>();
      foreach (object name in (System.Collections.IEnumerable)asked["hidden"]) never.Add((string)name);
      browsed = now;
      browsing = true;
      ThreadPool.QueueUserWorkItem(delegate {
        string error = null;
        try {
          List<Visit> visits = Firefox.Visits(ref from, now, never);
          if (visits != null) {
            var list = new List<object>();
            foreach (Visit v in visits) list.Add(new Dictionary<string, object> { { "site", v.Site }, { "at", Stamp(v.At) } });
            var body = new Dictionary<string, object> { { "browser", "firefox" }, { "from", Stamp(from) }, { "to", Stamp(now) }, { "visits", list } };
            string text;
            int status = Post("browsing", Encoding.UTF8.GetBytes(new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.Serialize(body)), out text);
            if (status != 200) error = "hob answered " + status + " to Firefox's history";
          }
        } catch (Exception e) { error = e.Message; }
        here.Post(delegate {
          browsing = false;
          if (error != browseError) Log(error ?? "Firefox's history can be read again");
          browseError = error;
        }, null);
      });
    }

    // -> the status, or 0 when hob could not be reached.
    int Post(string what, byte[] bytes, out string text) {
      try {
        var request = (HttpWebRequest)WebRequest.Create(url + "/v1/computers/" + what);
        request.Method = "POST";
        request.ContentType = "application/json";
        request.Timeout = request.ReadWriteTimeout = 20000;
        request.AllowAutoRedirect = false;
        request.Headers["Authorization"] = "Bearer " + token;
        using (var stream = request.GetRequestStream()) stream.Write(bytes, 0, bytes.Length);
        using (var response = (HttpWebResponse)request.GetResponse()) { text = Read(response); return (int)response.StatusCode; }
      } catch (WebException e) {
        var response = e.Response as HttpWebResponse;
        if (response == null) { text = e.Message; return 0; }
        using (response) { text = Read(response); return (int)response.StatusCode; }
      } catch (Exception e) { text = e.Message; return 0; }
    }

    static string Read(HttpWebResponse response) {
      using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8)) return reader.ReadToEnd();
    }

    void Answered(DateTime sent, int status, string text) {
      sending = false;
      if (status == 401) { Log("hob no longer knows this PC: stopping"); Application.Exit(); return; }
      if (status == 200) {
        try {
          var answer = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(text);
          wanted = answer.ContainsKey("wanted") && answer["wanted"] is bool && (bool)answer["wanted"];
          var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
          if (answer.ContainsKey("hidden")) foreach (object name in (System.Collections.IEnumerable)answer["hidden"]) names.Add((string)name);
          hidden = names;
          Browse(answer.ContainsKey("browsing") ? answer["browsing"] as Dictionary<string, object> : null);
        } catch (Exception e) { status = 0; text = "an answer that is not hob's: " + e.Message; }
      }
      // Refused is not worth sending again; not reached is.
      if (status == 200 || status == 422) {
        spans.RemoveAll(delegate(Span s) { return s.To <= sent; });
        foreach (Span s in spans) if (s.From < sent) s.From = sent;
        since = sent;
      }
      if ((status != 200) != failing) {
        failing = status != 200;
        Log(failing ? "hob answered " + status + ": " + (text.Length > 200 ? text.Substring(0, 200) : text) : "reporting to " + url);
      }
    }
  }
}
