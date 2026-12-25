import AppKit
import UniformTypeIdentifiers

enum AttachmentPasteboard {
    static let imageTypes: [(NSPasteboard.PasteboardType,String)] = [(.png,"png"),(NSPasteboard.PasteboardType(UTType.jpeg.identifier),"jpg"),(NSPasteboard.PasteboardType(UTType.gif.identifier),"gif"),
                                                                     (NSPasteboard.PasteboardType(UTType.webP.identifier),"webp"),(NSPasteboard.PasteboardType(UTType.heic.identifier),"heic")]
    static var dragTypes: [NSPasteboard.PasteboardType] { [.fileURL,.tiff] + imageTypes.map(\.0) + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) } }
    static func fileURLs(_ pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        return urls.filter { (try? $0.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == false }
    }
    static func image(_ pasteboard: NSPasteboard) -> (data: Data,ext: String)? {
        if hasRichTextDocument(pasteboard) { return nil }
        if let text = pasteboard.string(forType:.string)?.trimmingCharacters(in:.whitespacesAndNewlines), !text.isEmpty, !isURLString(text) {
            return nil
        }
        for (type,ext) in imageTypes { if let data = pasteboard.data(forType:type), !data.isEmpty { return (data,ext) } }
        if let data = pasteboard.data(forType:.tiff), let png = NSBitmapImageRep(data:data)?.representation(using:.png,properties:[:]) { return (png,"png") }
        return nil
    }
    private static func isURLString(_ text: String) -> Bool {
        if text.contains("\n") || text.contains("\r") { return false }
        let lower = text.lowercased()
        for prefix in ["http://","https://","file://"] {
            if lower.hasPrefix(prefix), lower.count > prefix.count { return true }
        }
        if let url = URL(string:text), let scheme = url.scheme?.lowercased(), ["http","https","file"].contains(scheme) {
            return true
        }
        return false
    }
    private static func hasRichTextDocument(_ pasteboard: NSPasteboard) -> Bool {
        if let rtf = pasteboard.data(forType:.rtf), !rtf.isEmpty { return true }
        if let rtfd = pasteboard.data(forType:.rtfd), !rtfd.isEmpty { return true }
        if let html = pasteboard.string(forType:.html)?.trimmingCharacters(in:.whitespacesAndNewlines), !html.isEmpty {
            return !isPureImageHTML(html)
        }
        return false
    }
    private static func isPureImageHTML(_ html: String) -> Bool {
        guard html.range(of:#"<img\b"#,options:[.regularExpression,.caseInsensitive]) != nil else { return false }
        var stripped = html.replacingOccurrences(of:#"(?is)<!--.*?-->"#,with:"",options:.regularExpression)
        stripped = stripped.replacingOccurrences(of:#"(?is)<(?:meta|style|head|script)\b[^>]*>.*?</(?:meta|style|head|script)>"#,with:"",options:.regularExpression)
        stripped = stripped.replacingOccurrences(of:#"(?is)<(?:meta|link)\b[^>]*>"#,with:"",options:.regularExpression)
        stripped = stripped.replacingOccurrences(of:#"(?is)<[^>]+>"#,with:"",options:.regularExpression)
        stripped = stripped.replacingOccurrences(of:"&nbsp;",with:" ",options:.caseInsensitive)
        return stripped.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    static func offersAttachments(_ pasteboard: NSPasteboard) -> Bool {
        !fileURLs(pasteboard).isEmpty || pasteboard.canReadObject(forClasses:[NSFilePromiseReceiver.self],options:nil) || image(pasteboard) != nil
    }
}
