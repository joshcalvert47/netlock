import Foundation
import Network
import NetworkExtension

/// The filter itself. The tunnel only routes DNS into here, so every packet is
/// a lookup: refused names are answered on the spot, everything else is
/// resolved through the encrypted upstream.
///
/// State is confined to `queue`; the sendable hop is only the detached resolve
/// work, which returns to that queue before touching anything.
final class DNSProxy: @unchecked Sendable {
    private struct Client {
        let address: UInt32
        let port: UInt16
        /// The DNS server the app sent the query to, used as the reply's source.
        let server: UInt32
    }

    private let queue = DispatchQueue(label: "com.joshc.netlock.dns", qos: .userInitiated)
    private let upstream: DNSUpstream
    private let dohHost: String
    private let dohAddress: UInt32

    private var flow: NEPacketTunnelFlow?
    private var filter = DomainFilter(domains: [])
    private var isRunning = false
    /// Counts waiting to be written to the App Group. Written in small batches
    /// so a busy network does not write the defaults on every packet.
    private var pendingQueries = 0
    private var pendingBlocked = 0
    /// The day the pending counts belong to, so a flush after midnight still
    /// stores them on the day they happened.
    private var pendingDay = Date()

    init(upstream: DNSUpstream, dohHost: String, dohAddress: UInt32) {
        self.upstream = upstream
        self.dohHost = dohHost
        self.dohAddress = dohAddress
    }

    func start(flow: NEPacketTunnelFlow, filter: DomainFilter) {
        self.flow = flow
        self.filter = filter
        isRunning = true
        readPackets()
    }

    func stop() {
        isRunning = false
        flow = nil
        flushStats()
        upstream.cancel()
    }

    /// Adds counts to the pending batch. Flushes first when the day changes, so
    /// each day keeps its own numbers.
    private func add(queries: Int = 0, blocked: Int = 0) {
        let now = Date()
        if NetlockShared.dayKey(for: pendingDay) != NetlockShared.dayKey(for: now) {
            flushStats()
        }
        pendingQueries += queries
        pendingBlocked += blocked
    }

    /// Writes the batched daily counts for the report and the widget.
    private func flushStats() {
        guard pendingQueries > 0 || pendingBlocked > 0 else { return }
        NetlockShared.addTraffic(
            queries: pendingQueries,
            blocked: pendingBlocked,
            on: pendingDay
        )
        pendingQueries = 0
        pendingBlocked = 0
        pendingDay = Date()
    }

    private func readPackets() {
        guard isRunning, let flow else { return }
        flow.readPackets { [weak self] packets, protocols in
            guard let self else { return }
            self.queue.async {
                guard self.isRunning else { return }
                for (index, packet) in packets.enumerated() {
                    let family = index < protocols.count ? protocols[index].int32Value : AF_INET
                    guard family == AF_INET else { continue }
                    self.handle(packet)
                }
                self.readPackets()
            }
        }
    }

    private func handle(_ packet: Data) {
        guard let datagram = IPv4Packet.parse(packet),
              datagram.protocolNumber == 17,
              datagram.destinationPort == 53,
              let query = DNSMessage.query(in: datagram.payload)
        else { return }

        let client = Client(
            address: datagram.source,
            port: datagram.sourcePort,
            server: datagram.destination
        )

        // The proxy's own encrypted lookups need the endpoint's address before
        // they can ask anybody. Answering them here keeps resolving the
        // resolver from looping back into this tunnel. This has to come before
        // the blocklist: the resolver may share a parent domain with a public
        // DoH endpoint that is on the list.
        if query.name == dohHost {
            let answer = query.type == DNSMessage.typeAAAA ? [] : IPv4Packet.bytes(dohAddress)
            send(
                DNSMessage.reply(
                    to: query,
                    in: datagram.payload,
                    rcode: DNSMessage.rcodeSuccess,
                    answer: answer
                ),
                to: client
            )
            return
        }

        if filter.blocks(query.name) {
            add(queries: 1, blocked: 1)
            if pendingQueries >= 20 { flushStats() }
            send(
                DNSMessage.reply(to: query, in: datagram.payload, rcode: DNSMessage.rcodeNXDomain),
                to: client
            )
            return
        }

        add(queries: 1)
        if pendingQueries >= 20 { flushStats() }
        let request = datagram.payload
        Task { [weak self] in
            guard let self else { return }
            let response = await self.upstream.resolve(request)
            self.queue.async {
                guard self.isRunning else { return }
                // The query name was clean, but the answer can point at a
                // blocked host through a CNAME. Refuse it instead of leaking
                // the address that the name resolved to.
                if let response,
                   DNSMessage.containsBlockedCNAME(in: response, isBlocked: self.filter.blocks) {
                    self.add(blocked: 1)
                    if self.pendingQueries >= 20 { self.flushStats() }
                    self.send(
                        DNSMessage.reply(
                            to: query,
                            in: request,
                            rcode: DNSMessage.rcodeNXDomain
                        ),
                        to: client
                    )
                    return
                }
                if let response {
                    self.send(response, to: client)
                } else {
                    self.send(
                        DNSMessage.reply(
                            to: query,
                            in: request,
                            rcode: DNSMessage.rcodeServFail
                        ),
                        to: client
                    )
                }
            }
        }
    }

    private func send(_ payload: Data, to client: Client) {
        guard isRunning, let flow else { return }
        let packet = IPv4Packet.datagram(
            payload: payload,
            source: client.server,
            sourcePort: 53,
            destination: client.address,
            destinationPort: client.port
        )
        flow.writePackets([packet], withProtocols: [NSNumber(value: AF_INET)])
    }
}
