import Foundation

private func clean(_ text: String?) -> String? {
    guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
    return value
}

private extension ContentSource {
    var fields: [String: String]? {
        let result = ["id": id, "name": name, "domain": domain].compactMapValues(clean)
        return result.isEmpty ? nil : result
    }
}

extension ContentMetadata {
    private var categoryIDs: [String] {
        var seen = Set<String>()
        return ([category].compactMap(clean) + categories.compactMap(clean)).filter { seen.insert($0).inserted }
    }

    var vastID: String? {
        guard let registry = clean(idRegistry), let id = clean(id) else { return nil }
        return registry + " " + id
    }

    var vastCategories: String? {
        guard let categoryTaxonomy, [2, 5, 6].contains(categoryTaxonomy) else { return nil }
        return clean(categoryIDs.joined(separator: ","))
    }

    var openRTBContent: [String: Any]? {
        var fields: [String: Any] = [:]
        fields["id"] = clean(id)
        fields["title"] = clean(title)
        fields["url"] = clean(url?.absoluteString)
        fields["series"] = clean(series)
        fields["season"] = clean(season)
        fields["genre"] = clean(genre)
        fields["artist"] = clean(artist)
        fields["album"] = clean(album)
        fields["contentrating"] = clean(contentRating)
        fields["keywords"] = clean(keywords.compactMap(clean).joined(separator: ","))
        fields["channel"] = channel?.fields
        fields["network"] = network?.fields
        fields["producer"] = producer?.fields
        if let episode, episode >= 0 { fields["episode"] = episode }
        if let lengthSeconds, lengthSeconds >= 0 { fields["len"] = lengthSeconds }
        if let context, context > 0 { fields["context"] = context }
        if let productionQuality, productionQuality >= 0 { fields["prodq"] = productionQuality }
        if let liveStream { fields["livestream"] = liveStream ? 1 : 0 }
        if let realTime { fields["realtime"] = realTime ? 1 : 0 }
        if let firstBroadcast { fields["firstbroadcast"] = firstBroadcast ? 1 : 0 }
        if let language = clean(language) {
            if language.range(of: "^[a-zA-Z]{2}$", options: .regularExpression) != nil {
                fields["language"] = language.lowercased()
            } else if language.range(of: "^[a-zA-Z]{2,8}(-[a-zA-Z0-9]{1,8})*$", options: .regularExpression) != nil {
                fields["langb"] = language
            }
        }
        let ids = categoryIDs
        if !ids.isEmpty {
            fields["cat"] = ids
            if let categoryTaxonomy, categoryTaxonomy > 0 { fields["cattax"] = categoryTaxonomy }
        }
        return fields.isEmpty ? nil : fields
    }
}
