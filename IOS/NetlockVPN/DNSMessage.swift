import Foundation

/// The slice of the DNS wire format Netlock needs: read the name a client is
/// asking for, and write a reply to it. There is no cache and no recursion
/// here — the tunnel only decides "refuse" or "ask upstream".
enum DNSMessage {
    struct Query {
        let id: UInt16
        let name: String
        /// Offset just past the question section, QTYPE and QCLASS included.
        let end: Int
        let type: UInt16
    }

    static let typeA: UInt16 = 1
    static let typeCNAME: UInt16 = 5
    static let typeAAAA: UInt16 = 28

    static let rcodeSuccess: UInt8 = 0
    static let rcodeServFail: UInt8 = 2
    static let rcodeNXDomain: UInt8 = 3

    /// A query's first question, or nil when the packet isn't a usable query.
    static func query(in data: Data) -> Query? {
        guard data.count >= 12 else { return nil }
        // A response arriving on the client port is not ours to answer.
        guard data[2] & 0x80 == 0 else { return nil }
        guard be16(data, 4) >= 1 else { return nil }

        var offset = 12
        var labels: [String] = []
        while true {
            guard offset < data.count else { return nil }
            let length = Int(data[offset])
            if length == 0 {
                offset += 1
                break
            }
            // Compression pointers never appear in a question section.
            guard length & 0xC0 == 0,
                  length <= 63,
                  offset + 1 + length <= data.count,
                  labels.count < 32
            else { return nil }

            let start = offset + 1
            guard let label = String(data: data[start..<(start + length)], encoding: .utf8) else {
                return nil
            }
            labels.append(label)
            offset = start + length
        }

        guard offset + 4 <= data.count else { return nil }
        let name = labels.joined(separator: ".").lowercased()
        guard !name.isEmpty else { return nil }

        return Query(
            id: be16(data, 0),
            name: name,
            end: offset + 4,
            type: be16(data, offset)
        )
    }

    /// True when a name in the answer's CNAME chain is on the blocklist.
    ///
    /// A tracker can hide behind a clean first-party name: the query looks
    /// innocent, but the answer points at a blocked host. Checking the chain
    /// closes that gap, which the query name alone cannot.
    static func containsBlockedCNAME(in data: Data, isBlocked: (String) -> Bool) -> Bool {
        guard data.count >= 12 else { return false }
        let questions = Int(be16(data, 4))
        let answers = Int(be16(data, 6))
        guard answers > 0 else { return false }

        var offset = 12
        for _ in 0..<questions {
            guard let (_, next) = name(in: data, at: offset) else { return false }
            offset = next + 4
        }

        for _ in 0..<answers {
            guard let (_, afterName) = name(in: data, at: offset),
                  afterName + 10 <= data.count
            else { return false }

            let type = be16(data, afterName)
            let length = Int(be16(data, afterName + 8))
            let start = afterName + 10
            guard start + length <= data.count else { return false }

            if type == typeCNAME,
               let (target, _) = name(in: data, at: start),
               isBlocked(target) {
                return true
            }
            offset = start + length
        }
        return false
    }

    /// Reads a name that may use compression pointers. Returns the name and the
    /// offset just past it in the original position (pointers are followed, but
    /// the record after the name starts after the pointer).
    private static func name(in data: Data, at start: Int) -> (String, Int)? {
        var labels: [String] = []
        var offset = start
        var next = start
        var first = true
        var jumps = 0

        while true {
            guard offset < data.count else { return nil }
            let length = Int(data[offset])

            if length == 0 {
                if first { next = offset + 1 }
                break
            }

            if length & 0xC0 == 0xC0 {
                guard offset + 1 < data.count else { return nil }
                let pointer = Int(be16(data, offset) & 0x3FFF)
                if first { next = offset + 2 }
                first = false
                guard jumps < 32, pointer < data.count else { return nil }
                jumps += 1
                offset = pointer
                continue
            }

            guard length <= 63,
                  offset + 1 + length <= data.count,
                  labels.count < 32,
                  let label = String(data: data[(offset + 1)..<(offset + 1 + length)], encoding: .utf8)
            else { return nil }

            labels.append(label)
            offset += 1 + length
            if first { next = offset }
        }

        return (labels.joined(separator: ".").lowercased(), next)
    }

    /// A reply that echoes the question. `answer` carries the address bytes of
    /// a synthesised A (4) or AAAA (16) record; nil means "no answers".
    static func reply(
        to query: Query,
        in request: Data,
        rcode: UInt8,
        answer: [UInt8]? = nil
    ) -> Data {
        var response = Data(request.prefix(query.end))
        // QR set, opcode and RD copied from the query, AA/TC cleared.
        response[2] = 0x80 | (request[2] & 0x79)
        // RA set, rcode carried in the low nibble.
        response[3] = 0x80 | (rcode & 0x0F)
        response[4] = 0
        response[5] = 1
        let hasAnswer = !(answer ?? []).isEmpty
        response[6] = 0
        response[7] = hasAnswer ? 1 : 0
        response[8] = 0
        response[9] = 0
        response[10] = 0
        response[11] = 0

        if let answer, !answer.isEmpty {
            let type: UInt16 = answer.count == 16 ? typeAAAA : typeA
            response.append(contentsOf: [0xC0, 0x0C])                       // name pointer to the question
            response.append(contentsOf: [UInt8(type >> 8), UInt8(type & 0xFF)])
            response.append(contentsOf: [0x00, 0x01])                       // class IN
            response.append(contentsOf: [0x00, 0x00, 0x01, 0x2C])           // TTL 300
            response.append(contentsOf: [UInt8(answer.count >> 8), UInt8(answer.count & 0xFF)])
            response.append(contentsOf: answer)
        }
        return response
    }

    private static func be16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset + 1 < data.count else { return 0 }
        return UInt16(data[offset]) << 8 | UInt16(data[offset + 1])
    }
}
