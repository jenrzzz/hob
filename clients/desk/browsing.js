// Tells hob which sites Safari has been to, from Safari's own history
// (DAYBOOK.md, "Browsing"): a site's name and the minute, never an address, a
// title or a search. With iCloud on, that holds the person's iPhone's too.
//
// install.sh makes this an app of its own, "Hob Browsing", which launchd opens
// every ten minutes. macOS lets nothing read Safari's history without Full Disk
// Access, and given to this app that reaches this script and no other. Changing
// this file makes it a new app to macOS, and the person must allow it again.
//
// To try it: osascript -l JavaScript browsing.js <folder holding config.json and auth> <a History.db>
ObjC.import('Foundation');

const EPOCH = 978307200;    // Safari counts seconds from 2001
const MOST = 5000;          // visits in a report, as hob takes
const HOST = /^https?:\/\/(?:[^\/@]*@)?(\[[0-9a-f:.]+\]|[^\/:?#]+)/;

const text = data => ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding)) || '';

// -> [exit status, what it said]
function command(path, args, input) {
    const task = $.NSTask.alloc.init, into = $.NSPipe.pipe, out = $.NSPipe.pipe;
    task.launchPath = path;
    task.arguments = args;
    task.standardInput = into;
    task.standardOutput = out;
    task.standardError = out;
    task.launch;
    if (input) into.fileHandleForWriting.writeData($(input).dataUsingEncoding($.NSUTF8StringEncoding));
    into.fileHandleForWriting.closeFile;
    const said = text(out.fileHandleForReading.readDataToEndOfFile);
    task.waitUntilExit;
    return [task.terminationStatus, said];
}

// curl reads the token from a file, so it is not in the process list.
function post(url, folder, path, body) {
    const said = command('/usr/bin/curl', ['-sS', '-m', '30', '-H', '@' + folder + '/auth', '-H', 'Content-Type: application/json',
                                           '--data-binary', '@-', '-w', '\n%{http_code}', url + path], JSON.stringify(body))[1];
    const at = said.lastIndexOf('\n');
    if (said.slice(at + 1) !== '200') throw new Error('hob answered ' + said.slice(-200));
    return JSON.parse(said.slice(0, at));
}

function browse(folder, history) {
    const url = JSON.parse(ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(folder + '/config.json', $.NSUTF8StringEncoding, null))).url;
    const wanted = post(url, folder, '/v1/computers/report', {}).browsing;
    if (!wanted) return 'browsing is not switched on in the Hob app';

    const now = Date.now();
    let from = Date.parse(wanted.from);
    if (from >= now) return 'nothing yet';
    // A page that only sent the browser on to another is not one visited.
    const [status, said] = command('/usr/bin/sqlite3', ['-readonly', '-separator', ' ', '-cmd', '.timeout 5000', history,
        'SELECT v.visit_time, i.url FROM history_visits v JOIN history_items i ON i.id = v.history_item ' +
        'WHERE v.visit_time >= ' + (from / 1000 - EPOCH) + ' AND v.visit_time <= ' + (now / 1000 - EPOCH) +
        " AND v.load_successful AND v.redirect_destination IS NULL AND i.url LIKE 'http%' ORDER BY v.visit_time DESC"]);
    if (status !== 0) throw new Error("can't read Safari's history. Has Hob Browsing been given Full Disk Access? " + said.slice(0, 200));

    const seen = new Set();
    let visits = [];
    for (const line of said.split('\n')) {
        const gap = line.indexOf(' ');
        const site = ((line.slice(gap + 1).toLowerCase().match(HOST) || [])[1] || '').replace(/\.$/, '').replace(/^www\./, '');
        if (!site || wanted.hidden.some(name => site === name || site.endsWith('.' + name))) continue;
        const at = Math.floor((parseFloat(line.slice(0, gap)) + EPOCH) / 60) * 60000;
        const key = at + ' ' + site;
        if (seen.has(key)) continue;
        seen.add(key);
        visits.push({ site: site, at: at });
        // More than hob takes: the newest, and only of the time they cover.
        if (visits.length > MOST) { from = at + 60000; visits = visits.filter(visit => visit.at > at); break; }
    }
    const stamp = ms => new Date(ms).toISOString();
    post(url, folder, '/v1/computers/browsing',
         { browser: 'safari', from: stamp(from), to: stamp(now), visits: visits.map(visit => ({ site: visit.site, at: stamp(visit.at) })) });
    return 'told ' + url;
}

function run(argv) {
    const home = ObjC.unwrap($.NSHomeDirectory());
    const given = argv || [];
    const folder = given[0] || home + '/Library/Application Support/hob-desk';
    let result;
    try { result = browse(folder, given[1] || home + '/Library/Safari/History.db'); } catch (e) { result = 'trouble: ' + e.message; }
    // The last time only, and never a site.
    $(new Date().toISOString() + ' ' + result + '\n').writeToFileAtomicallyEncodingError(folder + '/browsing.log', true, $.NSUTF8StringEncoding, null);
}
