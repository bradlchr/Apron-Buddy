import Foundation

/// Reads recipe metadata and visible recipe text from public web pages.
struct RecipeWebPage {
  var html: String

  var title: String {
    let heading = Self.capture(#"(?is)<h1\b[^>]*>(.*?)</h1\s*>"#, in: html)
    let documentTitle = Self.capture(#"(?is)<title\b[^>]*>(.*?)</title\s*>"#, in: html)
    return Self.plainText(metadata("og:title") ?? heading ?? documentTitle ?? "")
  }

  var visibleText: String {
    let body = Self.capture(#"(?is)<body\b[^>]*>(.*)</body\s*>"#, in: html) ?? html
    let content = Self.capture(#"(?is)<main\b[^>]*>(.*?)</main\s*>"#, in: body)
      ?? Self.capture(#"(?is)<article\b[^>]*>(.*?)</article\s*>"#, in: body)
      ?? body
    let text = Self.plainText(content)
    guard !title.isEmpty else { return text }
    return title + "\n" + text
  }

  /// Apple News share pages may expose the original article as a public link.
  func publisherURL(relativeTo newsURL: URL) -> URL? {
    let canonical = Self.tags("link", in: html).first {
      Self.attribute("rel", in: $0)?.lowercased() == "canonical"
    }.flatMap { Self.attribute("href", in: $0) }
    let storyLink = Self.matches(#"(?is)<a\b([^>]*)>(.*?)</a\s*>"#, in: html)
      .first { match in
        let separatedLabel = match[2].replacingOccurrences(of: #"(?is)</?span\b[^>]*>"#, with: " ", options: .regularExpression)
        let label = Self.plainText(separatedLabel).lowercased()
        return label == "click here" || label == "tap here" || label == "click here tap here"
          || label == "read full story" || label == "read the full story"
      }.flatMap { Self.attribute("href", in: $0[1]) }
    return [canonical, metadata("og:url"), storyLink].compactMap { raw -> URL? in
      guard let raw else { return nil }
      let link = URL(string: Self.decodeEntities(raw), relativeTo: newsURL)?.absoluteURL
      guard let link, Self.isWebURL(link), !Self.isAppleNews(link),
            let host = link.host()?.lowercased(),
            host != "apple.com", !host.hasSuffix(".apple.com") else { return nil }
      return link
    }.first
  }

  var structuredRecipe: ImportedRecipeDraft? {
    for script in Self.matches(#"(?is)<script\b([^>]*)>(.*?)</script\s*>"#, in: html) {
      guard Self.attribute("type", in: script[1])?.caseInsensitiveCompare("application/ld+json") == .orderedSame,
            let data = script[2].data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data),
            let draft = Self.findRecipe(in: json) else { continue }
      return draft
    }
    return microdataRecipe
  }

  private var microdataRecipe: ImportedRecipeDraft? {
    guard html.localizedCaseInsensitiveContains("recipeIngredient"),
          html.localizedCaseInsensitiveContains("recipeInstructions") else { return nil }
    guard let regex = try? NSRegularExpression(pattern: #"(?is)<(/?)([a-z][\w:-]*)\b((?:[^"'<>]|"[^"]*"|'[^']*')*)>"#) else { return nil }
    let markup = html.replacingOccurrences(of: #"(?is)<!--.*?-->|<(script|style)\b[^>]*>.*?</\1\s*>"#,
                                           with: "", options: .regularExpression)
    let source = markup as NSString
    var opened: [String: [(property: String?, start: Int)]] = [:]
    var values: [String: [(offset: Int, value: String)]] = [:]
    let keys: Set<String> = ["name", "description", "recipeIngredient", "recipeInstructions", "recipeYield",
                             "recipeCategory", "prepTime", "cookTime", "calories"]
    let emptyTags: Set<String> = ["meta", "link", "img", "input", "br", "hr", "source", "wbr", "col", "area", "base", "embed", "param", "track"]
    for match in regex.matches(in: markup, range: NSRange(location: 0, length: source.length)) {
      let tag = source.substring(with: match.range(at: 2)).lowercased()
      let offset = match.range.location
      if match.range(at: 1).length > 0 {
        guard let element = opened[tag]?.popLast(), let property = element.property else { continue }
        let value = source.substring(with: NSRange(location: element.start, length: offset - element.start))
        values[property, default: []].append((element.start, value))
      } else {
        let attributes = source.substring(with: match.range(at: 3))
        let property = Self.attribute("itemprop", in: attributes)?.split(whereSeparator: \.isWhitespace)
          .map(String.init).first(where: keys.contains)
        if let property, let value = Self.attribute("content", in: attributes) ?? Self.attribute("datetime", in: attributes) {
          values[property, default: []].append((offset, value))
          if !emptyTags.contains(tag), !attributes.hasSuffix("/") {
            opened[tag, default: []].append((nil, NSMaxRange(match.range)))
          }
        } else if !emptyTags.contains(tag), !attributes.hasSuffix("/") {
          opened[tag, default: []].append((property, NSMaxRange(match.range)))
        }
      }
    }
    func readings(_ key: String) -> [String] {
      (values[key] ?? []).sorted { $0.offset < $1.offset }.map(\.value)
    }
    return Self.makeDraft([
      "name": title.isEmpty ? readings("name").first ?? "" : title,
      "description": readings("description").first ?? "",
      "recipeIngredient": readings("recipeIngredient"),
      "recipeInstructions": readings("recipeInstructions"),
      "recipeYield": readings("recipeYield"),
      "recipeCategory": readings("recipeCategory"),
      "prepTime": readings("prepTime").first ?? "",
      "cookTime": readings("cookTime").first ?? "",
      "nutrition": ["calories": readings("calories").first ?? ""]
    ])
  }

  static func isWebURL(_ url: URL) -> Bool {
    ["http", "https"].contains(url.scheme?.lowercased() ?? "")
      && url.host()?.isEmpty == false && url.user == nil && url.password == nil
  }

  static func importURL(from string: String) -> URL? {
    let text = string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: text) else { return nil }
    if isWebURL(url), !text.contains(where: \.isWhitespace) { return url }
    guard ["applenews", "applenewss"].contains(url.scheme?.lowercased() ?? "") else { return nil }
    let articleID = url.pathComponents.last(where: { $0 != "/" }) ?? url.host()
    guard let articleID, articleID.range(of: #"^[A-Za-z0-9_-]{16,64}$"#, options: .regularExpression) != nil else { return nil }
    return URL(string: "https://apple.news/\(articleID)")
  }

  static func importURL(fromShareText text: String) -> URL? {
    if let url = importURL(from: text) { return url }
    // Some apps share a title and a link as one text attachment.
    guard text.count < 1_500, text.split(whereSeparator: \.isNewline).count <= 3 else { return nil }
    let lines = text.split(whereSeparator: \.isNewline)
    let standaloneLinks = lines.compactMap { importURL(from: String($0)) }
    if standaloneLinks.count == 1 { return standaloneLinks[0] }
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
    let links = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
      .compactMap(\.url).filter(isWebURL)
    return links.count == 1 ? links[0] : nil
  }

  static func isAppleNews(_ url: URL) -> Bool {
    guard let host = url.host()?.lowercased() else { return false }
    return host == "apple.news" || host.hasSuffix(".apple.news") || host == "news.apple.com"
  }

  private func metadata(_ key: String) -> String? {
    Self.tags("meta", in: html).first {
      (Self.attribute("property", in: $0) ?? Self.attribute("name", in: $0))?.lowercased() == key
    }.flatMap { Self.attribute("content", in: $0) }
  }

  private static func findRecipe(in value: Any) -> ImportedRecipeDraft? {
    if let entries = value as? [Any] {
      return entries.lazy.compactMap { findRecipe(in: $0) }.first
    }
    guard let fields = value as? [String: Any] else { return nil }
    let types = (fields["@type"] as? [String]) ?? [fields["@type"] as? String ?? ""]
    if types.contains(where: { $0 == "Recipe" || $0 == "https://schema.org/Recipe" || $0 == "http://schema.org/Recipe" }),
       let draft = makeDraft(fields) {
      return draft
    }
    for key in ["mainEntity", "@graph", "hasPart", "itemListElement", "item"] {
      if let nested = fields[key], let draft = findRecipe(in: nested) { return draft }
    }
    return nil
  }

  private static func makeDraft(_ fields: [String: Any]) -> ImportedRecipeDraft? {
    let name = plainText(fields["name"] as? String ?? "")
    let ingredients = SimpleRecipeParser.parseIngredients(ingredientLines(fields["recipeIngredient"]))
    let steps = instructionSteps(fields["recipeInstructions"])
    guard !name.isEmpty, !ingredients.isEmpty, !steps.isEmpty else { return nil }
    let category = (fields["recipeCategory"] as? String) ?? (fields["recipeCategory"] as? [String])?.first ?? ""
    let nutrition = fields["nutrition"] as? [String: Any]
    let calories = firstNumber(in: nutrition?["calories"]) ?? 0
    return ImportedRecipeDraft(
      name: name,
      summary: plainText(fields["description"] as? String ?? ""),
      category: DishCategory.infer(name: name, category: category, ingredients: ingredients).rawValue,
      servings: min(24, max(1, firstNumber(in: fields["recipeYield"]) ?? 4)),
      caloriesPerServing: calories,
      prepMinutes: durationMinutes(fields["prepTime"]),
      cookMinutes: durationMinutes(fields["cookTime"]),
      ingredients: ingredients,
      steps: steps,
      aiExtracted: false
    )
  }

  private static func ingredientLines(_ value: Any?) -> [String] {
    if let lines = value as? [String] { return lines.flatMap { ingredientLines($0) } }
    guard let text = value as? String else { return [] }
    return plainText(text).split(separator: "\n").map(String.init)
  }

  private static func instructionSteps(_ value: Any?) -> [RecipeStep] {
    if let entries = value as? [Any] { return entries.flatMap { instructionSteps($0) } }
    if let text = value as? String {
      return SimpleRecipeParser.parseInstructions(plainText(text).components(separatedBy: .newlines))
    }
    guard let entry = value as? [String: Any] else { return [] }
    if let children = entry["itemListElement"] { return instructionSteps(children) }
    if let item = entry["item"] { return instructionSteps(item) }
    let text = plainText(entry["text"] as? String ?? "")
    guard !text.isEmpty else {
      return instructionSteps(entry["name"])
    }
    let name = plainText(entry["name"] as? String ?? "")
    var step = SimpleRecipeParser.parseStep(text)
    if !name.isEmpty, name.count <= 85, !step.detail.hasPrefix(name),
       name.range(of: #"(?i)^(?:step\s+)?\d+[.)]?$"#, options: .regularExpression) == nil {
      step.title = name
    }
    return [step]
  }

  private static func firstNumber(in value: Any?) -> Int? {
    if let array = value as? [Any] { return array.lazy.compactMap { firstNumber(in: $0) }.first }
    if let value = value as? Int { return max(0, value) }
    guard let text = value as? String else { return nil }
    return capture(#"(\d+)"#, in: text).flatMap(Int.init)
  }

  private static func durationMinutes(_ value: Any?) -> Int {
    guard let text = value as? String,
          let duration = matches(#"(?i)^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$"#, in: text).first else { return 0 }
    let days = min(7, Int(duration[1]) ?? 0)
    let hours = min(168, Int(duration[2]) ?? 0)
    let minutes = min(10_080, Int(duration[3]) ?? 0)
    let seconds = min(604_800, Int(duration[4]) ?? 0)
    return days * 1440 + hours * 60 + minutes + (seconds + 59) / 60
  }

  static func plainText(_ html: String) -> String {
    let text = html
      .replacingOccurrences(of: #"(?is)<!--.*?-->|<(script|style|head|nav|footer|noscript|svg|form)\b[^>]*>.*?</\1\s*>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: #"(?is)<(?:br|hr)\b[^>]*>|</?(?:h[1-6]|p|li|div|section|tr|blockquote)\b[^>]*>"#, with: "\n", options: .regularExpression)
      .replacingOccurrences(of: #"(?is)</?[a-z][^>]*>"#, with: "", options: .regularExpression)
    return decodeEntities(text).split(whereSeparator: \.isNewline).compactMap { line -> String? in
      let cleaned = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      return cleaned.isEmpty ? nil : cleaned
    }.joined(separator: "\n")
  }

  private static func decodeEntities(_ text: String) -> String {
    let named: [String: String] = [
      "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "thinsp": " ",
      "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "ndash": "–", "mdash": "—",
      "deg": "°", "times": "×", "hellip": "…", "bull": "•", "frac14": "¼", "frac12": "½",
      "frac34": "¾", "frasl": "⁄", "eacute": "é", "Eacute": "É"
    ]
    let pattern = #/&(#(?:[xX][0-9a-fA-F]+|[0-9]+)|[a-zA-Z][a-zA-Z0-9]*);/#
    var result = text
    for match in text.matches(of: pattern).reversed() {
      let entity = match.1
      let replacement: String?
      if entity.hasPrefix("#") {
        let number = entity.dropFirst()
        let hex = number.first?.lowercased() == "x"
        replacement = UInt32(hex ? number.dropFirst() : number, radix: hex ? 16 : 10)
          .flatMap(Unicode.Scalar.init).map(String.init)
      } else {
        replacement = named[String(entity)]
      }
      if let replacement {
        let range = NSRange(match.range, in: text)
        if let current = Range(range, in: result) { result.replaceSubrange(current, with: replacement) }
      }
    }
    return result
  }

  private static func tags(_ name: String, in html: String) -> [String] {
    matches("(?is)<\(name)\\b([^>]*)>", in: html).map { $0[1] }
  }

  private static func attribute(_ name: String, in tag: String) -> String? {
    let pattern = "(?i)(?:^|\\s)\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"
    return matches(pattern, in: tag).first?.dropFirst().first { !$0.isEmpty }
  }

  private static func capture(_ pattern: String, in text: String) -> String? {
    matches(pattern, in: text).first?[1]
  }

  private static func matches(_ pattern: String, in text: String) -> [[String]] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
      (0..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
      }
    }
  }
}
