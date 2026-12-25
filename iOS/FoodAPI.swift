import Core
import Foundation
import UIKit

/// The two places food numbers come from besides the bundled list: the user's server (AI estimates) and Open Food Facts (barcodes).
enum FoodAPI {
    /// `refused` carries the server's `error` text, to pick a message; it is never shown.
    enum Failure: Error { case noServer, offline, refused(String), notFound }

    /// POST <server address>/food/estimate. Either text or image, or both.
    static func estimate(text: String?, image: UIImage?, meal: Meal) async throws -> FoodEstimate {
        guard let address = Keychain.read(.serverAddress).flatMap(URL.init(string:)) else { throw Failure.noServer }
        struct Body: Encodable { let text: String?; let image: String?; let meal: Meal }
        var request = URLRequest(url: address.appending(path: "food/estimate"), timeoutInterval: 45)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(text: text, image: image.flatMap(jpeg)?.base64EncodedString(), meal: meal))
        let (data, status) = try await send(request)
        switch status {
        case 200..<300:
            guard let estimate = try? JSONDecoder().decode(FoodEstimate.self, from: data) else { throw Failure.refused("Unreadable answer") }
            return estimate
        case 404: throw Failure.notFound
        default:
            struct Reply: Decodable { let error: String }
            throw Failure.refused((try? JSONDecoder().decode(Reply.self, from: data))?.error ?? "HTTP \(status)")
        }
    }

    /// Open Food Facts, straight from the phone. nil when it doesn't know the product or its calories.
    static func product(barcode: String) async throws -> Food? {
        // The same product may be listed as EAN-13 ("0" + UPC-A) or as UPC-A.
        var codes = [barcode]
        if barcode.count == 13, barcode.hasPrefix("0") { codes.append(String(barcode.dropFirst())) }
        if barcode.count == 12 { codes.append("0" + barcode) }
        for code in codes {
            var request = URLRequest(
                url: URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=code,product_name,brands,nutriments,serving_size,serving_quantity&lc=pt")!,
                timeoutInterval: 20)
            request.setValue("Kilo/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
            let (data, status) = try await send(request)
            if status == 404 { continue }
            guard (200..<300).contains(status) else { throw Failure.refused("HTTP \(status)") }
            if let food = food(from: data, code: code) { return food }
        }
        return nil
    }

    private static func food(from data: Data, code: String) -> Food? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let product = json["product"] as? [String: Any],
              let n = product["nutriments"] as? [String: Any] else { return nil }
        // OFF sends numbers sometimes as strings.
        func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init) }
        guard let kcal = number(n["energy-kcal_100g"]) ?? number(n["energy_100g"]).map({ $0 / 4.184 }) else { return nil }
        let brand = (product["brands"] as? String)?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
        let name = (product["product_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? brand ?? code
        let serving = number(product["serving_quantity"]).flatMap { grams in
            grams > 0 ? Portion(label: (product["serving_size"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "1 porção", grams: grams) : nil
        }
        return Food(
            id: "off:\(code)", name: name, brand: brand, barcode: code, source: .label,
            per100g: Nutrients(
                kcal: kcal, protein: number(n["proteins_100g"]) ?? 0,
                carbs: number(n["carbohydrates_100g"]) ?? 0, fat: number(n["fat_100g"]) ?? 0),
            portions: serving.map { [$0] } ?? [])
    }

    private static func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch is URLError {
            throw Failure.offline
        }
    }

    /// Long side at most 1280 px, quality 0.7: enough for the AI, small enough for a mobile upload.
    private static func jpeg(_ image: UIImage) -> Data? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let ratio = min(1, 1280 / max(pixels.width, pixels.height, 1))
        let size = CGSize(width: (pixels.width * ratio).rounded(), height: (pixels.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Drawing also bakes in the photo's orientation.
        return UIGraphicsImageRenderer(size: size, format: format)
            .image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.7)
    }
}
