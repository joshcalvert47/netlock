import Foundation

/// IPv4 + UDP framing for the tunnel's packet flow. The tunnel only carries
/// DNS, so every packet it sees is a single unfragmented UDP datagram.
struct IPv4Packet {
    let source: UInt32
    let destination: UInt32
    let protocolNumber: UInt8
    let sourcePort: UInt16
    let destinationPort: UInt16
    let payload: Data

    static func address(_ dotted: String) -> UInt32? {
        let parts = dotted.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard let octet = UInt8(part) else { return nil }
            value = value << 8 | UInt32(octet)
        }
        return value
    }

    static func bytes(_ address: UInt32) -> [UInt8] {
        [
            UInt8((address >> 24) & 0xFF),
            UInt8((address >> 16) & 0xFF),
            UInt8((address >> 8) & 0xFF),
            UInt8(address & 0xFF),
        ]
    }

    static func parse(_ packet: Data) -> IPv4Packet? {
        guard packet.count >= 28, packet[0] >> 4 == 4 else { return nil }
        let headerLength = Int(packet[0] & 0x0F) * 4
        guard headerLength >= 20, packet.count >= headerLength + 8 else { return nil }

        let totalLength = Int(be16(packet, 2))
        guard totalLength >= headerLength + 8, totalLength <= packet.count else { return nil }
        // A fragment has no UDP header; the tunnel never needs to reassemble.
        guard be16(packet, 6) & 0x3FFF == 0 else { return nil }

        let sourcePort = be16(packet, headerLength)
        let destinationPort = be16(packet, headerLength + 2)
        let udpLength = Int(be16(packet, headerLength + 4))
        guard udpLength >= 8, headerLength + udpLength <= totalLength else { return nil }

        return IPv4Packet(
            source: be32(packet, 12),
            destination: be32(packet, 16),
            protocolNumber: packet[9],
            sourcePort: sourcePort,
            destinationPort: destinationPort,
            payload: Data(packet[(headerLength + 8)..<(headerLength + udpLength)])
        )
    }

    /// A UDP datagram from the tunnel's DNS server back to the client.
    static func datagram(
        payload: Data,
        source: UInt32,
        sourcePort: UInt16,
        destination: UInt32,
        destinationPort: UInt16
    ) -> Data {
        let udpLength = UInt16(8 + payload.count)
        let totalLength = UInt16(20) + udpLength

        var packet = Data(capacity: Int(totalLength))
        packet.append(0x45)                                     // IPv4, 5-word header
        packet.append(0)                                        // DSCP/ECN
        append(be16: totalLength, to: &packet)
        append(be16: 0, to: &packet)                            // identification
        append(be16: 0x4000, to: &packet)                       // don't fragment
        packet.append(64)                                       // TTL
        packet.append(17)                                       // UDP
        append(be16: 0, to: &packet)                            // checksum, filled below
        packet.append(contentsOf: bytes(source))
        packet.append(contentsOf: bytes(destination))
        append(be16: sourcePort, to: &packet)
        append(be16: destinationPort, to: &packet)
        append(be16: udpLength, to: &packet)
        append(be16: 0, to: &packet)                            // no UDP checksum
        packet.append(payload)

        let checksum = headerChecksum(packet)
        packet[10] = UInt8(checksum >> 8)
        packet[11] = UInt8(checksum & 0xFF)
        return packet
    }

    private static func headerChecksum(_ packet: Data) -> UInt16 {
        var sum: UInt32 = 0
        var index = 0
        while index + 1 < 20 {
            sum += UInt32(UInt16(packet[index]) << 8 | UInt16(packet[index + 1]))
            index += 2
        }
        while sum >> 16 != 0 {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }
        return ~UInt16(sum & 0xFFFF)
    }

    private static func append(be16 value: UInt16, to data: inout Data) {
        data.append(UInt8(value >> 8))
        data.append(UInt8(value & 0xFF))
    }

    private static func be16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset + 1 < data.count else { return 0 }
        return UInt16(data[offset]) << 8 | UInt16(data[offset + 1])
    }

    private static func be32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset + 3 < data.count else { return 0 }
        return UInt32(data[offset]) << 24
            | UInt32(data[offset + 1]) << 16
            | UInt32(data[offset + 2]) << 8
            | UInt32(data[offset + 3])
    }
}
