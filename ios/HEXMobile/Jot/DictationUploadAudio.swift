import Foundation

/// Makes a recording one thnkr.ing will take. The keyboard keeps 16-bit mono PCM WAV, usually
/// at 16 kHz (about 35 minutes in 64 MiB) and at the microphone's own rate when that isn't
/// offered. Only a recording over the limit, or one with an unfinished header, is rewritten:
/// to 16 kHz, then to 8-bit mu-law (about 70 minutes), then at lower rates, so no words are cut
/// off. It streams, so a long recording is never in memory whole.
nonisolated enum DictationUploadAudio {
    struct NotPCM: Error {}

    private struct Source {
        var rate: Int
        var channels: Int
        var offset: UInt64
        var bytes: Int
        var intact: Bool
    }

    private struct Target {
        var rate: Int
        var muLaw: Bool
        var headerBytes: Int { muLaw ? 58 : 44 }

        func samples(from frames: Int, at sourceRate: Int) -> Int {
            Int(Int64(frames) * Int64(rate) / Int64(sourceRate))
        }

        func size(from frames: Int, at sourceRate: Int) -> Int {
            let data = samples(from: frames, at: sourceRate) * (muLaw ? 1 : 2)
            return headerBytes + data + data % 2
        }
    }

    /// `source` itself when it can go as it is, else the smaller copy written at `destination`.
    static func fit(_ source: URL, into destination: URL, limit: Int) throws -> URL {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let audio = try read(input)
        let fileBytes = Int(try input.seekToEnd())
        if audio.intact, fileBytes <= limit { return source }

        let frames = audio.bytes / (2 * audio.channels)
        let best = min(audio.rate, 16_000)
        var choices = [Target(rate: audio.rate, muLaw: false), Target(rate: best, muLaw: false),
                       Target(rate: best, muLaw: true), Target(rate: min(audio.rate, 8_000), muLaw: true)]
        let seconds = Double(frames) / Double(audio.rate)
        choices.append(Target(rate: max(1, Int(Double(limit - 60) / max(seconds, 1))), muLaw: true))
        guard let target = choices.first(where: { $0.size(from: frames, at: audio.rate) <= limit }) else {
            throw NotPCM()
        }

        let partial = destination.appendingPathExtension("part")
        guard FileManager.default.createFile(atPath: partial.path, contents: nil) else { throw NotPCM() }
        let output = try FileHandle(forWritingTo: partial)
        defer { try? output.close() }
        let count = target.samples(from: frames, at: audio.rate)
        try output.write(contentsOf: header(target, samples: count))

        // Each output sample is the average of the input it covers.
        try input.seek(toOffset: audio.offset)
        var buffer = Data()
        var next = 0
        var frame = 0
        var sum = 0
        var held = 0
        var boundary = Int(Int64(audio.rate) / Int64(target.rate))
        var out = Data()
        let frameBytes = 2 * audio.channels
        while frame < frames, next < count {
            guard let chunk = try input.read(upToCount: 1 << 16), !chunk.isEmpty else { break }
            buffer.append(chunk)
            let whole = min(buffer.count / frameBytes, frames - frame)
            buffer.withUnsafeBytes { raw in
                for index in 0..<whole {
                    var mixed = 0
                    for channel in 0..<audio.channels {
                        let at = index * frameBytes + channel * 2
                        mixed += Int(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: Int16.self)))
                    }
                    sum += mixed / audio.channels
                    held += 1
                    frame += 1
                    guard frame >= boundary, next < count else { continue }
                    let sample = Int16(clamping: sum / held)
                    if target.muLaw {
                        out.append(muLaw(sample))
                    } else {
                        withUnsafeBytes(of: sample.littleEndian) { out.append(contentsOf: $0) }
                    }
                    sum = 0
                    held = 0
                    next += 1
                    boundary = Int(Int64(next + 1) * Int64(audio.rate) / Int64(target.rate))
                }
            }
            buffer = Data(buffer.dropFirst(whole * frameBytes))
            try output.write(contentsOf: out)
            out.removeAll(keepingCapacity: true)
        }
        guard next == count else { throw NotPCM() }
        if target.muLaw, count % 2 == 1 { try output.write(contentsOf: Data([0])) }
        try output.close()
        try FileManager.default.moveItem(at: partial, to: destination)
        return destination
    }

    private static func read(_ file: FileHandle) throws -> Source {
        let size = try file.seekToEnd()
        try file.seek(toOffset: 0)
        guard let start = try file.read(upToCount: 12), start.count == 12,
              text(start, 0) == "RIFF", text(start, 8) == "WAVE" else { throw NotPCM() }
        let declared = UInt64(number(start, 4, 4))
        var offset: UInt64 = 12
        var rate = 0
        var channels = 0
        while offset + 8 <= size {
            try file.seek(toOffset: offset)
            guard let head = try file.read(upToCount: 8), head.count == 8 else { break }
            let length = UInt64(number(head, 4, 4))
            if text(head, 0) == "fmt " {
                guard let format = try file.read(upToCount: 16), format.count == 16,
                      [1, 0xFFFE].contains(number(format, 0, 2)), number(format, 14, 2) == 16 else { throw NotPCM() }
                channels = number(format, 2, 2)
                rate = number(format, 4, 4)
            } else if text(head, 0) == "data" {
                guard rate > 0, channels > 0 else { break }
                let left = size - offset - 8
                // A writer that never closed leaves 0 or too much: take what is there.
                let whole = length > 0 && length <= left
                return Source(rate: rate, channels: channels, offset: offset + 8,
                              bytes: Int(whole ? length : left), intact: whole && declared + 8 == size)
            }
            offset += 8 + length + length % 2
        }
        throw NotPCM()
    }

    private static func header(_ target: Target, samples: Int) -> Data {
        let data = samples * (target.muLaw ? 1 : 2)
        let width = target.muLaw ? 1 : 2
        var header = Data()
        func add(_ string: String) { header.append(contentsOf: string.utf8) }
        func add(_ value: Int, _ bytes: Int) {
            for index in 0..<bytes { header.append(UInt8(truncatingIfNeeded: value >> (8 * index))) }
        }
        add("RIFF")
        add(target.headerBytes - 8 + data + data % 2, 4)
        add("WAVE")
        add("fmt ")
        add(target.muLaw ? 18 : 16, 4)
        add(target.muLaw ? 7 : 1, 2)
        add(1, 2)
        add(target.rate, 4)
        add(target.rate * width, 4)
        add(width, 2)
        add(width * 8, 2)
        if target.muLaw {
            add(0, 2)
            add("fact")
            add(4, 4)
            add(samples, 4)
        }
        add("data")
        add(data, 4)
        return header
    }

    /// G.711 mu-law.
    static func muLaw(_ sample: Int16) -> UInt8 {
        let sign = sample < 0 ? 0x80 : 0
        let magnitude = min(abs(Int(sample)), 32_635) + 0x84
        var exponent = 7
        while exponent > 0, magnitude & (0x80 << exponent) == 0 { exponent -= 1 }
        let mantissa = (magnitude >> (exponent + 3)) & 0x0F
        return ~UInt8(sign | (exponent << 4) | mantissa)
    }

    private static func text(_ data: Data, _ at: Int) -> String {
        String(decoding: data.dropFirst(at).prefix(4), as: UTF8.self)
    }

    private static func number(_ data: Data, _ at: Int, _ bytes: Int) -> Int {
        data.dropFirst(at).prefix(bytes).reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}
