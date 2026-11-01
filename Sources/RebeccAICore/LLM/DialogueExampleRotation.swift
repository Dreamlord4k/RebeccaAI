public actor DialogueExampleRotation {
    public static let shared = DialogueExampleRotation()
    private var cursor = 0
    public init() {}

    public func next(count: Int) -> Int {
        guard count > 0 else { return 0 }
        let result = cursor % count
        cursor = (result + 1) % count
        return result
    }
}
