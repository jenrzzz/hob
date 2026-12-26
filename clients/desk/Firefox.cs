// Which sites Firefox has been to on this PC, from its own history (DAYBOOK.md,
// "Browsing"): a site's name and the minute, never an address, a title or a
// search. Desk.cs asks for it when hob wants it. Safari's is browsing.js.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace HobDesk {
  public class Visit { public string Site; public DateTime At; }

  public static class Firefox {
    const int MOST = 5000;   // visits in a report, as hob takes
    const int OK = 0, ROW = 100, DONE = 101, READONLY = 1;
    static readonly DateTime Epoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);

    // Windows' own SQLite.
    [DllImport("winsqlite3.dll")] static extern int sqlite3_open_v2(byte[] file, out IntPtr db, int flags, IntPtr vfs);
    [DllImport("winsqlite3.dll")] static extern int sqlite3_close_v2(IntPtr db);
    [DllImport("winsqlite3.dll")] static extern int sqlite3_busy_timeout(IntPtr db, int ms);
    [DllImport("winsqlite3.dll")] static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int bytes, out IntPtr statement, IntPtr tail);
    [DllImport("winsqlite3.dll")] static extern int sqlite3_bind_int64(IntPtr statement, int index, long value);
    [DllImport("winsqlite3.dll")] static extern int sqlite3_step(IntPtr statement);
    [DllImport("winsqlite3.dll")] static extern long sqlite3_column_int64(IntPtr statement, int column);
    [DllImport("winsqlite3.dll")] static extern IntPtr sqlite3_column_text16(IntPtr statement, int column);
    [DllImport("winsqlite3.dll")] static extern int sqlite3_finalize(IntPtr statement);

    public static string Profiles = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), @"Mozilla\Firefox\Profiles");

    // Every visit from `from` to `to`, newest first, a site once a minute; or
    // null with no Firefox here. A history that can't be read throws, since
    // hob would take what is missing for deleted. More than hob takes: the
    // newest, and `from` moves up to the time they cover.
    public static List<Visit> Visits(ref DateTime from, DateTime to, ICollection<string> hidden) {
      var visits = new List<Visit>();
      bool any = false;
      if (Directory.Exists(Profiles))
        foreach (string profile in Directory.GetDirectories(Profiles)) {
          string file = Path.Combine(profile, "places.sqlite");
          if (!File.Exists(file)) continue;
          any = true;
          Read(file, from, to, hidden, visits);
        }
      if (!any) return null;
      visits.Sort(delegate(Visit a, Visit b) { return b.At.CompareTo(a.At); });
      var seen = new HashSet<string>();
      visits.RemoveAll(delegate(Visit v) { return !seen.Add(v.At.Ticks + " " + v.Site); });
      if (visits.Count > MOST) {
        DateTime cut = visits[MOST].At;
        visits.RemoveAll(delegate(Visit v) { return v.At <= cut; });
        from = cut.AddMinutes(1);
      }
      return visits;
    }

    static void Read(string file, DateTime from, DateTime to, ICollection<string> hidden, List<Visit> visits) {
      IntPtr db, statement = IntPtr.Zero;
      int status = sqlite3_open_v2(Encoding.UTF8.GetBytes(file + "\0"), out db, READONLY, IntPtr.Zero);
      try {
        if (status != OK) throw new Exception("Firefox's history would not open: " + status);
        sqlite3_busy_timeout(db, 5000);
        // Hidden: a page that only sent the browser on to another. 4, 7 and 8: something in a page, a download, a frame.
        byte[] sql = Encoding.UTF8.GetBytes("SELECT v.visit_date, p.url FROM moz_historyvisits v JOIN moz_places p ON p.id = v.place_id " +
          "WHERE v.visit_date >= ? AND v.visit_date <= ? AND p.hidden = 0 AND v.visit_type NOT IN (4, 7, 8) AND p.url LIKE 'http%'\0");
        status = sqlite3_prepare_v2(db, sql, -1, out statement, IntPtr.Zero);
        if (status != OK) throw new Exception("Firefox's history could not be read: " + status);
        sqlite3_bind_int64(statement, 1, (from - Epoch).Ticks / 10);
        sqlite3_bind_int64(statement, 2, (to - Epoch).Ticks / 10);
        while ((status = sqlite3_step(statement)) == ROW) {
          Uri uri;
          if (!Uri.TryCreate(Marshal.PtrToStringUni(sqlite3_column_text16(statement, 1)), UriKind.Absolute, out uri)) continue;
          string site = uri.Host.ToLowerInvariant().TrimEnd('.');
          if (site.StartsWith("www.")) site = site.Substring(4);
          if (site == "" || Hidden(hidden, site)) continue;
          long minute = sqlite3_column_int64(statement, 0) / 60000000;
          visits.Add(new Visit { Site = site, At = Epoch.AddMinutes(minute) });
        }
        if (status != DONE) throw new Exception("Firefox's history could not be read: " + status);
      } finally {
        if (statement != IntPtr.Zero) sqlite3_finalize(statement);
        if (db != IntPtr.Zero) sqlite3_close_v2(db);
      }
    }

    static bool Hidden(ICollection<string> hidden, string site) {
      foreach (string name in hidden) if (site == name || site.EndsWith("." + name, StringComparison.Ordinal)) return true;
      return false;
    }
  }
}
