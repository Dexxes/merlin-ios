import Foundation

/// Ersetzt in PDFs nicht eingebettete Schriften, die es auf dem Gerät nicht gibt, durch Helvetica.
///
/// PDFKit nimmt für solche Schriften (z. B. „BerlinTypeOffice“ in Drucksachen des Berliner
/// Abgeordnetenhauses) eine schmale Ersatzschrift und setzt sie auf die Zeichenbreiten des
/// Originals – die Wörter zerfallen in einzeln stehende Buchstaben. Mit Helvetica ist der Text
/// lesbar. Zeichenbreiten, Positionen und damit Markierungen bleiben unverändert.
///
/// Geändert wird nur die Kopie im Speicher: Die neuen Schrift-Objekte werden als inkrementelles
/// Update an die Datei angehängt. Alles, was nicht sicher erkannt wird, bleibt, wie es ist.
enum PDFFontSubstitution {

    /// Schriften, die PDFKit auch ohne Einbettung ordentlich darstellt.
    private static let knownFamilies = ["Arial", "Helvetica", "Times", "Courier", "Symbol", "ZapfDingbats"]

    /// - Returns: die ergänzte Datei, oder `nil`, wenn nichts zu ersetzen ist.
    static func patched(_ data: Data, isAvailable: (String) -> Bool) -> Data? {
        // Latin-1 bildet jedes Byte auf genau ein UTF-16-Zeichen ab: Positionen = Byte-Positionen.
        guard let string = String(data: data, encoding: .isoLatin1) else { return nil }
        let text = string as NSString
        // Verschlüsselte Objekte lassen sich nicht einfach neu schreiben.
        guard text.range(of: "/Encrypt").location == NSNotFound else { return nil }

        let objects = readObjects(text, data: data)
        var changed: [Int: String] = [:]

        for (number, font) in objects {
            guard matches(#"/Type\s*/Font(?![A-Za-z])"#, font),
                  matches(#"/Subtype\s*/(TrueType|Type1)(?![A-Za-z0-9])"#, font),
                  matches(#"/Encoding\s*/(WinAnsiEncoding|MacRomanEncoding)"#, font),
                  let name = capture(#"/BaseFont\s*/([^\s/<>\[\]()]+)"#, font),
                  !knownFamilies.contains(where: { name.hasPrefix($0) }),
                  !isAvailable(name),
                  let reference = capture(#"/FontDescriptor\s+(\d+)\s+\d+\s+R"#, font),
                  let descriptorNumber = Int(reference),
                  let descriptor = objects[descriptorNumber],
                  !descriptor.contains("/FontFile"),
                  let flags = capture(#"/Flags\s+(\d+)"#, descriptor).flatMap({ Int($0) }),
                  // Festbreite (1), Serifen (2) und Symbolschriften (4) passen nicht zu Helvetica.
                  flags & 0b111 == 0
            else { continue }

            let bold = name.localizedCaseInsensitiveContains("bold")
            let italic = name.localizedCaseInsensitiveContains("italic")
                || name.localizedCaseInsensitiveContains("oblique")
            let style = (bold ? "Bold" : "") + (italic ? "Oblique" : "")
            let substitute = style.isEmpty ? "Helvetica" : "Helvetica-\(style)"

            changed[number] = replacingName(in: font, key: "BaseFont", with: substitute)
            changed[descriptorNumber] = replacingName(in: descriptor, key: "FontName", with: substitute)
        }

        guard !changed.isEmpty else { return nil }
        return appending(changed, to: data, text: text)
    }

    // MARK: – Lesen

    /// Alle Objekte ohne Stream, auch die aus Objekt-Streams. Spätere Fassungen gewinnen.
    private static func readObjects(_ text: NSString, data: Data) -> [Int: String] {
        var objects: [Int: String] = [:]
        guard let header = try? NSRegularExpression(pattern: #"(?<![0-9])(\d+)\s+\d+\s+obj(?![A-Za-z])"#) else { return objects }
        var cursor = 0
        while cursor < text.length,
              let match = header.firstMatch(in: text as String, range: NSRange(location: cursor, length: text.length - cursor)) {
            let start = match.range.upperBound
            cursor = start
            guard let number = Int(text.substring(with: match.range(at: 1))) else { continue }
            let end = find("endobj", in: text, from: start)
            guard end.location != NSNotFound else { break }
            let stream = find("stream", in: text, from: start)

            if stream.location == NSNotFound || stream.location > end.location {
                objects[number] = text.substring(with: NSRange(location: start, length: end.location - start))
                cursor = end.upperBound
                continue
            }

            let dictionary = text.substring(with: NSRange(location: start, length: stream.location - start))
            var first = stream.upperBound
            if first < text.length, text.character(at: first) == 13 { first += 1 }
            if first < text.length, text.character(at: first) == 10 { first += 1 }
            let close = find("endstream", in: text, from: first)
            guard close.location != NSNotFound else { break }
            cursor = close.upperBound

            if matches(#"/Type\s*/ObjStm"#, dictionary) {
                let bytes = data.subdata(in: data.startIndex + first ..< data.startIndex + close.location)
                for (inner, body) in unpack(bytes, dictionary: dictionary) { objects[inner] = body }
            }
        }
        return objects
    }

    private static func unpack(_ bytes: Data, dictionary: String) -> [(Int, String)] {
        guard matches(#"/Filter\s*\[?\s*/FlateDecode\s*\]?"#, dictionary), !dictionary.contains("/DecodeParms"),
              let count = capture(#"/N\s+(\d+)"#, dictionary).flatMap({ Int($0) }),
              let offset = capture(#"/First\s+(\d+)"#, dictionary).flatMap({ Int($0) }),
              bytes.count > 2,
              // Apples `.zlib` erwartet rohes Deflate, also ohne den zlib-Kopf.
              let inflated = try? (bytes.dropFirst(2) as NSData).decompressed(using: .zlib),
              let content = String(data: inflated as Data, encoding: .isoLatin1) else { return [] }
        let text = content as NSString
        guard offset <= text.length else { return [] }
        let table = text.substring(to: offset).split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        guard count > 0, table.count >= count * 2 else { return [] }

        return (0..<count).compactMap { index in
            let start = offset + table[index * 2 + 1]
            let end = index + 1 < count ? offset + table[index * 2 + 3] : text.length
            guard start >= offset, start <= end, end <= text.length else { return nil }
            return (table[index * 2], text.substring(with: NSRange(location: start, length: end - start)))
        }
    }

    // MARK: – Schreiben

    /// Hängt die geänderten Objekte samt Querverweisen an – als Tabelle oder als Stream,
    /// je nachdem, was die Datei schon benutzt.
    private static func appending(_ changed: [Int: String], to data: Data, text: NSString) -> Data? {
        let marker = text.range(of: "startxref", options: .backwards)
        guard marker.location != NSNotFound,
              let previous = capture(#"^\s*(\d+)"#, text.substring(from: marker.upperBound)).flatMap({ Int($0) }),
              previous < marker.location else { return nil }
        // Trailer bzw. Wörterbuch des letzten Querverweis-Streams.
        let section = text.substring(with: NSRange(location: previous, length: marker.location - previous))
        let isTable = section.hasPrefix("xref")
        let trailer = isTable
            ? section.components(separatedBy: "trailer").last ?? ""
            : section.components(separatedBy: "stream").first ?? ""
        guard let size = capture(#"/Size\s+(\d+)"#, trailer).flatMap({ Int($0) }),
              let root = capture(#"/Root\s+(\d+\s+\d+\s+R)"#, trailer) else { return nil }

        var entries = "/Root \(root) /Prev \(previous)"
        if let info = capture(#"/Info\s+(\d+\s+\d+\s+R)"#, trailer) { entries += " /Info \(info)" }
        if let id = capture(#"/ID\s*(\[[^\]]*\])"#, trailer) { entries += " /ID \(id)" }

        var result = data
        func append(_ string: String) { result.append(string.data(using: .isoLatin1) ?? Data()) }
        var offsets: [(number: Int, offset: Int)] = []
        append("\n")
        for number in changed.keys.sorted() {
            offsets.append((number, result.count))
            append("\(number) 0 obj\n\(changed[number] ?? "")\nendobj\n")
        }

        let xref = result.count
        if isTable {
            append("xref\n")
            for entry in offsets {
                append("\(entry.number) 1\n" + String(format: "%010d 00000 n \n", entry.offset))
            }
            append("trailer\n<< /Size \(size) \(entries) >>\n")
        } else {
            // Der Stream ist selbst ein neues Objekt und steht mit in seinem Verzeichnis.
            offsets.append((size, xref))
            var table = Data()
            for entry in offsets {
                table.append(1)
                withUnsafeBytes(of: UInt32(entry.offset).bigEndian) { table.append(contentsOf: $0) }
                table.append(contentsOf: [0, 0])
            }
            let index = offsets.map { "\($0.number) 1" }.joined(separator: " ")
            append("\(size) 0 obj\n<< /Type /XRef /Size \(size + 1) /W [1 4 2] /Index [\(index)] "
                   + "/Length \(table.count) \(entries) >>\nstream\n")
            result.append(table)
            append("\nendstream\nendobj\n")
        }
        append("startxref\n\(xref)\n%%EOF\n")
        return result
    }

    // MARK: – Hilfen

    private static func find(_ needle: String, in text: NSString, from: Int) -> NSRange {
        text.range(of: needle, options: .literal, range: NSRange(location: from, length: text.length - from))
    }

    private static func matches(_ pattern: String, _ string: String) -> Bool {
        string.range(of: pattern, options: .regularExpression) != nil
    }

    private static func capture(_ pattern: String, _ string: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: string, range: NSRange(location: 0, length: (string as NSString).length))
        else { return nil }
        return (string as NSString).substring(with: match.range(at: 1))
    }

    private static func replacingName(in object: String, key: String, with name: String) -> String {
        object.replacingOccurrences(of: #"/\#(key)\s*/[^\s/<>\[\]()]+"#,
                                    with: "/\(key) /\(name)", options: .regularExpression)
    }
}
