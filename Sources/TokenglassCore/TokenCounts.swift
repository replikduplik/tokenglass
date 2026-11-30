/// Bir mesajın ya da toplamın token sayıları.
public struct TokenCounts: Equatable, Sendable {
    public var input = 0
    public var output = 0
    public var write5m = 0
    public var write1h = 0
    public var cacheRead = 0

    public init(input: Int = 0, output: Int = 0, write5m: Int = 0, write1h: Int = 0, cacheRead: Int = 0) {
        self.input = input
        self.output = output
        self.write5m = write5m
        self.write1h = write1h
        self.cacheRead = cacheRead
    }

    /// "Okudu": girdi + cache yazma.
    public var read: Int { input + write5m + write1h }
    /// "Yazdı": çıktı.
    public var wrote: Int { output }
    /// "Hatırladı": cache okuma.
    public var remembered: Int { cacheRead }
    public var total: Int { read + wrote + remembered }
    /// Modele giden istemin tamamı.
    public var prompt: Int { read + cacheRead }

    public static func += (a: inout TokenCounts, b: TokenCounts) {
        a.input += b.input
        a.output += b.output
        a.write5m += b.write5m
        a.write1h += b.write1h
        a.cacheRead += b.cacheRead
    }

    /// Aynı mesajın tekrar satırları toplanmaz, alan başına en büyüğü alınır.
    public func fieldwiseMax(_ o: TokenCounts) -> TokenCounts {
        TokenCounts(input: max(input, o.input), output: max(output, o.output),
                    write5m: max(write5m, o.write5m), write1h: max(write1h, o.write1h),
                    cacheRead: max(cacheRead, o.cacheRead))
    }
}
