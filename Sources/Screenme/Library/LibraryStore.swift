import Accelerate
import Foundation

/// What the Library learned about each capture, on disk: one JSON file per capture, and one for its feature print.
/// Changes are written in order, in the background.
struct LibraryStore: Sendable {
    let directory: URL
    private let writer = DispatchQueue(label: "dev.mariomiletta.Screenme.library", qos: .utility)

    init(directory: URL) { self.directory = directory }

    private func file(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }
    private func printFile(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).print") }

    func analysis(of id: UUID) -> CaptureAnalysis? {
        (try? Data(contentsOf: file(id))).flatMap { try? JSONDecoder().decode(CaptureAnalysis.self, from: $0) }
    }

    /// Without a `print` the one already there stays.
    func keep(_ analysis: CaptureAnalysis, print: [Float]?, for id: UUID) {
        writer.async {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(analysis).write(to: file(id), options: .atomic)
            if let print { try? print.withUnsafeBytes { Data($0) }.write(to: printFile(id), options: .atomic) }
        }
    }

    func remove(_ ids: Set<UUID>) {
        writer.async {
            for file in ids.flatMap({ [file($0), printFile($0)] }) { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// The captures with something saved here.
    func saved() -> Set<UUID> {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return Set(files.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
    }

    // MARK: Similar

    /// The distance between feature prints under which two captures count as similar.
    private static let alike: Float = 0.6

    /// Those of `others` that look like `id`, nearest first. Stops when its caller does, as when the selection moves on.
    func similar(to id: UUID, among others: [UUID], limit: Int) async -> [UUID] {
        // A capture read a moment ago: its print may still be on its way to the disk.
        await withCheckedContinuation { done in writer.async { done.resume() } }
        guard let target = print(of: id) else { return [] }
        var near: [(id: UUID, distance: Float)] = []
        for other in others {
            if Task.isCancelled { return [] }
            guard let candidate = print(of: other), candidate.count == target.count else { continue }
            let distance = vDSP.distanceSquared(target, candidate).squareRoot()
            if distance < Self.alike { near.append((other, distance)) }
        }
        return near.sorted { $0.distance < $1.distance }.prefix(limit).map(\.id)
    }

    private func print(of id: UUID) -> [Float]? {
        guard let data = try? Data(contentsOf: printFile(id)), !data.isEmpty else { return nil }
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
