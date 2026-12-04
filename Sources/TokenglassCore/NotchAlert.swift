import Foundation

/// Çentik şeridinin kendiliğinden gösterdiği uyarı: o an bir şey yapmayı gerektiren durum.
/// Şerit ekran paylaşımında görünür: proje ve oturum adı yok, yalnız sayılar.
public struct NotchAlert: Equatable, Sendable {
    /// Aynı durum bir kez gösterilir; anahtar durumu tanımlar.
    public var key: String
    public var text: String

    public init(key: String, text: String) {
        self.key = key
        self.text = text
    }

    /// Soğumaya bu kadar dakika kala uyarılır.
    static let coolingMinutes = 3
    /// Limit sıfırlandıktan sonra bu süre içinde görülürse söylenir; sonrası bayat.
    static let resetFresh: TimeInterval = 10 * 60

    /// Önem sırasıyla: limit dolacak, oturum soğuyor, limit geri geldi, context büyüdü.
    /// `live`: sıcak oturumlar. `calibration` yoksa (ya da limit uyarıları kapalıysa) dolma uyarısı yok.
    public static func current(live: [SessionHeat], forecast: LimitForecast?, calibration: LimitCalibration?,
                               lastLimit: LimitEvent?, now: Date) -> [NotchAlert] {
        var out: [NotchAlert] = []
        if let f = forecast, let c = calibration, let w = f.warning(c) {
            out.append(NotchAlert(key: "full:\(f.start.timeIntervalSince1970)", text: "Limit full at \(Format.clock(w.full))"))
        }
        let warm = live.filter { $0.isWarm(at: now) }
        for h in warm where h.context >= SessionHeat.coldFloor && h.minutesLeft(at: now) <= coolingMinutes {
            // Her yeni adım süreyi uzatır: yeniden soğumaya yaklaşınca yeniden söylenir.
            out.append(NotchAlert(key: "cool:\(h.id):\(h.warmUntil.timeIntervalSince1970)",
                                  text: "\(Format.tokens(h.context)) cools in \(h.minutesLeft(at: now)) min"))
        }
        if let l = lastLimit, l.resetsAt <= now, now.timeIntervalSince(l.resetsAt) < resetFresh {
            out.append(NotchAlert(key: "reset:\(l.resetsAt.timeIntervalSince1970)", text: "Limit reset"))
        }
        for h in warm where h.isBig {
            out.append(NotchAlert(key: "big:\(h.id)", text: "Context \(Format.tokens(h.context)) · /compact"))
        }
        return out
    }
}
