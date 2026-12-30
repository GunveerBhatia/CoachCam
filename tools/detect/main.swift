import CoreGraphics
import Foundation
import ImageIO

/// Mac tool (CI only): the free test photos through the app's real Vision detection
/// (FrameAnalyzer.analyzeStill, same code as a live frame), the stabilizer and ShotFinder, on
/// the Mac runner. The iOS Simulator's Vision returns empty or made-up results, so the
/// Simulator test can't judge detection. Usage: detect <folder of .jpg> [tag]
/// Prints DETECT / FIRSTPICK lines like RealDetectionTests, prefixed with the tag.
enum Tool {
    static let lenses: [CGFloat] = [0.5, 0.7, 1, 1.4, 2, 3, 4, 8]

    static func run() {
        let args = CommandLine.arguments
        guard args.count >= 2 else { print("usage: detect <folder> [tag]"); exit(2) }
        let tag = args.count >= 3 ? args[2] : "NEW"
        let folder = URL(fileURLWithPath: args[1])
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".jpg") }.sorted()
        for file in names {
            let name = String(file.dropLast(4))
            guard let source = CGImageSourceCreateWithURL(folder.appendingPathComponent(file) as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                print("\(tag) DETECTERR \(name) unreadable"); continue
            }
            let still = FrameAnalyzer.analyzeStill(image)
            for e in still.errors { print("\(tag) DETECTERR \(name) \(e)") }
            var stabilizer = SubjectStabilizer()
            var subjects: [StableSubject] = []
            for i in 0..<4 {
                var o = still.observation
                o.time = Double(i) * 0.125
                subjects = stabilizer.update(o)
            }
            let input = ShotFinder.Input(subjects: subjects, landscape: subjects.contains(where: \.isScene) ? 0.8 : 0,
                                         image: still.image, zoom: 0.5, lenses: lenses,
                                         faces: still.observation.faces.map(\.box))
            print("\(tag) DETECT \(name) " + json(still, subjects: subjects, size: CGSize(width: image.width, height: image.height)))
            let picks = ShotFinder.options(input)   // The live picker's path (find() in FindCamera).
            for (i, p) in picks.enumerated() {
                print("\(tag) PICK\(i + 1) \(name) \(p.kind.rawValue) \(ShotFinder.lensLabel(p.lens)) \(rect(p.rect))"
                      + " subject=\(p.subjectKind.map(kindName) ?? "none") score=\(num(p.score)) notes=\(p.notes)")
            }
            if picks.isEmpty { print("\(tag) PICK1 \(name) none") }
        }
    }

    // MARK: - Printing (hand-written JSON: fixed 3 decimals, stable key order)

    static func kindName(_ k: SubjectKind) -> String {
        switch k {
        case .person: return "person"
        case .animal: return "animal"
        case .object: return "object"
        case .scene: return "scene"
        }
    }

    static func num(_ v: Double) -> String { v.isFinite ? String(format: "%.3f", v) : "null" }
    static func num(_ v: Double?) -> String { v.map { num($0) } ?? "null" }
    static func bool(_ v: Bool?) -> String { v.map { $0 ? "true" : "false" } ?? "null" }
    static func rect(_ r: CGRect) -> String {
        "[\(num(Double(r.minX))),\(num(Double(r.minY))),\(num(Double(r.width))),\(num(Double(r.height)))]"
    }
    static func string(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// `"key":value` pairs → one JSON object.
    static func object(_ pairs: [(String, String)]) -> String {
        "{" + pairs.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",") + "}"
    }

    static func list(_ items: [String]) -> String { "[" + items.joined(separator: ",") + "]" }

    static func json(_ still: FrameAnalyzer.StillAnalysis, subjects: [StableSubject], size: CGSize) -> String {
        let o = still.observation
        let candidates: [String] = o.candidates.map { c in
            object([("kind", string(kindName(c.kind))), ("box", rect(c.box)), ("confidence", num(c.confidence)),
                    ("contrast", num(c.contrast)), ("luma", num(c.luma)), ("eyesOpen", bool(c.eyesOpen))])
        }
        let stable: [String] = subjects.map { s in
            object([("id", String(s.id)), ("kind", string(kindName(s.kind))), ("box", rect(s.box)),
                    ("confidence", num(s.confidence)), ("eyesOpen", bool(s.eyesOpen)), ("speed", num(s.speed)),
                    ("contrast", num(s.contrast)), ("luma", num(s.luma)), ("importance", num(ShotFinder.importance(s)))])
        }
        let pairs: [(String, String)] = [
            ("size", list([String(Int(size.width)), String(Int(size.height))])),
            ("candidates", list(candidates)),
            ("faces", list(o.faces.map { rect($0.box) })),
            ("faceLuma", list(o.faces.map { num($0.luma) })),
            ("landscape", num(o.landscapeScore)),
            ("sceneLabels", list(o.sceneLabels.map { string($0) })),
            ("brightness", num(o.brightness)),
            ("subjects", list(stable)),
            ("errors", list(still.errors.map { string($0) }))
        ]
        return object(pairs)
    }
}

Tool.run()
