import Foundation

/// Frames control messages so encrypted JSON and SMS bodies fit any negotiated ATT MTU.
final class GattMessageFramer {
    private static let headerSize = 6
    private var activeID: UInt8?
    private var expectedCount = 0
    private var nextIndex = 0
    private var buffer = Data()

    static func fragment(_ message: Data, maximumPacketSize: Int, messageID: UInt8) -> [Data]? {
        let payloadSize = maximumPacketSize - headerSize
        guard !message.isEmpty, payloadSize > 0 else { return nil }
        let count = (message.count + payloadSize - 1) / payloadSize
        guard count <= 255 else { return nil }
        var packets: [Data] = []
        packets.reserveCapacity(count)
        for index in 0..<count {
            let start = index * payloadSize
            let end = min(start + payloadSize, message.count)
            var packet = Data([0x50, 0x42, 1, messageID, UInt8(index), UInt8(count)])
            packet.append(message.subdata(in: start..<end))
            packets.append(packet)
        }
        return packets
    }

    func append(_ packet: Data) -> Data? {
        let bytes = [UInt8](packet)
        guard bytes.count >= 2, bytes[0] == 0x50, bytes[1] == 0x42 else { return packet }
        guard bytes.count >= Self.headerSize, bytes[2] == 1 else {
            reset()
            return nil
        }
        let id = bytes[3]
        let index = Int(bytes[4])
        let count = Int(bytes[5])
        guard count > 0, index < count else {
            reset()
            return nil
        }
        if index == 0 {
            reset()
            activeID = id
            expectedCount = count
        }
        guard activeID == id, expectedCount == count, nextIndex == index else {
            reset()
            return nil
        }
        buffer.append(contentsOf: bytes.dropFirst(Self.headerSize))
        nextIndex += 1
        guard nextIndex == expectedCount else { return nil }
        let message = buffer
        reset()
        return message
    }

    private func reset() {
        activeID = nil
        expectedCount = 0
        nextIndex = 0
        buffer.removeAll(keepingCapacity: true)
    }
}
