// Tells hob which app is in front on this Mac, and when no one is there
// (DAYBOOK.md, "Computers"). Its name only: no window titles, no keystrokes, no
// pictures, and so no macOS permission. Run by launchd as:
//   osascript -l JavaScript desk.js <folder holding config.json and auth>
// Windows' is Desk.cs, and the two keep the same rules.
ObjC.import('AppKit');
ObjC.import('CoreGraphics');
ObjC.bindFunction('CFMakeCollectable', ['id', ['void *']]);

const TICK = 5, REPORT = 60, IDLE = 5 * 60; // seconds
const ASLEEP = 30;                          // a longer gap between ticks: the Mac slept, or this was stopped
const MOST = 900, OLDEST = 6 * 86400;       // spans in a report, and how far back; hob takes 1000, and 7 days
const RESTART = 6 * 3600;                   // start afresh, so nothing builds up
const NEVER = /brave/i;                     // never sent, whatever hob says

const log = text => $.NSFileHandle.fileHandleWithStandardError.writeData($(new Date().toISOString() + ' ' + text + '\n').dataUsingEncoding($.NSUTF8StringEncoding));

function locked() {
    const session = ObjC.deepUnwrap($.CFMakeCollectable($.CGSessionCopyCurrentDictionary())) || {};
    return !!session.CGSSessionScreenIsLocked || !session.kCGSSessionOnConsoleKey;
}

// The app in front, or null when no one is at this Mac.
function front() {
    if (locked() || $.CGEventSourceSecondsSinceLastEventType(1, 0xFFFFFFFF) >= IDLE) return null;
    const app = $.NSWorkspace.sharedWorkspace.frontmostApplication;
    if (app.isNil()) return null;
    const bundle = ObjC.unwrap(app.bundleIdentifier) || '';
    const name = (ObjC.unwrap(app.localizedName) || '').trim().slice(0, 200);
    return !name || NEVER.test(name) || NEVER.test(bundle) || /^com\.apple\.(loginwindow|ScreenSaver)/i.test(bundle) ? null : name;
}

// -> [status, answer]; status 0 when hob could not be reached. curl reads the
// token from a file, so it is not in the process list.
function post(url, folder, body) {
    const task = $.NSTask.alloc.init, input = $.NSPipe.pipe, output = $.NSPipe.pipe;
    task.launchPath = '/usr/bin/curl';
    task.arguments = ['-sS', '-m', '20', '-H', '@' + folder + '/auth', '-H', 'Content-Type: application/json',
                      '--data-binary', '@-', '-w', '\n%{http_code}', url + '/v1/computers/report'];
    task.standardInput = input;
    task.standardOutput = output;
    task.standardError = $.NSFileHandle.fileHandleWithNullDevice;
    task.launch;
    input.fileHandleForWriting.writeData($(JSON.stringify(body)).dataUsingEncoding($.NSUTF8StringEncoding));
    input.fileHandleForWriting.closeFile;
    const said = ObjC.unwrap($.NSString.alloc.initWithDataEncoding(output.fileHandleForReading.readDataToEndOfFile, $.NSUTF8StringEncoding)) || '';
    task.waitUntilExit;
    const at = said.lastIndexOf('\n');
    const status = parseInt(said.slice(at + 1), 10) || 0;
    try { return [status, JSON.parse(said.slice(0, at))]; } catch (e) { return [status, {}]; }
}

function run(argv) {
    const folder = argv[0];
    const url = JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(folder + '/config.json', $.NSUTF8StringEncoding, null))).url;
    const started = Date.now();
    let wanted = false, hidden = [], spans = [], since = started, last = started, reported = 0, failing = false;
    const shown = app => app !== null && !hidden.includes(app.toLowerCase());
    const stamp = ms => new Date(ms).toISOString();

    for (;;) {
        const now = Date.now();
        let app = wanted ? front() : null;
        if (!shown(app)) app = null;
        if (app !== null && now > last && now - last <= ASLEEP * 1000) {
            const before = spans[spans.length - 1];
            if (before && before.activity === app && before.to === last) before.to = now;
            else spans.push({ activity: app, from: last, to: now });
        }
        last = now;

        if (now - reported >= REPORT * 1000 || now < reported) {
            reported = now;
            if (spans.length > MOST) { spans = spans.slice(-MOST); since = spans[0].from; }
            if (now - since > OLDEST * 1000 || since >= now) { since = now - 1000; spans = []; }
            const body = wanted
                ? { from: stamp(since), to: stamp(now), front: app, spans: spans.filter(s => shown(s.activity)).map(s => ({ activity: s.activity, from: stamp(s.from), to: stamp(s.to) })) }
                : {};
            const [status, answer] = post(url, folder, body);
            if (status === 401) { log('hob no longer knows this Mac: stopping'); return; }
            if (status === 200) {
                wanted = answer.wanted === true;
                hidden = (answer.hidden || []).map(name => name.toLowerCase());
            }
            // Refused is not worth sending again; not reached is.
            if (status === 200 || status === 422) { spans = []; since = now; }
            if ((status !== 200) !== failing) {
                failing = status !== 200;
                log(failing ? 'hob answered ' + status + ' ' + (answer.error || '') : 'reporting to ' + url);
            }
            if (status === 200 && now - started > RESTART * 1000) $.exit(75);
        }
        $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(TICK));
    }
}
