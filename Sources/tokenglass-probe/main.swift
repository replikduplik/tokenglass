import Foundation
import TokenglassCore

// Kullanım: tokenglass-probe <depo.sqlite> [log kökü | --ssh <adres> [ad]]
let args = CommandLine.arguments
guard args.count >= 2 else {
    print("Kullanım: tokenglass-probe <depo.sqlite> [log kökü | --ssh <adres> [ad]]")
    exit(2)
}
let store = try Store(path: args[1])
let root = args.count > 2 ? URL(filePath: args[2]) : LogScanner.defaultRoot
let clock = ContinuousClock()
var r = ScanResult()
let took = try clock.measure {
    if args.count > 3, args[2] == "--ssh" {
        r = try RemoteScanner(machine: OtherMachine(host: args[3], name: args.count > 4 ? args[4] : args[3]), store: store).scan()
    } else {
        r = try LogScanner(root: root, store: store).scan()
    }
}
print("tarama: \(r.files) dosya, \(r.changedFiles) değişen, \(r.bytes) bayt, \(r.newMessages) yeni mesaj, \(took)")
for f in r.failed { print("OKUNAMADI", f) }
if let l = r.codexLimit { print(l.text(now: .now)) }
func line(_ name: String, _ s: Summary) {
    let t = s.tokens
    print(name, t.input, t.output, t.write5m, t.write1h, t.cacheRead, String(format: "%.4f", s.cost),
          s.messages, s.unpricedMessages, separator: "\t")
}
print("gün\tgirdi\tçıktı\tyaz5dk\tyaz1sa\tokuma\tdolar\tmesaj\tfiyatsız")
let all = try store.messages()
let f = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
for (day, s) in all.byDay().sorted(by: { $0.key < $1.key }) { line(day.formatted(f), s) }
line("TOPLAM", all.summary())
for w in UsageWindow.build(all, limits: try store.limitEvents()) where w.confirmed { print("limitli oturum", w.start, w.end) }
for (tag, s) in all.byMachine().sorted(by: { $0.key < $1.key }) { line("makine \(tag.isEmpty ? "This Mac" : tag)", s) }
