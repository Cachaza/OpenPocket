import SwiftUI
import CoreImage
import PocketKit
import UniformTypeIdentifiers

/// File names are local to the library. Edits never touch a user's source.
struct ProfileLibrary {
    let directory: URL
    init(directory: URL = URL.applicationSupportDirectory.appending(path: "OpenPocket/LUTs")) {
        self.directory = directory
    }

    func files() throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        return try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey,.isSymbolicLinkKey], options: .skipsHiddenFiles)
            .filter { url in
                let info = try url.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey])
                return info.isRegularFile == true && info.isSymbolicLink != true &&
                    ["cube","png"].contains(url.pathExtension.lowercased())
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func decode(_ file: URL, hald: Bool = false) throws -> Cube {
        let limits = CIFilter(name: "CIColorCubeWithColorSpace")?.attributes["inputCubeDimension"] as? [String:Any]
        guard let min = limits?[kCIAttributeMin] as? NSNumber, let max = limits?[kCIAttributeMax] as? NSNumber else {
            throw PocketError("Core Image did not report supported cube sizes.")
        }
        let range = min.intValue...max.intValue
        if file.pathExtension.lowercased() == "png" {
            return try Cube(png: file, supported: range, hald: hald || file.lastPathComponent.lowercased().hasSuffix(".hald.png"))
        }
        return try Cube(text: String(contentsOf: file, encoding: .utf8), supported: range)
    }

    func add(_ source: URL, hald: Bool) throws -> URL {
        let useHald = hald && source.pathExtension.lowercased() == "png"
        let name = useHald && !source.lastPathComponent.lowercased().hasSuffix(".hald.png")
            ? source.deletingPathExtension().lastPathComponent + ".hald.png" : source.lastPathComponent
        guard !name.hasPrefix(".") else { throw PocketError("Choose a visible file name for the LUT.") }
        let file = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard !FileManager.default.fileExists(atPath: file.path) else {
            throw PocketError("Already in the library. Rename the file or select the existing LUT.")
        }
        _ = try Self.decode(source, hald: useHald)
        // Data copy also resolves a file symlink instead of importing a link.
        try Data(contentsOf: source).write(to: file, options: .withoutOverwriting)
        return file
    }

    func rename(_ source: URL, to proposed: String) throws -> URL {
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/") else {
            throw PocketError("Choose a file name without slashes or a leading dot.")
        }
        let suffix = source.lastPathComponent.lowercased().hasSuffix(".hald.png") ? "hald.png" : source.pathExtension
        let url = directory.appendingPathComponent(name + "." + suffix)
        guard url.lastPathComponent.lowercased().hasSuffix(".hald.png") == source.lastPathComponent.lowercased().hasSuffix(".hald.png")
        else { throw PocketError("The .hald suffix is reserved for Hald PNGs.") }
        if url != source { try FileManager.default.moveItem(at: source, to: url) }
        return url
    }
}

extension Studio {
    var profileName: String { lutName ?? look.style.rawValue }
    func selectStyle(_ style: FilmStyle) {
        var next = look
        next.cube = nil; next.style = style; next.compareOriginal = false
        lutName = nil; look = next
        UserDefaults.standard.set(style.rawValue, forKey: "profile")
    }
    func selectLUT(_ file: URL) throws {
        var next = look
        next.cube = try ProfileLibrary.decode(file)
        next.style = .original; next.compareOriginal = false
        lutName = file.lastPathComponent; look = next
        UserDefaults.standard.set(lutName, forKey: "profile")
    }
    func loadProfiles() throws {
        profiles = try library.files()
        if let logProfile {
            if let file = profiles.first(where: { $0.lastPathComponent == logProfile }) { try setLogProfile(file) }
            else { try setLogProfile(nil); error = "Missing D-Log M transform. Choose another cube in Adjust." }
        }
        guard let selection = UserDefaults.standard.string(forKey: "profile") else { return }
        if let style = FilmStyle(rawValue: selection) { selectStyle(style) }
        else if let file = profiles.first(where: { $0.lastPathComponent == selection }) { try selectLUT(file) }
        else { throw PocketError("The saved LUT is missing. Import it again or select another look.") }
    }
    func setLogProfile(_ file: URL?) throws {
        let cube = try file.map { try ProfileLibrary.decode($0) }
        logProfile = file?.lastPathComponent
        UserDefaults.standard.set(logProfile, forKey: "logProfile")
        media.setLogTransform(cube)
    }
    func chooseLUT(hald: Bool = false, log: Bool = false) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = hald ? [.png] : [UTType(filenameExtension: "cube") ?? .data, .png]
        panel.allowsMultipleSelection = !log
        panel.message = hald ? "Choose square Hald CLUTs with red changing fastest." :
            "Choose Rec. 709 3D cubes or 8-bit PNG strips and tiled atlases. For Hald PNGs use Import Hald."
        guard panel.runModal() == .OK else { return }
        var errors: [String] = []
        var first: URL?
        for url in panel.urls {
            do {
                let added = try library.add(url, hald: hald)
                if first == nil { first = added }
            } catch { errors.append(url.lastPathComponent + " · " + error.localizedDescription) }
        }
        do {
            profiles = try library.files()
            if let first { if log { try setLogProfile(first) } else { try selectLUT(first) } }
        } catch { errors.append(error.localizedDescription) }
        if !errors.isEmpty { self.error = errors.joined(separator: "\n") }
    }
}

struct ProfilePicker: View {
    @ObservedObject var studio: Studio
    @State private var editing: URL?
    @State private var removing: URL?
    @State private var name = ""
    @State private var preview: CIImage?
    var body: some View {
        VStack(alignment: .leading, spacing: StudioLayout.padding) {
            HStack {
                Text("Looks & LUTs").font(.headline)
                Spacer()
                Menu("Import") {
                    Button("3D cube or PNG atlas…") { studio.chooseLUT() }
                    Button("Hald PNG…") { studio.chooseLUT(hald: true) }
                }.fixedSize()
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: StudioLayout.padding) {
                ForEach(FilmStyle.allCases, id: \.self) { style in
                    let selected = studio.lutName == nil && studio.look.style == style
                    Button { studio.selectStyle(selected ? .original : style) } label: {
                        VStack(spacing: StudioLayout.padding/2) {
                            StyleSample(frame: preview, style: style, pipeline: studio.media.pipeline)
                                .overlay { RoundedRectangle(cornerRadius: StudioLayout.padding/2)
                                    .strokeBorder(selected ? StudioLayout.accent : .clear, lineWidth: 2) }
                            Text(style.rawValue).font(.caption).foregroundStyle(selected ? StudioLayout.accent : .primary)
                        }
                    }.frame(width: StudioLayout.tile).buttonStyle(.plain)
                        .accessibilityLabel(style.rawValue).accessibilityValue(selected ? "Selected" : "")
                }
                }
            }.fixedSize(horizontal: false, vertical: true)
            if !studio.live {
                Menu {
                    Button("Off") { try? studio.setLogProfile(nil) }
                    ForEach(studio.profiles, id: \.self) { file in
                        Button(file.lastPathComponent) {
                            do { try studio.setLogProfile(file) } catch { studio.error = error.localizedDescription }
                        }
                    }
                    Divider()
                    Button("Import conversion LUT…") { studio.chooseLUT(log: true) }
                    Link("DJI Pocket 3 conversion LUT", destination: URL(string: "https://www.dji.com/downloads/softwares/osmo-pocket-3-dlog-to-rec709")!)
                } label: { Text("Auto D-Log M  ·  " + (studio.logProfile ?? "Off")).lineLimit(1) }
                .help("Applied before looks only when the Pocket reports D-Log M. The SD original is untouched.")
            }
            ForEach(studio.profiles, id: \.self) { file in
                let selected = file.lastPathComponent == studio.lutName
                HStack {
                    Button {
                        do { if selected { studio.selectStyle(.original) } else { try studio.selectLUT(file) } }
                        catch { studio.error = error.localizedDescription }
                    } label: {
                        Label(file.lastPathComponent, systemImage: selected ? "checkmark.circle.fill" : "cube")
                            .foregroundStyle(selected ? StudioLayout.accent : .primary).lineLimit(1)
                    }.buttonStyle(.plain)
                    Spacer()
                    Menu {
                        Button("Rename…") {
                            name = file.deletingPathExtension().lastPathComponent
                            if name.lowercased().hasSuffix(".hald") { name.removeLast(".hald".count) }
                            editing = file
                        }
                        Button("Remove from library…", role: .destructive) { removing = file }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Manage " + file.lastPathComponent)
                }
            }
            if studio.lutName != nil || studio.look.style != .original {
                HStack {
                    Slider(value: $studio.look.intensity, in: 0...1) { Text("Strength") }
                    Text(studio.look.intensity, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
            }
            Toggle("Compare original on monitor", isOn: $studio.look.compareOriginal)
            if studio.live { Toggle("Apply look to recording", isOn: $studio.look.bake).disabled(studio.locked) }
            else { Label("Preview only · SD colour is set on the Pocket", systemImage: "eye").font(.caption).foregroundStyle(.secondary) }
        }.toggleStyle(.switch).controlSize(.small)
        .task {
            // One shared sample for visible tiles at the 10 Hz camera feedback cadence.
            while !Task.isCancelled {
                preview = studio.media.pipeline.profileFrame()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        .alert("Rename LUT", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { file in
            TextField("Name",text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                do {
                    let updated = try studio.library.rename(file, to: name)
                    studio.profiles = try studio.library.files()
                    if studio.logProfile == file.lastPathComponent { try studio.setLogProfile(updated) }
                    if studio.lutName == file.lastPathComponent { try studio.selectLUT(updated) }
                } catch { studio.error = error.localizedDescription }
            }
        }
        .confirmationDialog("Remove this copy from OpenPocket?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { file in
            Button("Remove " + file.lastPathComponent, role: .destructive) {
                do {
                    try FileManager.default.removeItem(at: file)
                    if studio.logProfile == file.lastPathComponent { try studio.setLogProfile(nil) }
                    if studio.lutName == file.lastPathComponent { studio.selectStyle(.original) }
                    studio.profiles = try studio.library.files()
                } catch { studio.error = error.localizedDescription }
            }
        }
    }
}

private struct StyleSample: View {
    let frame: CIImage?
    let style: FilmStyle
    let pipeline: ImagePipeline
    @State private var sample: CGImage?
    var body: some View {
        Color.black.overlay {
            if let sample { Image(decorative: sample, scale: 1).resizable().scaledToFill() }
            else { Image(systemName: "camera.filters").foregroundStyle(.secondary) }
        }.frame(height: StudioLayout.tile * 9 / 16).clipShape(RoundedRectangle(cornerRadius: StudioLayout.padding/2))
        .task(id: frame.map(ObjectIdentifier.init)) {
            guard let frame else { sample = nil; return }
            let scale = StudioLayout.tile * 2 / frame.extent.width
            let small = frame.transformed(by: .init(scaleX: scale, y: scale))
            let context = pipeline.context
            sample = await Task.detached(priority: .userInitiated) {
                let result = Look(style: style).apply(small, warp: nil)
                return context.createCGImage(result, from: result.extent)
            }.value
        }
    }
}
