import Foundation
import HighlightCore
import SafariServices

/// Bridges the Safari Web Extension floating highlighter toolbar with the offline SQLite
/// EN → TR dictionary and shared App Group vocabulary repository.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    private let dictionaryService = SharedWorkspace.makeDictionaryService()
    private let highlightRepository = HighlightRepository(
        baseDirectory: SharedWorkspace.highlightsDirectory()
    )

    func beginRequest(with context: NSExtensionContext) {
        let requestItem = context.inputItems.first as? NSExtensionItem
        let rawMessage: Any?
        if #available(iOS 17.0, *) {
            rawMessage = requestItem?.userInfo?[SFExtensionMessageKey]
        } else {
            rawMessage = requestItem?.userInfo?["message"]
        }

        let payload = rawMessage as? [String: Any] ?? [:]
        let responseBody = handleMessage(payload)

        let responseItem = NSExtensionItem()
        if #available(iOS 17.0, *) {
            responseItem.userInfo = [SFExtensionMessageKey: responseBody]
        } else {
            responseItem.userInfo = ["message": responseBody]
        }
        context.completeRequest(returningItems: [responseItem], completionHandler: nil)
    }

    private func handleMessage(_ message: [String: Any]) -> [String: Any] {
        let action = (message["action"] as? String) ?? ""

        switch action {
        case "loadPage":
            let url = (message["url"] as? String) ?? ""
            let documentID = HighlightRepository.canonicalWebDocumentID(for: url)
            let items = highlightRepository.list(forDocument: documentID)
            return [
                "ok": true,
                "documentID": documentID,
                "highlights": items.map(serializeHighlight)
            ]

        case "paintPhrase":
            let rawText = ((message["text"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawText.isEmpty else {
                return ["ok": false, "error": "Empty text"]
            }

            let colorRaw = (message["color"] as? String) ?? "yellow"
            let color = HighlightColor(rawValue: colorRaw) ?? .yellow
            let url = (message["url"] as? String) ?? ""
            let title = (message["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let save = (message["save"] as? Bool) ?? true

            let documentID = HighlightRepository.canonicalWebDocumentID(for: url)
            let lookup = try? dictionaryService.lookup(rawText)
            let summary = DictionaryService.turkishSummary(for: lookup)

            let highlight = FreehandHighlight.selection(
                documentID: documentID,
                extractedText: rawText,
                lookupTerm: lookup?.matchedTerm,
                turkishSummary: summary,
                color: color,
                sourceTitle: (title?.isEmpty == false) ? title : url,
                // PDFs opened from Files have an identifier here, not a link to go back to.
                sourceURL: url.hasPrefix("http") ? url : nil
            )

            if save {
                highlightRepository.add(highlight)
            }

            return [
                "ok": true,
                "highlight": serializeHighlight(highlight),
                "lookup": serializeLookup(lookup)
            ]

        case "lookupOnly":
            let rawText = ((message["text"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let lookup = try? dictionaryService.lookup(rawText)
            return [
                "ok": true,
                "lookup": serializeLookup(lookup)
            ]

        case "updateColor":
            guard let idString = message["id"] as? String,
                  let uuid = UUID(uuidString: idString),
                  let documentID = message["documentID"] as? String,
                  let colorRaw = message["color"] as? String,
                  let color = HighlightColor(rawValue: colorRaw) else {
                return ["ok": false, "error": "Invalid parameters"]
            }
            highlightRepository.updateColor(id: uuid, documentID: documentID, color: color)
            return ["ok": true]

        case "deleteHighlight":
            guard let idString = message["id"] as? String,
                  let uuid = UUID(uuidString: idString),
                  let documentID = message["documentID"] as? String else {
                return ["ok": false, "error": "Invalid parameters"]
            }
            highlightRepository.delete(id: uuid, documentID: documentID)
            return ["ok": true]

        default:
            return ["ok": false, "error": "Unknown action: \(action)"]
        }
    }

    private func serializeHighlight(_ highlight: FreehandHighlight) -> [String: Any] {
        [
            "id": highlight.id.uuidString,
            "documentID": highlight.documentID,
            "extractedText": highlight.extractedText,
            "lookupTerm": highlight.lookupTerm ?? "",
            "turkishSummary": highlight.turkishSummary ?? "",
            "color": highlight.color.rawValue,
            "sourceTitle": highlight.sourceTitle ?? "",
            "sourceURL": highlight.sourceURL ?? ""
        ]
    }

    private func serializeLookup(_ lookup: DictionaryLookupResult?) -> Any {
        guard let lookup else { return NSNull() }
        let entries: [[String: Any]] = lookup.entries.map { entry in
            [
                "id": entry.id,
                "headword": entry.headword,
                "normalized": entry.normalized,
                "pos": entry.pos,
                "ipa": entry.ipa ?? "",
                "meanings": entry.meanings,
                "examples": entry.examples
            ]
        }
        return [
            "query": lookup.query,
            "matchedTerm": lookup.matchedTerm,
            "lemmaUsed": lookup.lemmaUsed ?? "",
            "isPhrase": lookup.isPhrase,
            "entries": entries
        ]
    }
}
