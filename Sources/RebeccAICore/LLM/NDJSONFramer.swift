import Foundation

enum NDJSONFramerError: Error { case limit }

struct NDJSONFramer {
    let limit: Int
    private var total = 0
    private var line = Data()

    mutating func append(_ byte: UInt8) throws -> Data? {
        total += 1
        guard total <= limit else { throw NDJSONFramerError.limit }
        guard byte != 10 else {
            guard !line.isEmpty else { return nil }
            let result = line
            line.removeAll(keepingCapacity: true)
            return result
        }
        line.append(byte)
        return nil
    }

    mutating func finish() -> Data? {
        guard !line.isEmpty else { return nil }
        let result = line
        line.removeAll()
        return result
    }
}
