import Cocoa

enum Mode: String { case copy, codex, claude }
guard let arg = CommandLine.arguments.dropFirst().first, let mode = Mode(rawValue: arg) else {
  print("Usage: SlackLink copy|codex|claude [--test|--stats]")
  exit(2)
}

func draft(_ link: String) -> URL? {
  guard let parts = URLComponents(string: link), parts.scheme == "https",
    parts.host?.hasSuffix(".slack.com") == true,
    parts.user == nil, parts.password == nil, parts.port == nil,
    parts.percentEncodedPath.range(
      of: #"^/archives/[A-Z0-9]+/p[0-9]{16,}$"#, options: .regularExpression) != nil,
    link.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
  else { return nil }
  if mode == .copy { return parts.url }
  var url = URLComponents(string: mode == .codex ? "codex://threads/new" : "claude://code/new")!
  url.queryItems = [URLQueryItem(name: mode == .codex ? "prompt" : "q", value: link)]
  url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
  return url.url
}

let logFile = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
  .appendingPathComponent(mode.rawValue + "-last-run.log")
var trace: [String] = []
func record(_ step: String) {
  trace.append(step)
  try? trace.joined(separator: "\n").write(to: logFile, atomically: true, encoding: .utf8)
}
let started = ProcessInfo.processInfo.systemUptime
func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - started) * 1000) }
var attempts = 0
var reads = 0
var hits = 0
func finish(_ outcome: String) {
  let ms = elapsed()
  record("outcome=\(outcome) ms=\(ms) attempts=\(attempts) reads=\(reads) cacheHits=\(hits)")
  let file = logFile.deletingLastPathComponent().appendingPathComponent(
    mode.rawValue + "-performance.tsv")
  let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
  let row = "\(outcome)\t\(ms)\t\(attempts)\t\(reads)\t\(hits)"
  let rows = old.split(separator: "\n").suffix(99).map(String.init) + [row]
  try? (rows.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
}
if CommandLine.arguments.contains("--stats") {
  let file = logFile.deletingLastPathComponent().appendingPathComponent(
    mode.rawValue + "-performance.tsv")
  let rows = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map {
    $0.split(separator: "\t")
  }.filter { $0.count == 5 }
  let ok = rows.filter { $0[0] == "timestamp" || $0[0] == "clipboard" }
  let times = ok.compactMap { Int($0[1]) }.sorted()
  print(
    "\(ok.count)/\(rows.count) runs succeeded, \(ok.filter { $0[2] == "1" }.count) on first attempt"
  )
  if !times.isEmpty {
    let median = (Double(times[(times.count - 1) / 2]) + Double(times[times.count / 2])) / 2
    print("Median \(median) ms, p95 \(times[(times.count*95-1)/100]) ms")
  }
  exit(0)
}
struct Key: Hashable {
  let node: AXUIElement
  let name: String
}
var cache: [Key: CFTypeRef]? = nil
func fail(_ message: String) -> Never {
  record(message)
  finish("failed")
  print(message)
  exit(1)
}
func attr(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
  let k = Key(node: node, name: key)
  if let saved = cache?[k] {
    hits += 1
    return saved is NSNull ? nil : saved
  }
  reads += 1
  var value: CFTypeRef?
  let status = AXUIElementCopyAttributeValue(node, key as CFString, &value)
  if status == .success || status == .attributeUnsupported || status == .noValue {
    cache?[k] = value ?? NSNull()
  }
  return value
}
func element(_ node: AXUIElement, _ key: String) -> AXUIElement? {
  guard let value = attr(node, key), CFGetTypeID(value) == AXUIElementGetTypeID() else {
    return nil
  }
  return (value as! AXUIElement)
}
func children(_ node: AXUIElement) -> [AXUIElement] {
  attr(node, "AXChildren") as? [AXUIElement] ?? []
}
func normalized(_ label: String) -> String {
  label.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}
func isCopy(_ label: String) -> Bool {
  let name = normalized(label)
  return [
    "copy link", "copy message link", "copy link to message", "copy link to this message",
    "リンクをコピー", "メッセージのリンクをコピー",
  ].contains { base in
    name == base || name == base + " l" || name == base + " (l)" || name == base + "（l）"
  }
}
func labels(_ node: AXUIElement) -> [String] {
  ["AXTitle", "AXDescription", "AXHelp", "AXValue"].compactMap { attr(node, $0) as? String }
}
func copyAction(_ root: AXUIElement) -> AXUIElement? {
  guard let role = attr(root, "AXRole") as? String, ["AXMenuItem", "AXButton"].contains(role) else {
    return nil
  }
  if labels(root).contains(where: isCopy) { return root }
  if role == "AXMenuItem",
    children(root).prefix(3).contains(where: { labels($0).contains(where: isCopy) })
  {
    return root
  }
  return nil
}
func moreButton(_ node: AXUIElement) -> Bool {
  labels(node).map(normalized).contains {
    [
      "more actions", "more message actions", "more actions for this message", "その他のアクション",
      "その他の操作",
    ].contains($0)
  }
}
if CommandLine.arguments.contains("--test") {
  for tail in ["", "?thread_ts=1730000000.000001&cid=C123&x=a+b"] {
    let link = "https://example.slack.com/archives/C123/p1730000000000001" + tail
    let url = draft(link)!
    if mode == .copy {
      precondition(url.absoluteString == link)
      continue
    }
    precondition(
      url.absoluteString.hasPrefix(
        mode == .codex ? "codex://threads/new?prompt=" : "claude://code/new?q="))
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
    precondition(items.count == 1 && items.first?.value == link)
  }
  for bad in [
    "https://example.slack.com/archives/C123",
    "https://evilslack.com/archives/C123/p1730000000000001", "not a link",
  ] {
    precondition(draft(bad) == nil)
  }
  let sample = "https://example.slack.com/archives/C123/p1730000000000001"
  precondition(timestampDraft(sample, labels: ["1:40 PM"], classes: []) != nil)
  precondition(timestampDraft(sample, labels: ["Today at 7:23 PM"], classes: []) != nil)
  precondition(timestampDraft(sample, labels: ["13:40"], classes: []) != nil)
  precondition(timestampDraft(sample, labels: ["Yesterday"], classes: ["c-timestamp"]) != nil)
  precondition(timestampDraft(sample, labels: ["See this thread"], classes: []) == nil)
  precondition(timestampDraft("https://example.org", labels: ["1:40 PM"], classes: []) == nil)
  precondition(
    isCopy("Copy link  L") && isCopy("Copy link to message (L)") && !isCopy("Copy link address"))
  testRows()
  let node = AXUIElementCreateApplication(getpid())
  cache = [:]
  cache?[Key(node: node, name: "test")] = "cached" as CFString
  precondition(attr(node, "test") as? String == "cached" && hits == 1)
  cache = nil
  let previousReads = reads
  _ = attr(node, "test")
  precondition(reads == previousReads + 1)
  print("Draft, timestamp and cache tests passed")
  exit(0)
}

record(ISO8601DateFormatter().string(from: Date()))
guard AXIsProcessTrusted() else {
  fail("Allow Raycast in macOS Accessibility settings, then retry.")
}
let desktop = NSWorkspace.shared
guard let slack = desktop.frontmostApplication,
  slack.bundleIdentifier == "com.tinyspeck.slackmacgap",
  let point = CGEvent(source: nil)?.location
else { fail("Hover over a message in the active Slack window.") }
let app = AXUIElementCreateApplication(slack.processIdentifier)
AXUIElementSetMessagingTimeout(app, 0.4)
AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
func hit(_ position: CGPoint) -> AXUIElement? {
  var node: AXUIElement?
  AXUIElementCopyElementAtPosition(
    AXUIElementCreateSystemWide(), Float(position.x), Float(position.y), &node)
  var pid: pid_t = 0
  guard let node, AXUIElementGetPid(node, &pid) == .success, pid == slack.processIdentifier else {
    return nil
  }
  return node
}
func timestampDraft(_ link: String, labels: [String], classes: [String]) -> URL? {
  let clock =
    #"(?i)^(?:(?:today|yesterday) at )?\s*(?:AM|PM|午前|午後)?\s*\d{1,2}:\d{2}(?::\d{2})?\s*(?:AM|PM)?\s*$"#
  guard
    classes.contains(where: { $0.contains("timestamp") })
      || labels.contains(where: { $0.range(of: clock, options: .regularExpression) != nil })
  else { return nil }
  return draft(link)
}

func classes(_ node: AXUIElement) -> [String] {
  attr(node, "AXDOMClassList") as? [String] ?? []
}

func timestamp(_ node: AXUIElement) -> URL? {
  guard let raw = attr(node, "AXURL"),
    let link = (raw as? URL)?.absoluteString ?? (raw as? String)
  else { return nil }
  var labels = ["AXTitle", "AXDescription", "AXValue"].compactMap { attr(node, $0) as? String }
  for child in children(node).prefix(3) {
    if let text = attr(child, "AXValue") as? String { labels.append(text) }
  }
  return timestampDraft(link, labels: labels, classes: classes(node))
}

func frame(_ node: AXUIElement) -> CGRect? {
  guard let p = attr(node, "AXPosition"), let s = attr(node, "AXSize"),
    CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID()
  else { return nil }
  var origin = CGPoint.zero
  var size = CGSize.zero
  guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
    AXValueGetValue(s as! AXValue, .cgSize, &size)
  else { return nil }
  return CGRect(origin: origin, size: size)
}

// Slack can expose a message as an unnamed group. Start at the smallest
// container around the pointer and stop before crossing into another row.
func findRow<N: Hashable>(
  _ target: N, at point: CGPoint, parent: (N) -> N?,
  kids: (N) -> [N], role: (N) -> String, bounds: (N) -> CGRect?,
  marked: (N) -> Bool, time: (N) -> URL?, copy: (N) -> Bool,
  header: (N) -> Bool = { _ in false }, matches: (N, N) -> Bool = { _, _ in false }
) -> (URL?, N?) {
  var visited = Set<N>()
  var links = Set<URL>()
  var buttons = Set<N>()
  var unsafe = false
  let lists = [
    "AXList", "AXTable", "AXOutline", "AXScrollArea", "AXWebArea", "AXWindow", "AXApplication",
  ]
  func scan(_ n: N, _ depth: Int) {
    guard !unsafe, visited.insert(n).inserted else { return }
    if depth == 0 || visited.count > 360 {
      unsafe = true
      return
    }
    let r = role(n)
    if r == "AXLink" {
      if let u = time(n) { links.insert(u) }
      return
    }
    if r == "AXButton" {
      if copy(n) { buttons.insert(n) }
      return
    }
    if ["AXStaticText", "AXImage", "AXTextArea", "AXTextField"].contains(r) { return }
    if lists.contains(r) || r == "AXListItem" || r == "AXRow" || marked(n) {
      guard bounds(n)?.contains(point) == true else { return }
    }
    for child in kids(n) { scan(child, depth - 1) }
  }
  // Trust only a recognized message header or a permalink matching the row ID.
  // A plain time-looking link inside a rich attachment is insufficient.
  var cursor: N? = target
  for _ in 0..<20 {
    guard let node = cursor else { break }
    let r = role(node)
    if ["AXTextArea", "AXTextField", "AXWebArea", "AXWindow", "AXApplication", "AXScrollArea"]
      .contains(r)
    {
      break
    }
    if marked(node) {
      guard bounds(node)?.contains(point) == true else { break }
      var budget = 24
      func probe(_ child: N, depth: Int, inHeader: Bool) -> URL? {
        guard budget > 0, depth > 0 else { return nil }
        budget -= 1
        let kind = role(child)
        if kind == "AXLink" {
          guard let url = time(child), inHeader || matches(node, child) else { return nil }
          return url
        }
        guard ["AXGroup", "AXGenericContainer", "AXHeading"].contains(kind), !marked(child) else {
          return nil
        }
        let inside = inHeader || header(child)
        for item in kids(child).prefix(6) {
          if let found = probe(item, depth: depth - 1, inHeader: inside) { return found }
        }
        return nil
      }
      for child in kids(node).prefix(6) {
        if let found = probe(child, depth: 7, inHeader: false) { return (found, nil) }
      }
      break
    }
    cursor = parent(node)
  }
  var current: N? = target
  for _ in 0..<28 {
    guard let node = current else { break }
    let r = role(node)
    if ["AXTextArea", "AXTextField", "AXWebArea", "AXWindow", "AXApplication"].contains(r) {
      break
    }
    let container = lists.contains(r)
    if container {
      // Blank padding can hit the list itself.
      let rows = kids(node).filter { bounds($0)?.contains(point) == true }
      if rows.count == 1 { scan(rows[0], 20) }
      visited.insert(node)
    } else if r == "AXLink" || marked(node) || bounds(node)?.contains(point) == true {
      scan(node, 20)
    }
    if unsafe || links.count > 1 { return (nil, nil) }
    if let link = links.first { return (link, nil) }
    if buttons.count == 1 { return (nil, buttons.first) }
    if r == "AXScrollArea" || marked(node) { break }
    current = parent(node)
  }
  return (nil, nil)
}

// Only invoke More actions from a Slack message toolbar, never from an app card.
func messageToolbar(_ button: AXUIElement) -> Bool {
  var current = element(button, "AXParent")
  for _ in 0..<4 {
    guard let group = current else { break }
    if classes(group).contains(where: {
      $0.contains("message_actions") || $0.contains("message__actions")
    }) {
      return true
    }
    let peers = children(group).prefix(14).filter { attr($0, "AXRole") as? String == "AXButton" }
    let names = peers.flatMap { labels($0) }.map(normalized)
    if names.contains(where: {
      $0.hasPrefix("reply in thread") || $0.hasPrefix("add reaction") || $0.hasPrefix("スレッドで返信")
    }) {
      return true
    }
    current = element(group, "AXParent")
  }
  return false
}
func menuCopy(_ button: AXUIElement) -> AXUIElement? {
  guard let rect = frame(button), desktop.frontmostApplication == slack,
    AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
  else { return nil }
  for _ in 0..<8 {
    usleep(60000)
    guard desktop.frontmostApplication == slack else { return nil }
    var starts = [element(app, "AXFocusedUIElement")]
    for dy in [32.0, -32.0] {
      for dx in [-52.0, 0.0, 52.0] {
        starts.append(hit(CGPoint(x: rect.midX + dx, y: rect.midY + dy)))
      }
    }
    for start in starts {
      var current = start
      for _ in 0..<8 {
        guard let node = current else { break }
        if attr(node, "AXRole") as? String == "AXMenu" {
          var queue = children(node)
          var i = 0
          while i < min(queue.count, 120) {
            let item = queue[i]
            if let action = copyAction(item) { return action }
            if attr(item, "AXRole") as? String != "AXMenuItem" { queue += children(item) }
            i += 1
          }
          break
        }
        current = element(node, "AXParent")
      }
    }
  }
  return nil
}

func resolve(_ target: AXUIElement) -> (URL?, AXUIElement?) {
  var roles = [AXUIElement: String]()
  func role(_ node: AXUIElement) -> String {
    if let r = roles[node] { return r }
    let r = attr(node, "AXRole") as? String ?? ""
    roles[node] = r
    return r
  }
  func marked(_ node: AXUIElement) -> Bool {
    guard ["AXGroup", "AXGenericContainer", "AXListItem", "AXRow"].contains(role(node)) else {
      return false
    }
    let names = classes(node)
    let id = attr(node, "AXDOMIdentifier") as? String ?? ""
    return names.contains("c-virtual_list__item") || names.contains("c-message_kit__background")
      || id.range(of: #"(^|[-_])\d{10}\.\d{6}$"#, options: .regularExpression) != nil
  }
  var path: [String] = []
  var times = 0
  var valid = 0
  var more = 0
  let result = findRow(
    target, at: point,
    parent: {
      path.append(role($0))
      return element($0, "AXParent")
    }, kids: children,
    role: role, bounds: frame, marked: marked,
    time: { n in
      times += 1
      let u = timestamp(n)
      if u != nil { valid += 1 }
      return u
    },
    copy: { n in
      if copyAction(n) != nil { return true }
      guard moreButton(n) else { return false }
      more += 1
      return messageToolbar(n)
    },
    header: { n in
      !Set(classes(n)).isDisjoint(with: [
        "c-message_kit__header", "c-message__header", "c-message_kit__sender_and_timestamp",
      ])
    },
    matches: { row, anchor in
      guard let id = attr(row, "AXDOMIdentifier") as? String,
        let range = id.range(of: #"\d{10}\.\d{6}$"#, options: .regularExpression),
        let raw = attr(anchor, "AXURL"),
        let link = (raw as? URL) ?? (raw as? String).flatMap(URL.init(string:))
      else { return false }
      return link.lastPathComponent == "p" + id[range].replacingOccurrences(of: ".", with: "")
    })
  record(
    "roles=\(path.joined(separator: ">")) nodes=\(roles.count) links=\(times) timestamps=\(valid) more=\(more)"
  )
  return result
}

func testRows() {
  let url = URL(string: "https://example.slack.com/archives/C123/p1730000000000001")!
  let other = URL(string: "https://example.slack.com/archives/C123/p1730000000000002")!
  let tree = [
    "list": ["prev", "row", "next"], "prev": ["old"], "next": ["later"],
    "row": ["header", "body", "avatar"], "header": ["time"], "body": ["text", "link", "bullets"],
    "bullets": ["bullet"],
  ]
  let roles = [
    "list": "AXList", "old": "AXLink", "later": "AXLink", "time": "AXLink",
    "text": "AXStaticText", "link": "AXLink", "avatar": "AXImage", "bullet": "AXListItem",
    "bullets": "AXList",
  ]
  func run(_ start: String, missing: Bool = false, y: CGFloat = 191) -> URL? {
    findRow(
      start, at: CGPoint(x: 120, y: y),
      parent: { child in tree.first { $0.value.contains(child) }?.key },
      kids: { tree[$0] ?? [] }, role: { roles[$0] ?? "AXGroup" },
      bounds: { n in
        CGRect(x: 0, y: n == "prev" ? 0 : n == "next" ? 200 : 100, width: 400, height: 100)
      },
      marked: { ["prev", "next"].contains($0) },
      time: { n in
        if n == "time" { return missing ? nil : url }
        return ["old", "later"].contains(n) ? other : nil
      }, copy: { _ in false }
    ).0
  }
  for start in ["text", "link", "avatar", "body", "row", "list", "bullet"] {
    precondition(run(start) == url)
    precondition(run(start, missing: true) == nil)
  }
  precondition(run("list", y: 200) == other)
  precondition(run("list", y: 315) == nil)
  // An app card can contain a table row inside the actual message.
  let card = ["message": ["header", "table"], "table": ["cell"], "cell": ["deployment"]]
  let match = findRow(
    "deployment", at: CGPoint(x: 20, y: 80),
    parent: { child in card.first { $0.value.contains(child) }?.key },
    kids: { card[$0] ?? [] },
    role: {
      ["table": "AXTable", "cell": "AXRow", "header": "AXLink", "deployment": "AXLink"][$0]
        ?? "AXGroup"
    },
    bounds: { _ in CGRect(x: 0, y: 0, width: 200, height: 100) },
    marked: { $0 == "message" }, time: { $0 == "header" ? url : nil }, copy: { _ in false })
  precondition(match.0 == url)
  let menu = findRow(
    "deployment", at: CGPoint(x: 20, y: 80),
    parent: { $0 == "deployment" ? "message" : nil },
    kids: { $0 == "message" ? ["deployment", "more"] : [] },
    role: { ["deployment": "AXLink", "more": "AXButton"][$0] ?? "AXGroup" },
    bounds: { _ in CGRect(x: 0, y: 0, width: 200, height: 100) },
    marked: { $0 == "message" }, time: { _ in nil }, copy: { $0 == "more" })
  precondition(menu.0 == nil && menu.1 == "more")
  print("Row, nested card and toolbar tests passed")
  let body = (0..<160).map { "item\($0)" }
  let long = ["message": ["header", "body"], "header": ["time"], "body": body]
  var nodes = Set<String>()
  let result = findRow(
    "item5", at: CGPoint(x: 20, y: 80),
    parent: { child in long.first { $0.value.contains(child) }?.key },
    kids: { long[$0] ?? [] },
    role: { n in
      nodes.insert(n)
      return n == "time" ? "AXLink" : "AXGroup"
    },
    bounds: { _ in CGRect(x: 0, y: 0, width: 200, height: 100) },
    marked: { $0 == "message" }, time: { $0 == "time" ? url : nil }, copy: { _ in false },
    header: { $0 == "header" })
  precondition(result.0 == url && nodes.count < 10)
  print("Long message unique nodes: \(nodes.count)")
}
var url: URL?
var button: AXUIElement?
// Poll only the hit element between scans. A changed target or newly
// populated group can be retried as soon as Slack exposes it.
func signature(_ node: AXUIElement?) -> String {
  guard let node else { return "none" }
  var count = 0
  AXUIElementGetAttributeValueCount(node, "AXChildren" as CFString, &count)
  return "\(CFHash(node))-\(count)"
}
for attempt in 1...3 {
  guard desktop.frontmostApplication == slack else { break }
  var target = hit(point)
  if attempt == 1, let group = target, attr(group, "AXRole") as? String == "AXGroup",
    children(group).isEmpty
  {
    for _ in 0..<4 {
      usleep(20000)
      target = hit(point)
      if let node = target, !CFEqual(node, group) || !children(node).isEmpty { break }
    }
  }
  attempts = attempt
  let initial = signature(target)
  if let target {
    cache = [:]
    (url, button) = resolve(target)
    cache = nil
    if url != nil || button != nil { break }
  } else {
    record("no Slack hit")
  }
  guard attempt < 3 else { break }
  let deadline = elapsed() + (attempt == 1 ? 210 : 370)
  var wait: useconds_t = 16000
  repeat {
    usleep(wait)
    if signature(hit(point)) != initial { break }
    wait = min(wait * 2, 64000)
  } while elapsed() < deadline
}
guard desktop.frontmostApplication == slack else {
  fail("Keep Slack active while running the shortcut.")
}
if let url {
  if mode == .copy {
    let board = NSPasteboard.general
    board.clearContents()
    guard board.setString(url.absoluteString, forType: .string) else {
      fail("Could not copy the Slack link.")
    }
  } else if !desktop.open(url) {
    fail("Could not open the selected desktop app.")
  }
  finish("timestamp")
  exit(0)
}
guard let button else {
  fail("Couldn’t identify this Slack message or its toolbar after 3 attempts.")
}
record(copyAction(button) == nil ? "trying message menu" : "direct copy")
guard let action = copyAction(button) ?? menuCopy(button) else {
  fail("Slack’s message menu opened without a readable Copy link action.")
}
guard desktop.frontmostApplication == slack else { fail("Keep Slack active while copying.") }
let board = NSPasteboard.general
let before = board.changeCount
guard AXUIElementPerformAction(action, kAXPressAction as CFString) == .success else {
  fail("Slack could not copy the message link.")
}
for _ in 0..<40 {
  usleep(30000)
  if board.changeCount != before, let link = board.string(forType: .string), let url = draft(link) {
    guard mode == .copy || desktop.open(url) else {
      fail("Could not open the selected desktop app.")
    }
    finish("clipboard")
    exit(0)
  }
}
fail("Slack did not copy a fresh message link.")
