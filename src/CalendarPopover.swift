import Cocoa
import WebKit

private let calConfDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".config/swiftbar-switch")

private let calWeekdaysZh = ["日", "一", "二", "三", "四", "五", "六"]

struct HolidayInfo: Codable {
    let name: String
    let isOffDay: Bool
}

private func calCacheFile(for year: Int) -> URL {
    calConfDir.appendingPathComponent("holidays_\(year).json")
}

private func calParseHolidayData(_ data: Data) -> [String: HolidayInfo] {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let days = obj["days"] as? [[String: Any]] else {
        return [:]
    }
    var out: [String: HolidayInfo] = [:]
    for item in days {
        if let d = item["date"] as? String {
            let name = item["name"] as? String ?? ""
            let isOff = item["isOffDay"] as? Bool ?? true
            out[d] = HolidayInfo(name: name, isOffDay: isOff)
        }
    }
    return out
}

private func calLoadCachedHolidays(year: Int) -> [String: HolidayInfo]? {
    guard let data = try? Data(contentsOf: calCacheFile(for: year)) else { return nil }
    return calParseHolidayData(data)
}

private func calFetchHolidays(year: Int, completion: @escaping ([String: HolidayInfo]) -> Void) {
    guard let url = URL(string: "https://cdn.jsdelivr.net/gh/NateScarlet/holiday-cn@master/\(year).json") else {
        completion([:])
        return
    }
    var req = URLRequest(url: url, timeoutInterval: 6)
    req.setValue("MacKit-Calendar/1.0", forHTTPHeaderField: "User-Agent")
    URLSession.shared.dataTask(with: req) { data, _, _ in
        guard let data = data else {
            completion([:])
            return
        }
        try? FileManager.default.createDirectory(at: calConfDir, withIntermediateDirectories: true)
        try? data.write(to: calCacheFile(for: year), options: .atomic)
        completion(calParseHolidayData(data))
    }.resume()
}

private func calResolvedAccentRGB(for appearanceName: NSAppearance.Name) -> (r: Int, g: Int, b: Int) {
    var rgb = (0, 122, 255)
    let app = NSAppearance(named: appearanceName) ?? NSApp.effectiveAppearance
    app.performAsCurrentDrawingAppearance {
        if let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) {
            rgb = (
                Int((c.redComponent * 255).rounded()),
                Int((c.greenComponent * 255).rounded()),
                Int((c.blueComponent * 255).rounded())
            )
        }
    }
    return rgb
}

private func buildCalendarHTML(holidays: [String: HolidayInfo], todayIso: String) -> String {
    var dictForJson: [String: [String: Any]] = [:]
    for (k, v) in holidays {
        dictForJson[k] = ["name": v.name, "isOffDay": v.isOffDay]
    }
    let jsonData = (try? JSONSerialization.data(withJSONObject: dictForJson, options: [])) ?? Data("{}".utf8)
    let holidaysJson = String(data: jsonData, encoding: .utf8) ?? "{}"

    let lightAcc = calResolvedAccentRGB(for: .aqua)
    let darkAcc = calResolvedAccentRGB(for: .darkAqua)

    return """
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<style>
  :root {
    --text: #1d1d1f;
    --text-sec: #515154;
    --text-muted: #86868b;
    --text-dim: rgba(60, 60, 67, 0.28);
    --surface: rgba(0, 0, 0, 0.045);
    --surface-hover: rgba(0, 0, 0, 0.085);
    --border: rgba(0, 0, 0, 0.08);
    --accent: rgb(\(lightAcc.r), \(lightAcc.g), \(lightAcc.b));
    --accent-soft: rgba(\(lightAcc.r), \(lightAcc.g), \(lightAcc.b), 0.14);
    --off: #28b446;
    --off-bg: rgba(40, 180, 70, 0.13);
    --work: #ff3b30;
    --work-bg: rgba(255, 59, 48, 0.13);
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --text: #f5f5f7;
      --text-sec: #d1d1d6;
      --text-muted: #98989d;
      --text-dim: rgba(235, 235, 245, 0.24);
      --surface: rgba(255, 255, 255, 0.07);
      --surface-hover: rgba(255, 255, 255, 0.13);
      --border: rgba(255, 255, 255, 0.1);
      --accent: rgb(\(darkAcc.r), \(darkAcc.g), \(darkAcc.b));
      --accent-soft: rgba(\(darkAcc.r), \(darkAcc.g), \(darkAcc.b), 0.24);
      --off: #30d158;
      --off-bg: rgba(48, 209, 88, 0.18);
      --work: #ff453a;
      --work-bg: rgba(255, 69, 58, 0.18);
    }
  }
  * {
    box-sizing: border-box;
    user-select: none;
    -webkit-user-select: none;
    -webkit-font-smoothing: antialiased;
  }
  html, body {
    margin: 0;
    padding: 0;
    background: transparent;
    color: var(--text);
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif;
    font-size: 13px;
    line-height: 1.35;
    overflow: hidden;
  }
  .wrap {
    padding: 16px 16px 14px;
    display: flex;
    flex-direction: column;
    height: 100vh;
  }
  .header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    margin-bottom: 12px;
  }
  .month-title {
    font-size: 16px;
    font-weight: 600;
    letter-spacing: -0.2px;
    display: flex;
    align-items: baseline;
    gap: 5px;
  }
  .month-title .year {
    font-weight: 500;
    color: var(--text-muted);
    font-size: 14px;
  }
  .nav { display: flex; align-items: center; gap: 4px; }
  .btn {
    border: none;
    background: var(--surface);
    color: var(--text);
    border-radius: 7px;
    height: 26px;
    padding: 0 9px;
    font-size: 12px;
    font-weight: 500;
    cursor: pointer;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    transition: background 0.12s ease, transform 0.08s ease;
  }
  .btn:hover { background: var(--surface-hover); }
  .btn:active { transform: scale(0.95); }
  .btn-icon { width: 26px; padding: 0; }
  .btn-icon svg {
    width: 12px; height: 12px;
    stroke: currentColor; stroke-width: 2.2;
    fill: none; stroke-linecap: round; stroke-linejoin: round;
  }
  .weekdays {
    display: grid;
    grid-template-columns: repeat(7, 1fr);
    text-align: center;
    font-size: 11px;
    font-weight: 500;
    color: var(--text-muted);
    margin-bottom: 6px;
  }
  .weekdays .wknd { opacity: 0.72; }
  .grid {
    display: grid;
    grid-template-columns: repeat(7, 1fr);
    grid-template-rows: repeat(6, 42px);
    gap: 2px;
  }
  .cell {
    position: relative;
    border-radius: 9px;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 1px;
    cursor: pointer;
    transition: background 0.12s ease;
  }
  .cell:hover { background: var(--surface); }
  .cell.other .num { color: var(--text-dim); }
  .cell.other .lunar { color: var(--text-dim); }
  .cell.wknd:not(.other):not(.today) .num { color: var(--text-muted); }
  .cell.selected:not(.today) { background: var(--accent-soft); }
  .cell.selected:not(.today) .num { color: var(--accent); font-weight: 600; }
  .cell.selected:not(.today) .lunar { color: var(--accent); opacity: 0.85; }
  .cell.today .num {
    background: var(--accent);
    color: #fff;
    font-weight: 600;
    box-shadow: 0 1px 5px var(--accent-soft);
  }
  .num {
    width: 22px; height: 22px; border-radius: 50%;
    display: flex; align-items: center; justify-content: center;
    font-size: 12.5px; font-variant-numeric: tabular-nums;
  }
  .lunar {
    font-size: 9px;
    line-height: 1.1;
    min-height: 10px;
    color: var(--text-muted);
    white-space: nowrap;
    letter-spacing: -0.2px;
  }
  .lunar.fest, .lunar.term {
    color: var(--accent);
    font-weight: 500;
  }
  .dot {
    position: absolute;
    top: 4px; right: 5px;
    width: 4.5px; height: 4.5px; border-radius: 50%;
    background: transparent;
  }
  .dot.off { background: var(--off); }
  .dot.work { background: var(--work); }
  .cell.other .dot { opacity: 0.4; }
  .meta-bar {
    display: flex; align-items: center; justify-content: space-between;
    margin-top: 8px; padding-top: 9px; border-top: 1px solid var(--border);
    font-size: 11px; color: var(--text-muted);
  }
  .legend { display: flex; align-items: center; gap: 12px; }
  .legend-item { display: inline-flex; align-items: center; gap: 5px; }
  .legend-dot { width: 6px; height: 6px; border-radius: 50%; flex-shrink: 0; }
  .legend-dot.off { background: var(--off); }
  .legend-dot.work { background: var(--work); }
  .detail-card {
    margin-top: 8px; padding: 8px 11px; border-radius: 9px;
    background: var(--surface); display: flex; align-items: center;
    justify-content: space-between; gap: 8px; font-size: 12.5px;
  }
  .detail-left { display: flex; flex-direction: column; gap: 2px; }
  .detail-date { font-weight: 500; color: var(--text); }
  .detail-lunar { font-size: 11px; color: var(--text-muted); }
  .pill { font-size: 11px; font-weight: 600; padding: 2px 7px; border-radius: 5px; }
  .pill.off { color: var(--off); background: var(--off-bg); }
  .pill.work { color: var(--work); background: var(--work-bg); }
  .pill.normal { color: var(--text-muted); background: var(--surface-hover); }
  .section {
    margin-top: 10px; padding-top: 9px; border-top: 1px solid var(--border);
    flex: 1; overflow: hidden;
  }
  .section-title { font-size: 11px; font-weight: 500; color: var(--text-muted); margin-bottom: 6px; }
  .list { display: flex; flex-direction: column; gap: 5px; }
  .row { display: flex; align-items: center; justify-content: space-between; font-size: 12px; }
  .row-left { display: flex; align-items: center; gap: 6px; color: var(--text-sec); }
  .row-right { color: var(--text-muted); font-size: 11.5px; font-variant-numeric: tabular-nums; }
</style>
</head>
<body>
<div class="wrap">
  <div class="header">
    <div class="month-title" id="monthTitle"></div>
    <div class="nav">
      <button class="btn" id="btnToday">今天</button>
      <button class="btn btn-icon" id="btnPrev">
        <svg viewBox="0 0 12 12"><polyline points="7.5,2 3.5,6 7.5,10"/></svg>
      </button>
      <button class="btn btn-icon" id="btnNext">
        <svg viewBox="0 0 12 12"><polyline points="4.5,2 8.5,6 4.5,10"/></svg>
      </button>
    </div>
  </div>
  <div class="weekdays">
    <div>一</div><div>二</div><div>三</div><div>四</div><div>五</div>
    <div class="wknd">六</div><div class="wknd">日</div>
  </div>
  <div class="grid" id="grid"></div>
  <div class="meta-bar">
    <div class="legend">
      <span class="legend-item"><span class="legend-dot off"></span>法定放假</span>
      <span class="legend-item"><span class="legend-dot work"></span>调休补班</span>
    </div>
    <span id="monthSummary"></span>
  </div>
  <div class="detail-card" id="detail"></div>
  <div class="section">
    <div class="section-title" id="listTitle"></div>
    <div class="list" id="holidayList"></div>
  </div>
</div>
<script>
const HOLIDAYS = \(holidaysJson);
const TODAY_ISO = "\(todayIso)";
const WD_ZH = ["日", "一", "二", "三", "四", "五", "六"];
function pad(n) { return String(n).padStart(2, "0"); }
function toIso(y, m, d) { return `${y}-${pad(m)}-${pad(d)}`; }
function parseIso(s) { const [y, m, d] = s.split("-").map(Number); return new Date(y, m - 1, d); }
function diffDays(a, b) { return Math.round((parseIso(b) - parseIso(a)) / 86400000); }
const todayDate = parseIso(TODAY_ISO);
let viewYear = todayDate.getFullYear(), viewMonth = todayDate.getMonth() + 1, selectedIso = TODAY_ISO;

function groupHolidays(fy, fm) {
  const keys = Object.keys(HOLIDAYS).sort(), groups = [];
  for (const ds of keys) {
    const [y, m] = ds.split("-").map(Number);
    if (fy !== null && y !== fy) continue;
    if (fm !== null && m !== fm) continue;
    const info = HOLIDAYS[ds], last = groups[groups.length - 1];
    if (last && last.name === info.name && last.isOffDay === info.isOffDay && diffDays(last.end, ds) === 1) {
      last.end = ds; last.days += 1;
    } else {
      groups.push({ name: info.name, isOffDay: info.isOffDay, start: ds, end: ds, days: 1 });
    }
  }
  return groups;
}
function fmtRange(s, e) {
  const [, sm, sd] = s.split("-"), [, em, ed] = e.split("-");
  return s === e ? `${sm}/${sd}` : `${sm}/${sd}-${em}/${ed}`;
}
const LUNAR_DAYS = ["","初一","初二","初三","初四","初五","初六","初七","初八","初九","初十","十一","十二","十三","十四","十五","十六","十七","十八","十九","二十","廿一","廿二","廿三","廿四","廿五","廿六","廿七","廿八","廿九","三十"];
const LUNAR_FESTIVALS = {
  "正月-1": "春节", "正月-15": "元宵", "五月-5": "端午",
  "七月-7": "七夕", "七月-15": "中元", "八月-15": "中秋",
  "九月-9": "重阳", "腊月-8": "腊八", "腊月-23": "小年"
};
const SOLAR_TERMS = [
  "小寒","大寒","立春","雨水","惊蛰","春分",
  "清明","谷雨","立夏","小满","芒种","夏至",
  "小暑","大暑","立秋","处暑","白露","秋分",
  "寒露","霜降","立冬","小雪","大雪","冬至"
];
const SOLAR_TERM_INFO = [
  0,21208,42467,63836,85337,107014,128867,150921,173149,195551,218072,240693,
  263343,285989,308563,331033,353350,375494,397447,419210,440795,462224,483532,504758
];
function getSolarTerm(y, m, d) {
  const baseUTC = Date.UTC(1900, 0, 6, 2, 5);
  const yearMs = 31556925974.7 * (y - 1900);
  for (let offset = 0; offset < 2; offset++) {
    const idx = (m - 1) * 2 + offset;
    const cst = new Date(baseUTC + yearMs + SOLAR_TERM_INFO[idx] * 60000 + 8 * 3600000);
    if (cst.getUTCMonth() + 1 === m && cst.getUTCDate() === d) return SOLAR_TERMS[idx];
  }
  return "";
}
const lunarFmt = new Intl.DateTimeFormat("zh-CN-u-ca-chinese", { year: "numeric", month: "long", day: "numeric" });
const lunarCache = new Map();
function getLunar(dt) {
  const y = dt.getFullYear(), m = dt.getMonth() + 1, d = dt.getDate();
  const key = `${y}-${m}-${d}`;
  if (lunarCache.has(key)) return lunarCache.get(key);
  const parts = lunarFmt.formatToParts(dt);
  let yearName = "", monthName = "", dayNum = 1;
  for (const p of parts) {
    if (p.type === "yearName") yearName = p.value;
    else if (p.type === "month") monthName = p.value;
    else if (p.type === "day") dayNum = parseInt(p.value, 10) || 1;
  }
  const dayStr = LUNAR_DAYS[dayNum] || String(dayNum);
  const cleanMonth = monthName.replace(/^闰/, "");
  let fest = LUNAR_FESTIVALS[`${cleanMonth}-${dayNum}`] || "";
  if (!fest && cleanMonth === "腊月" && (dayNum === 29 || dayNum === 30)) {
    const nextDay = new Date(y, m - 1, d + 1);
    const nextParts = lunarFmt.formatToParts(nextDay);
    const nextM = (nextParts.find(p => p.type === "month") || {}).value || "";
    const nextD = parseInt((nextParts.find(p => p.type === "day") || {}).value, 10) || 0;
    if (nextM === "正月" && nextD === 1) fest = "除夕";
  }
  const term = getSolarTerm(y, m, d);
  // Apple Calendar style: only show grid label on festival, solar term, or 1st day of lunar month
  const label = fest || term || (dayNum === 1 ? monthName : "");
  const extras = [fest, term].filter(Boolean).join(" · ");
  const full = `农历${yearName ? yearName + "年 " : ""}${monthName}${dayStr}${extras ? " · " + extras : ""}`;
  const res = { label, full, isFest: Boolean(fest), isTerm: Boolean(term) };
  lunarCache.set(key, res);
  return res;
}
function renderDetail(iso) {
  const dt = parseIso(iso), info = HOLIDAYS[iso], wd = WD_ZH[dt.getDay()];
  const lunar = getLunar(dt);
  const dateText = `${dt.getFullYear()}年${dt.getMonth() + 1}月${dt.getDate()}日 周${wd}`;
  let cls = "normal", txt = (dt.getDay() === 0 || dt.getDay() === 6) ? "周末" : "工作日";
  if (info) { cls = info.isOffDay ? "off" : "work"; txt = info.isOffDay ? `休 · ${info.name}` : `班 · ${info.name}`; }
  document.getElementById("detail").innerHTML = `<div class="detail-left"><span class="detail-date">${dateText}</span><span class="detail-lunar">${lunar.full}</span></div><span class="pill ${cls}">${txt}</span>`;
}
function render() {
  document.getElementById("monthTitle").innerHTML = `<span>${viewMonth}月</span><span class="year">${viewYear}</span>`;
  const grid = document.getElementById("grid"); grid.innerHTML = "";
  const firstDay = new Date(viewYear, viewMonth - 1, 1);
  const startOffset = (firstDay.getDay() + 6) % 7;
  const daysInMonth = new Date(viewYear, viewMonth, 0).getDate();
  const prevMonthDays = new Date(viewYear, viewMonth - 1, 0).getDate();
  let offCount = 0, workCount = 0;
  for (let i = 0; i < 42; i++) {
    let y = viewYear, m = viewMonth, d, isOther = false;
    if (i < startOffset) { isOther = true; d = prevMonthDays - startOffset + i + 1; m = viewMonth - 1; if (m < 1) { m = 12; y -= 1; } }
    else if (i >= startOffset + daysInMonth) { isOther = true; d = i - startOffset - daysInMonth + 1; m = viewMonth + 1; if (m > 12) { m = 1; y += 1; } }
    else { d = i - startOffset + 1; }
    const iso = toIso(y, m, d), info = HOLIDAYS[iso], col = i % 7;
    if (!isOther && info) { if (info.isOffDay) offCount++; else workCount++; }
    const cell = document.createElement("div"); cell.className = "cell";
    if (isOther) cell.classList.add("other");
    if (col >= 5) cell.classList.add("wknd");
    if (iso === TODAY_ISO) cell.classList.add("today");
    if (iso === selectedIso) cell.classList.add("selected");
    const numEl = document.createElement("div"); numEl.className = "num"; numEl.textContent = d;
    const lunar = getLunar(new Date(y, m - 1, d));
    const lunarEl = document.createElement("div");
    lunarEl.className = "lunar" + (lunar.isFest ? " fest" : (lunar.isTerm ? " term" : ""));
    lunarEl.textContent = lunar.label;
    const dotEl = document.createElement("div"); dotEl.className = "dot";
    if (info) dotEl.classList.add(info.isOffDay ? "off" : "work");
    cell.appendChild(numEl); cell.appendChild(lunarEl); cell.appendChild(dotEl);
    cell.addEventListener("click", () => { selectedIso = iso; if (isOther) { viewYear = y; viewMonth = m; } render(); });
    grid.appendChild(cell);
  }
  const parts = []; if (offCount) parts.push(`休 ${offCount} 天`); if (workCount) parts.push(`班 ${workCount} 天`);
  document.getElementById("monthSummary").textContent = parts.length ? parts.join(" · ") : "本月无调休";
  renderDetail(selectedIso);
  const monthGroups = groupHolidays(viewYear, viewMonth);
  const listTitle = document.getElementById("listTitle"), listEl = document.getElementById("holidayList");
  listEl.innerHTML = "";
  if (monthGroups.length > 0) {
    listTitle.textContent = `${viewMonth}月节假日与调休`;
    for (const g of monthGroups.slice(0, 4)) {
      const row = document.createElement("div"); row.className = "row";
      const cls = g.isOffDay ? "off" : "work", label = g.isOffDay ? "休" : "班";
      const extra = g.isOffDay && g.days > 1 ? ` · ${g.days}天` : "";
      row.innerHTML = `<div class="row-left"><span class="legend-dot ${cls}"></span><span>${g.name}（${label}）</span></div><div class="row-right">${fmtRange(g.start, g.end)}${extra}</div>`;
      listEl.appendChild(row);
    }
  } else {
    listTitle.textContent = "近期法定节假日";
    const upcoming = groupHolidays(null, null).filter(g => g.isOffDay && g.end >= TODAY_ISO).slice(0, 3);
    for (const g of upcoming) {
      const row = document.createElement("div"); row.className = "row";
      const diff = diffDays(TODAY_ISO, g.start);
      const right = diff <= 0 ? "假期中" : `还有 ${diff} 天 · ${fmtRange(g.start, g.end)}`;
      row.innerHTML = `<div class="row-left"><span class="legend-dot off"></span><span>${g.name}</span></div><div class="row-right">${right}</div>`;
      listEl.appendChild(row);
    }
  }
}
document.getElementById("btnPrev").addEventListener("click", () => { viewMonth -= 1; if (viewMonth < 1) { viewMonth = 12; viewYear -= 1; } render(); });
document.getElementById("btnNext").addEventListener("click", () => { viewMonth += 1; if (viewMonth > 12) { viewMonth = 1; viewYear += 1; } render(); });
document.getElementById("btnToday").addEventListener("click", () => { viewYear = todayDate.getFullYear(); viewMonth = todayDate.getMonth() + 1; selectedIso = TODAY_ISO; render(); });
render();
</script>
</body>
</html>
"""
}

private final class CalendarWebVC: NSViewController {
    private var webView: WKWebView!

    override func loadView() {
        let size = NSSize(width: 316, height: 492)
        let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        fx.material = .popover
        fx.blendingMode = .behindWindow
        fx.state = .active

        webView = WKWebView(frame: fx.bounds, configuration: WKWebViewConfiguration())
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        fx.addSubview(webView)
        self.view = fx
    }

    func updateContent(holidays: [String: HolidayInfo], todayIso: String) {
        webView.loadHTMLString(buildCalendarHTML(holidays: holidays, todayIso: todayIso), baseURL: nil)
    }

    func syncSystemAccentColor() {
        let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let acc = calResolvedAccentRGB(for: isDark ? .darkAqua : .aqua)
        let alpha = isDark ? "0.24" : "0.14"
        let js = """
        document.documentElement.style.setProperty('--accent', 'rgb(\(acc.r), \(acc.g), \(acc.b))');
        document.documentElement.style.setProperty('--accent-soft', 'rgba(\(acc.r), \(acc.g), \(acc.b), \(alpha))');
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}

final class CalendarMenuController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let vc: CalendarWebVC
    private var globalMonitor: Any?
    private var holidays: [String: HolidayInfo] = [:]
    private var lastRenderedDay: String = ""
    private var lastGlobalCloseTime: TimeInterval = 0
    var onWillOpen: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "com.local.mackit.calendar"

        vc = CalendarWebVC()
        _ = vc.view

        popover = NSPopover()
        popover.contentSize = NSSize(width: 316, height: 492)
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.contentViewController = vc

        super.init()
        popover.delegate = self

        if let btn = statusItem.button {
            btn.target = self
            btn.action = #selector(handleClick)
            btn.sendAction(on: [.leftMouseDown, .rightMouseUp])
        }

        loadAllHolidays()
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.checkDateChange()
        }
    }

    private func todayIso() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func updateTitle() {
        let now = Date()
        let cal = Calendar.current
        let m = cal.component(.month, from: now)
        let d = cal.component(.day, from: now)
        let wd = calWeekdaysZh[cal.component(.weekday, from: now) - 1]
        let iso = todayIso()
        var badge = ""
        if let info = holidays[iso] {
            badge = info.isOffDay ? " 休" : " 班"
        }
        let title = String(format: "%02d/%02d 周%@%@", m, d, wd, badge)
        if let btn = statusItem.button {
            let img = NSImage(systemSymbolName: "calendar", accessibilityDescription: "日历")
            img?.isTemplate = true
            btn.image = img
            btn.imagePosition = .imageLeading
            btn.title = " " + title
        }
    }

    private func loadAllHolidays() {
        let year = Calendar.current.component(.year, from: Date())
        var missing: [Int] = []
        for y in [year - 1, year, year + 1] {
            if let cached = calLoadCachedHolidays(year: y) {
                for (k, v) in cached { holidays[k] = v }
            } else {
                missing.append(y)
            }
        }
        lastRenderedDay = todayIso()
        updateTitle()
        vc.updateContent(holidays: holidays, todayIso: lastRenderedDay)

        for y in missing {
            calFetchHolidays(year: y) { [weak self] fetched in
                guard let self = self, !fetched.isEmpty else { return }
                DispatchQueue.main.async {
                    for (k, v) in fetched { self.holidays[k] = v }
                    self.updateTitle()
                    self.vc.updateContent(holidays: self.holidays, todayIso: self.todayIso())
                }
            }
        }
    }

    private func checkDateChange() {
        let iso = todayIso()
        if iso != lastRenderedDay { loadAllHolidays() }
    }

    @objc private func handleClick() {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp {
            closePopover()
            let menu = NSMenu()
            let openCal = NSMenuItem(title: "打开系统日历", action: #selector(openSystemCalendar), keyEquivalent: "")
            openCal.target = self
            menu.addItem(openCal)
            let refresh = NSMenuItem(title: "刷新节假日数据", action: #selector(refreshHolidays), keyEquivalent: "")
            refresh.target = self
            menu.addItem(refresh)
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        if popover.isShown {
            closePopover()
            return
        }
        if now - lastGlobalCloseTime < 0.08 { return }
        openPopover()
    }

    @objc private func openSystemCalendar() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }

    @objc private func refreshHolidays() {
        let year = Calendar.current.component(.year, from: Date())
        for y in [year, year + 1] {
            calFetchHolidays(year: y) { [weak self] fetched in
                guard let self = self else { return }
                DispatchQueue.main.async {
                    for (k, v) in fetched { self.holidays[k] = v }
                    self.updateTitle()
                    self.vc.updateContent(holidays: self.holidays, todayIso: self.todayIso())
                }
            }
        }
    }

    private func openPopover() {
        guard let btn = statusItem.button else { return }
        onWillOpen?()
        checkDateChange()
        vc.syncSystemAccentColor()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        stopMonitor()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self = self, self.popover.isShown else { return }
            self.globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.lastGlobalCloseTime = ProcessInfo.processInfo.systemUptime
                self?.closePopover()
            }
        }
    }

    func closePopover() {
        stopMonitor()
        if popover.isShown { popover.performClose(nil) }
    }

    private func stopMonitor() {
        if let m = globalMonitor {
            NSEvent.removeMonitor(m)
            globalMonitor = nil
        }
    }

    func popoverShouldDetach(_ popover: NSPopover) -> Bool { false }
}
