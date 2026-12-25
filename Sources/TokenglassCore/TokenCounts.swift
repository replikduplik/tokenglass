/// Token counts of a message or a total.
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

    /// "Read": input + cache write.
    public var read: Int { input + write5m + write1h }
    /// "Wrote": output.
    public var wrote: Int { output }
    /// "Remembered": cache read.
    public var remembered: Int { cacheRead }
    public var total: Int { read + wrote + remembered }
    /// The whole prompt that went to the model.
    public var prompt: Int { read + cacheRead }

    public static func += (a: inout TokenCounts, b: TokenCounts) {
        a.input += b.input
        a.output += b.output
        a.write5m += b.write5m
        a.write1h += b.write1h
        a.cacheRead += b.cacheRead
    }
}
