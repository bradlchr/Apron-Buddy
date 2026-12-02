import CoreFoundation
import Foundation
import PDFKit
import UniformTypeIdentifiers
import Vision
import ImageIO
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

/// An extracted recipe for review before it is saved to the library.
struct ImportedRecipeDraft {
  var name: String
  var summary: String
  var category: String
  var servings: Int
  var caloriesPerServing: Int = 0
  var prepMinutes: Int
  var cookMinutes: Int
  var ingredients: [RecipeIngredient]
  var steps: [RecipeStep]
  var goodFor: [RecipeGoodFor] = []
  var aiExtracted = true
}

/// Failures encountered while reading or extracting recipe content.
enum RecipeImportError: LocalizedError {
  case unsupportedFile
  case unreadableFile
  case noTextFound
  case unreadablePage
  case incompleteWebRecipe
  case appleNewsRecipeUnavailable
  case modelUnavailable
  case modelUnsupported

  var errorDescription: String? {
    switch self {
    case .unsupportedFile: "This file type can’t be read yet. Try a PDF, text file, or recipe link."
    case .unreadableFile: "Apron Buddy couldn’t read that file. Try sharing it again."
    case .noTextFound: "No recipe text was found. You can paste the recipe below instead."
    case .unreadablePage: "Apron Buddy couldn’t open this page. Try the original recipe link, or paste or scan the recipe."
    case .incompleteWebRecipe: "This page didn’t provide both the ingredients and the method. Try the original recipe link, or paste or scan the recipe."
    case .appleNewsRecipeUnavailable: "This Apple News link didn’t provide the full recipe. Try sharing the publisher’s recipe link, or paste or scan the ingredients and directions from News."
    case .modelUnavailable: "Apple Intelligence isn’t available on this device right now. You can still add the recipe by hand."
    case .modelUnsupported: "AI recipe extraction isn’t available on this system version."
    }
  }
}

/// Reads recipe source text from URLs, documents, and recognized images.
enum RecipeSourceReader {
  /// Recognizes text from image pages and joins successful results in page order.
  /// - Throws: `RecipeImportError.noTextFound` when no page yields text.
  static func text(fromImagePages pages: [Data]) throws -> String {
    let text = pages.compactMap { data -> String? in
      guard let recognized = try? recognizeText(in: data) else { return nil }
      return recognized
    }.joined(separator: "\n\n")
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw RecipeImportError.noTextFound
    }
    return text
  }

  /// Reads text from a local file or remote URL, using OCR for supported local images and PDFs.
  ///
  /// Local PDF text extraction reads at most 20 pages; scanned PDFs use a separate OCR limit.
  /// - Throws: A source-reading, recognition, or networking error.
  static func text(from url: URL) async throws -> String {
    if url.isFileURL {
      if ["html", "htm"].contains(url.pathExtension.lowercased()),
         let html = try? String(contentsOf: url, encoding: .utf8) {
        return RecipeWebPage(html: html).visibleText
      }
      if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
        guard let imageData = compressedImageData(from: url, maxPixelSize: 1600) else {
          throw RecipeImportError.unreadableFile
        }
        return try recognizeText(in: imageData)
      }
      if let document = PDFDocument(url: url) {
        let pageLimit = min(document.pageCount, 20)
        let pageText = (0..<pageLimit).compactMap { document.page(at: $0)?.string }
          .joined(separator: "\n\n")
        if !pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          return String(pageText.prefix(40_000))
        }
        return try recognizeText(in: document)
      }
      if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
        return text
      }
      if let data = try? Data(contentsOf: url), let ocr = try? recognizeText(in: data), !ocr.isEmpty {
        return ocr
      }
      throw RecipeImportError.unsupportedFile
    }

    let (data, response) = try await URLSession.shared.data(from: url)
    if response.mimeType == UTType.pdf.preferredMIMEType,
       let document = PDFDocument(data: data), let text = document.string, !text.isEmpty {
      return text
    }
    guard let html = String(data: data, encoding: .utf8) else { throw RecipeImportError.unreadableFile }
    return RecipeWebPage(html: html).visibleText
  }

  /// Reads public recipe markup first, then tries the visible recipe text.
  static func webRecipe(from url: URL, session: URLSession = .shared) async throws -> (draft: ImportedRecipeDraft, publisher: String) {
    let sourceIsNews = RecipeWebPage.isAppleNews(url)
    var page = try await downloadPage(at: url, session: session)
    if RecipeWebPage.isAppleNews(page.url), page.web?.structuredRecipe == nil,
       let publisher = page.web?.publisherURL(relativeTo: page.url) {
      do {
        page = try await downloadPage(at: publisher, session: session)
      } catch let error as URLError where error.code == .cancelled {
        throw error
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        throw RecipeImportError.appleNewsRecipeUnavailable
      }
    }

    let publisher = page.url.host() ?? "Website"
    if let draft = page.web?.structuredRecipe { return (draft, publisher) }
    if let text = page.text ?? page.web?.visibleText, !text.isEmpty {
      let source = String(text.prefix(18_000))
      let draft = SimpleRecipeParser.extract(from: source, suggestedName: page.web?.title ?? publisher, allowIncomplete: false)
      if !draft.ingredients.isEmpty, !draft.steps.isEmpty { return (draft, publisher) }

      // A landing page or an article preview is insufficient input for a recipe.
      if !RecipeWebPage.isAppleNews(page.url),
         (!draft.ingredients.isEmpty || !draft.steps.isEmpty),
         let extracted = try? await OnDeviceRecipeAI.extract(from: source),
         !extracted.ingredients.isEmpty, !extracted.steps.isEmpty {
        return (extracted, publisher)
      }
    }
    try Task.checkCancellation()
    throw sourceIsNews || RecipeWebPage.isAppleNews(page.url)
      ? RecipeImportError.appleNewsRecipeUnavailable : RecipeImportError.incompleteWebRecipe
  }

  private static func downloadPage(at url: URL, session: URLSession) async throws -> (url: URL, web: RecipeWebPage?, text: String?) {
    guard RecipeWebPage.isWebURL(url) else { throw RecipeImportError.unreadablePage }
    var request = URLRequest(url: url, timeoutInterval: 20)
    request.setValue("text/html,application/xhtml+xml,application/pdf,text/plain;q=0.9,*/*;q=0.1", forHTTPHeaderField: "Accept")
    let (data, response) = try await session.data(for: request)
    guard let response = response as? HTTPURLResponse,
          let finalURL = response.url, RecipeWebPage.isWebURL(finalURL),
          (200..<300).contains(response.statusCode) else {
      throw RecipeWebPage.isAppleNews(url) ? RecipeImportError.appleNewsRecipeUnavailable : RecipeImportError.unreadablePage
    }
    if response.mimeType == UTType.pdf.preferredMIMEType, let document = PDFDocument(data: data) {
      let text = document.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return (finalURL, nil, text.isEmpty ? try recognizeText(in: document) : text)
    }
    let encoding = response.textEncodingName
      .map { CFStringConvertIANACharSetNameToEncoding($0 as CFString) }
      .flatMap { $0 == kCFStringEncodingInvalidId ? nil : String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding($0)) }
    guard let text = encoding.flatMap({ String(data: data, encoding: $0) }) ?? String(data: data, encoding: .utf8)
      ?? String(data: data, encoding: .windowsCP1252) else { throw RecipeImportError.unreadablePage }
    if response.mimeType == "text/plain" { return (finalURL, nil, text) }
    return (finalURL, RecipeWebPage(html: text), nil)
  }

  /// Creates an orientation-corrected JPEG thumbnail, or nil if decoding or encoding fails.
  static func compressedImageData(from url: URL, maxPixelSize: Int = 1800) -> Data? {
    autoreleasepool {
      let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
      guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
      let thumbnailOptions: CFDictionary = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        kCGImageSourceShouldCacheImmediately: true
      ] as CFDictionary
      guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { return nil }
      let output = NSMutableData()
      guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
        return nil
      }
      CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.76] as CFDictionary)
      guard CGImageDestinationFinalize(destination) else { return nil }
      return output as Data
    }
  }

  private static func recognizeText(in data: Data) throws -> String {
    try autoreleasepool {
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.usesLanguageCorrection = true
      try VNImageRequestHandler(data: data).perform([request])
      let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
      guard !text.isEmpty else { throw RecipeImportError.noTextFound }
      return text
    }
  }

  private static func recognizeText(in document: PDFDocument) throws -> String {
    var pageTexts: [String] = []
    let pageLimit = min(document.pageCount, 12)
    for index in 0..<pageLimit {
      let pageText: String? = autoreleasepool {
        guard let page = document.page(at: index),
              let data = imageData(for: page) else { return nil }
        return try? recognizeText(in: data)
      }
      if let pageText { pageTexts.append(pageText) }
    }
    guard !pageTexts.isEmpty else { throw RecipeImportError.noTextFound }
    return pageTexts.joined(separator: "\n\n")
  }

  private static func imageData(for page: PDFPage) -> Data? {
    let size = CGSize(width: 1300, height: 1750)
    #if canImport(UIKit)
    return page.thumbnail(of: size, for: .mediaBox).jpegData(compressionQuality: 0.72)
    #elseif canImport(AppKit)
    let image = page.thumbnail(of: size, for: .mediaBox)
    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
    return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.72])
    #else
    return nil
    #endif
  }
}

/// Extracts structured recipe drafts using the on-device language model when available.
enum OnDeviceRecipeAI {
  /// Extracts a draft from source text using the on-device model.
  /// - Throws: An availability, generation, or extraction error.
  static func extract(from source: String) async throws -> ImportedRecipeDraft {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, macOS 26.0, *) {
      guard case .available = SystemLanguageModel.default.availability else {
        throw RecipeImportError.modelUnavailable
      }
      let session = LanguageModelSession(instructions: """
        You are a careful recipe editor. Extract only details explicitly supported by the source. Keep the full ingredients and every instruction in source order. Ignore web navigation, article previews, and unrelated suggestions. Return an empty list for missing ingredients or directions. Keep ingredient quantities, units, and steps faithful to the source. Remove repeated ingredient words such as egg egg and keep units separate. Preserve any named ingredient groups, such as Cake and Frosting. Keep instructions such as divided, melted, and as needed in notes. Clean up instruction formatting, preserving cooking temperatures and time ranges. Choose a familiar category (Poultry, Seafood, Appetizer, Dessert, Baking, Pasta, Breakfast, Vegetarian, Soup, or Dinner), and add supported occasion tags. Capture calories per serving only when the source explicitly lists them; use zero when they are missing, and never estimate nutrition. If another detail is missing, use a sensible short value and never invent safety guidance. Return a concise recipe.
        """)
      let response = try await session.respond(to: source, generating: GeneratedRecipe.self)
      let value = response.content
      let ingredients = value.ingredients.map {
        IngredientNormalization.clean(RecipeIngredient(amount: max(0, $0.amount), unit: $0.unit, name: $0.name, note: $0.note, section: $0.section))
      }
      return ImportedRecipeDraft(
        name: value.name,
        summary: value.summary,
        category: DishCategory.infer(name: value.name, category: value.category, ingredients: ingredients).rawValue,
        servings: max(1, value.servings),
        caloriesPerServing: max(0, value.caloriesPerServing),
        prepMinutes: max(0, value.prepMinutes),
        cookMinutes: max(0, value.cookMinutes),
        ingredients: ingredients,
        steps: value.steps.map {
          let timer = CookingTimeMention.matches(in: $0.detail).first.map { ($0.seconds + 59) / 60 }
          return RecipeStep(title: $0.title, detail: $0.detail, timerMinutes: timer ?? max(0, $0.timerMinutes))
        },
        goodFor: RecipeGoodFor.allCases.filter { tag in
          value.tags.contains { $0.caseInsensitiveCompare(tag.title) == .orderedSame }
        },
        aiExtracted: true
      )
    }
    #endif
    throw RecipeImportError.modelUnsupported
  }
}

/// Extracts a recipe draft using text-based parsing heuristics.
enum SimpleRecipeParser {
  private enum Section {
    case details
    case ingredients
    case method
    case end
  }

  /// Parses source text using headings and ingredient and step heuristics.
  static func extract(from source: String, suggestedName: String, allowIncomplete: Bool = true) -> ImportedRecipeDraft {
    let lines = source
      .replacingOccurrences(of: "\r", with: "\n")
      .replacingOccurrences(
        of: #"(?im)^([ \t]*(?:recipe ingredients|ingredients|method|instructions|directions|preparation|steps))[ \t]*:[ \t]*(?=\S)"#,
        with: "$1\n", options: .regularExpression)
      .replacingOccurrences(of: #"(?m)(?<=\S)[ \t]+[•●▪][ \t]+"#, with: "\n• ", options: .regularExpression)
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let fallbackTitle = suggestedName
      .replacingOccurrences(of: ".pdf", with: "", options: .caseInsensitive)
      .replacingOccurrences(of: ".txt", with: "", options: .caseInsensitive)
    let titleLine = lines.first
    let name: String
    if let titleLine, !isHeading(titleLine), !looksLikeIngredient(titleLine), titleLine.count < 100 {
      name = titleLine
    } else {
      name = fallbackTitle.isEmpty ? "Imported recipe" : fallbackTitle
    }
    var section = Section.details
    var ingredientLines: [String] = []
    var stepLines: [String] = []
    var details: [String] = []

    let hasIngredientHeading = lines.contains(where: isIngredientHeading)
    let hasMethodHeading = lines.contains(where: isMethodHeading)
    for line in lines {
      if line == name { continue }
      if isIngredientHeading(line) { section = .ingredients; continue }
      if isMethodHeading(line) { section = .method; continue }
      if isEndHeading(line), section != .details { section = .end; continue }

      switch section {
      case .ingredients:
        if !hasMethodHeading, looksLikeNumberedStep(line) {
          section = .method
          stepLines.append(line)
        } else {
          ingredientLines.append(line)
        }
      case .method:
        if line.range(of: #"(?i)^step\s+\d+\s*[:.]?$"#, options: .regularExpression) == nil {
          stepLines.append(line)
        }
      case .details:
        if !hasMethodHeading, looksLikeNumberedStep(line) {
          stepLines.append(line)
        } else if !hasIngredientHeading, looksLikeIngredient(line) {
          ingredientLines.append(line)
        } else {
          details.append(line)
        }
      case .end:
        break
      }
    }

    let ingredients = parseIngredients(ingredientLines)
    var steps = parseInstructions(stepLines)
    if allowIncomplete, steps.isEmpty {
      let body = lines.count > 1 ? lines.dropFirst().joined(separator: "\n") : source
      if !body.isEmpty { steps = [RecipeStep(title: "Imported recipe text", detail: body)] }
    }
    if allowIncomplete, steps.isEmpty {
      steps = [RecipeStep(title: "Add your first step", detail: "Edit this recipe and add its cooking method.")]
    }

    let summary = details.first(where: { $0.count > 12 && $0.count < 180 })
      ?? "Imported from \(fallbackTitle.isEmpty ? "a shared source" : fallbackTitle)."
    let category = DishCategory.infer(name: name, category: "", ingredients: ingredients).rawValue
    let servings = firstInteger(matching: #"(?i)(?:serves|servings|yield)\s*(?:about\s*)?(\d+)"#, in: source) ?? 4
    return ImportedRecipeDraft(
      name: name,
      summary: summary,
      category: category,
      servings: min(24, max(1, servings)),
      caloriesPerServing: firstInteger(
        matching: #"(?i)(?:calories|kcal)\s*(?:per serving)?\s*[:·]?\s*(\d{1,4})|(\d{1,4})\s*(?:kcal|calories)(?:\s+per serving)?"#,
        in: source
      ) ?? 0,
      prepMinutes: duration(for: #"prep(?:aration)?"#, in: lines),
      cookMinutes: duration(for: #"cook(?:ing)?"#, in: lines),
      ingredients: ingredients,
      steps: steps,
      aiExtracted: false
    )
  }

  private static func isHeading(_ line: String) -> Bool {
    isIngredientHeading(line) || isMethodHeading(line) || isEndHeading(line)
  }

  private static func isIngredientHeading(_ line: String) -> Bool {
    heading(line).range(of: #"^(?:recipe )?ingredients(?:\s*\(.*\)|\s*[·•]\s*\d+|\s+\d+)?$"#, options: .regularExpression) != nil
      || ["what you'll need", "what you need", "you will need"].contains(heading(line))
  }

  private static func isMethodHeading(_ line: String) -> Bool {
    heading(line).range(
      of: #"^(?:(?:cooking |recipe )?(?:method|instructions|directions)|(?:preparation|steps|how to make it))(?:\s*[·•]\s*\d+(?: steps)?)?$"#,
      options: .regularExpression
    ) != nil
  }

  private static func isEndHeading(_ line: String) -> Bool {
    ["notes", "recipe notes", "tips", "nutrition", "nutrition facts", "nutrition information", "ratings", "reviews", "comments", "more recipes"].contains(heading(line))
  }

  private static func heading(_ line: String) -> String {
    line.lowercased().replacingOccurrences(of: "’", with: "'")
      .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
  }

  private static func looksLikeNumberedStep(_ line: String) -> Bool {
    line.range(of: #"(?i)^\s*(?:step\s+\d+\s*[:.)-]\s*|\d+[.)]\s+)\p{L}"#, options: .regularExpression) != nil
  }

  private static func looksLikeIngredient(_ line: String) -> Bool {
    line.range(of: #"^\s*(?:[-•*]\s*)?(?:\d|[¼½¾⅓⅔⅛⅜⅝⅞])"#, options: .regularExpression) != nil
  }

  static func parseIngredients(_ lines: [String]) -> [RecipeIngredient] {
    var section: String?
    return lines.compactMap { line in
      if !looksLikeIngredient(line), line.count < 60,
         line.hasSuffix(":") || line.lowercased().hasPrefix("for the ") {
        section = line.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        return nil
      }
      guard var ingredient = parseIngredient(line) else { return nil }
      ingredient.section = section
      return IngredientNormalization.clean(ingredient)
    }
  }

  static func parseInstructions(_ lines: [String]) -> [RecipeStep] {
    let numbered = lines.map {
      $0.replacingOccurrences(of: #"(?<=[.!?])[ \t]+(?=(?:Step\s+)?\d{1,2}[.):]\s+\p{L})"#,
                              with: "\n", options: [.regularExpression, .caseInsensitive])
    }.flatMap { $0.components(separatedBy: .newlines) }
    let containsNumberedSteps = numbered.filter(looksLikeNumberedStep).count > 1
    var combined: [String] = []
    for line in numbered where !line.isEmpty {
      if containsNumberedSteps, !looksLikeNumberedStep(line), !combined.isEmpty {
        combined[combined.count - 1] += " " + line
      } else {
        combined.append(line)
      }
    }
    return combined.map(parseStep).filter { !$0.detail.isEmpty }
  }

  private static func parseIngredient(_ sourceLine: String) -> RecipeIngredient? {
    let line = sourceLine.replacingOccurrences(of: #"^\s*[-•*]\s*"#, with: "", options: .regularExpression)
    guard !line.isEmpty else { return nil }
    let pattern = #"^\s*(\d+\s+\d+[/⁄]\d+|\d+[/⁄]\d+|\d*\s*[¼½¾⅓⅔⅛⅜⅝⅞]|\d+(?:\.\d+)?)\s*(.*)$"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
          let quantityRange = Range(match.range(at: 1), in: line),
          let remainderRange = Range(match.range(at: 2), in: line) else {
      return RecipeIngredient(amount: 0, unit: "", name: line)
    }
    let amount = KitchenQuantity.parse(String(line[quantityRange])) ?? 0
    let remainder = String(line[remainderRange]).trimmingCharacters(in: .whitespaces)
    let words = remainder.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
    guard !words.isEmpty else { return nil }
    let knownUnits: Set<String> = ["tsp", "teaspoon", "teaspoons", "tbsp", "tablespoon", "tablespoons", "cup", "cups", "oz", "ounce", "ounces", "lb", "lbs", "pound", "pounds", "g", "gram", "grams", "kg", "ml", "l", "litre", "litres", "liter", "liters", "clove", "cloves", "bunch", "bunches", "pinch", "pinches", "can", "cans", "stick", "sticks"]
    let unit = knownUnits.contains(words[0].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))) ? words[0] : ""
    let name = unit.isEmpty ? remainder : words.dropFirst().joined(separator: " ")
    return RecipeIngredient(amount: amount, unit: unit, name: name.isEmpty ? remainder : name)
  }

  static func parseStep(_ sourceLine: String) -> RecipeStep {
    let cleaned = sourceLine.replacingOccurrences(of: #"(?i)^\s*(?:[-•*]\s*)?(?:step\s+\d+\s*[:.)-]\s*|\d+[.)]\s+)|^\s*[-•*]\s+"#, with: "", options: .regularExpression)
    let timer = CookingTimeMention.matches(in: cleaned).first.map { ($0.seconds + 59) / 60 } ?? 0
    let sentence = cleaned.range(of: #"[.!?](?:\s|$)"#, options: .regularExpression)
      .map { cleaned[..<$0.lowerBound] } ?? cleaned[...]
    let title: String
    if sentence.count > 65, let space = sentence.prefix(65).lastIndex(where: \.isWhitespace) {
      title = String(sentence[..<space]) + "…"
    } else {
      title = String(sentence.prefix(65))
    }
    return RecipeStep(title: title.isEmpty ? "Continue" : title, detail: cleaned, timerMinutes: timer)
  }

  private static func firstInteger(matching pattern: String, in value: String) -> Int? {
    guard let range = value.range(of: pattern, options: .regularExpression),
          let match = value[range].range(of: #"\d+"#, options: .regularExpression) else { return nil }
    return Int(value[match])
  }

  private static func duration(for label: String, in lines: [String]) -> Int {
    let heading = "(?i)^\\s*\(label)(?:\\s+time)?\\s*[:·-]?\\s*(?=\\d|half\\b)"
    guard let line = lines.first(where: { $0.range(of: heading, options: .regularExpression) != nil }),
          let prefix = line.range(of: heading, options: .regularExpression) else { return 0 }
    let value = String(line[prefix.upperBound...])
    if let time = CookingTimeMention.matches(in: value).first { return (time.seconds + 59) / 60 }
    return firstInteger(matching: #"^\d+"#, in: value) ?? 0
  }
}

#if canImport(FoundationModels)
@Generable(description: "A recipe carefully extracted from source text")
private struct GeneratedRecipe {
  var name: String
  var summary: String
  var category: String
  @Guide(description: "Supported tags when appropriate: Quick weeknight, Event, Birthday, Large groups, Kid-friendly, Meal prep, Potluck, Holiday, Date night")
  var tags: [String]
  @Guide(description: "Number of servings", .range(1...24))
  var servings: Int
  @Guide(description: "Calories per serving when explicitly stated in the source, otherwise zero", .range(0...5000))
  var caloriesPerServing: Int
  @Guide(description: "Preparation time in minutes", .range(0...600))
  var prepMinutes: Int
  @Guide(description: "Cooking time in minutes", .range(0...1200))
  var cookMinutes: Int
  var ingredients: [GeneratedIngredient]
  var steps: [GeneratedStep]
}

@Generable(description: "A recipe ingredient with its quantity")
private struct GeneratedIngredient {
  var amount: Double
  var unit: String
  var name: String
  var note: String
  @Guide(description: "Exact name of the ingredient group when stated in the recipe, for example Frosting; otherwise nil")
  var section: String?
}

@Generable(description: "One instruction in a recipe")
private struct GeneratedStep {
  var title: String
  var detail: String
  @Guide(description: "Timer duration in minutes, or zero if no timer is stated", .range(0...1440))
  var timerMinutes: Int
}
#endif
