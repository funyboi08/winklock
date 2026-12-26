import Accelerate
import AppKit
import FaceEngine
import ImageIO
import UniformTypeIdentifiers
import WinklockArt
import WinklockCore

// Developer tool. Not part of the app.
//
//   winklock-dev icon <file.iconset>      render the app icon
//   winklock-dev moods <file.png>         render the character's four moods
//   winklock-dev bench <folder>           measure accuracy on photos named Person_Name_0001.jpg

func save(_ image: CGImage?, _ path: String) {
    guard let image, let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("cannot write \(path)") }
    CGImageDestinationAddImage(d, image, nil)
    precondition(CGImageDestinationFinalize(d))
}

struct Photo { let person: String, file: String, print: [Float] }

/// Labelling mistakes in LFW, published on the dataset's own errata list.
let mislabelled: Set<String> = ["Recep_Tayyip_Erdogan_0004", "Michael_Schumacher_0008"]
/// One man, filed under two first names.
let samePerson = ["Joseph_Blatter": "Sepp_Blatter"]

func bench(_ folder: String) {
    let files = (FileManager.default.enumerator(atPath: folder)?.allObjects as? [String] ?? [])
        .filter { $0.hasSuffix(".jpg") }.sorted()
    let started = Date(), lock = NSLock(), workers = 4
    var photos: [Photo] = [], revisions: Set<UInt64> = [], noFace = 0
    DispatchQueue.concurrentPerform(iterations: workers) { w in
        let engine = WLFaceEngine()
        for i in stride(from: w, to: files.count, by: workers) {
            autoreleasepool {
                let url = URL(fileURLWithPath: folder).appendingPathComponent(files[i])
                guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return }
                let centre = engine.faces(in: image).min { a, b in
                    hypot(a.box.midX - 0.5, a.box.midY - 0.5) < hypot(b.box.midX - 0.5, b.box.midY - 0.5)
                }
                lock.lock(); defer { lock.unlock() }
                guard let face = centre, let data = face.print else { noFace += 1; return }
                let file = url.deletingPathExtension().lastPathComponent
                let person = file.split(separator: "_").dropLast().joined(separator: "_")
                if mislabelled.contains(file) { return }
                revisions.insert(face.printRevision)
                photos.append(Photo(person: samePerson[person] ?? person, file: file, print: data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }))
            }
        }
    }
    photos.sort { $0.file < $1.file }
    let n = photos.count, dim = photos[0].print.count
    print("\(n) photos, \(Set(photos.map(\.person)).count) people, \(noFace) without a face, model \(revisions), \(Int(Date().timeIntervalSince(started))) s")

    let all = photos.flatMap(\.print)
    var random = SystemRandomNumberGenerator()
    var genuine: [Float] = [], impostors: [Float] = [], worst: [(Float, String, String)] = []
    for (person, group) in Dictionary(grouping: photos.indices, by: { photos[$0].person }) where group.count >= 6 {
        for _ in 0..<3 {
            let order = group.shuffled(using: &random), enrolled = Set(order.prefix(5))
            let look = averagePrint(order.prefix(5).map { photos[$0].print })!
            var scores = [Float](repeating: 0, count: n)
            cblas_sgemv(CblasRowMajor, CblasNoTrans, Int32(n), Int32(dim), 1, all, Int32(dim), look, 1, 0, &scores, 1)
            var top: (Float, String) = (-1, "")
            for i in 0..<n where !enrolled.contains(i) {
                if photos[i].person == person { genuine.append(scores[i]) } else {
                    impostors.append(scores[i])
                    if scores[i] > top.0 { top = (scores[i], photos[i].file) }
                }
            }
            worst.append((top.0, person, top.1))
        }
    }
    print("\(genuine.count) owner attempts, \(impostors.count) stranger attempts (single frames)")
    for t: Float in [0.80, 0.82, 0.84, 0.86, 0.87, 0.88, 0.89, 0.90, 0.92] {
        let wrong = impostors.filter { $0 >= t }.count, missed = Double(genuine.filter { $0 < t }.count) / Double(genuine.count)
        print(String(format: "  threshold %.2f   strangers accepted %6d   owner frames missed %.2f%%", t, wrong, missed * 100))
    }
    print("closest strangers:", worst.sorted { $0.0 > $1.0 }.prefix(5).map { String(format: "%.3f", $0.0) }.joined(separator: " "))
}

let args = CommandLine.arguments
switch (args.dropFirst().first, args.count) {
case ("icon", 3):
    try FileManager.default.createDirectory(atPath: args[2], withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        save(Render.icon(pixels: size), "\(args[2])/icon_\(size)x\(size).png")
        save(Render.icon(pixels: size * 2), "\(args[2])/icon_\(size)x\(size)@2x.png")
    }
case ("moods", 3): save(Render.moods(pixels: 240), args[2])
case ("bench", 3): bench(args[2])
default:
    print("usage: winklock-dev icon <out.iconset> | moods <out.png> | bench <folder>")
    exit(2)
}
