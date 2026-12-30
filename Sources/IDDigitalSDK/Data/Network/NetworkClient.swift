import Foundation
@_implementationOnly import FactoryKit

struct EmptyBody: Codable {}

/// A helper struct to decode the specific error code from the backend on failure.
struct ErrorResponse: Decodable {
  let code: String?
  let message: String?
}

protocol NetworkClient {
  func get<T: Decodable>(path: String) async throws -> T
  func post<T: Decodable>(path: String, body: some Encodable) async throws -> T
  func postAndExpectEmptyResponse(path: String, body: some Encodable) async throws
  /// POST with JSON body from a dictionary. Returns raw response for endpoints that don't use ApiResponse envelope (e.g. challenge execute/validate).
  func postWithJSONBody(path: String, body: [String: Any]) async throws -> (Data, HTTPURLResponse)
  func delete(path: String) async throws
}

final class DefaultNetworkClient: NetworkClient {
  @Injected(\.apiKey) private var apiKey
  @Injected(\.environment) private var environment
  @Injected(\.customBaseUrl) private var customBaseUrl
  @Injected(\.deviceIdentifierProvider) private var deviceIdentifierProvider
  @Injected(\.deviceAssociationStorage) private var deviceAssociationStorage
  
  private var baseUrl: String {
    if let customBaseUrl, !customBaseUrl.isEmpty {
      return customBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
    switch environment {
    case .staging:
      return "https://auth.identificaciondigital.com.uy/api/v2/sdk"
    case .production:
      return "https://auth.identidaddigital.com.uy/api/v2/sdk"
    }
  }
  private let urlSession: URLSession
  private let encoder: JSONEncoder
  private let decoder: JSONDecoder
  
  init(urlSession: URLSession = .shared) {
    self.urlSession = urlSession
    self.encoder = JSONEncoder()
    self.encoder.keyEncodingStrategy = .convertToSnakeCase
    
    let dateFormatter = DateFormatter()
    dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSXXXXX"
    dateFormatter.locale = Locale(identifier: "en_US_POSIX")
    dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
    
    self.decoder = JSONDecoder()
    self.decoder.keyDecodingStrategy = .convertFromSnakeCase
    self.decoder.dateDecodingStrategy = .formatted(dateFormatter)
  }
  
  func get<T: Decodable>(path: String) async throws -> T {
    let (data, response) = try await makeRequest(path: path, method: "GET", body: EmptyBody())
    do {
      let apiResponse = try decoder.decode(ApiResponse<T>.self, from: data)
      return apiResponse.data
    } catch {
      let raw = String(data: data, encoding: .utf8) ?? "(no string)"
      #if DEBUG
      print("[IDDigitalSDK] GET decode failed for \(response.url?.absoluteString ?? "?"): \(error.localizedDescription)")
      print("[IDDigitalSDK] Raw response: \(raw.prefix(500))")
      #endif
      throw IDDigitalError.badResponse(statusCode: -1, responseBody: "JSON decoding failed: \(error.localizedDescription)")
    }
  }

  func post<T: Decodable>(path: String, body: some Encodable) async throws -> T {
    let (data, response) = try await makeRequest(path: path, method: "POST", body: body)
    do {
      let apiResponse = try decoder.decode(ApiResponse<T>.self, from: data)
      return apiResponse.data
    } catch {
      let raw = String(data: data, encoding: .utf8) ?? "(no string)"
      #if DEBUG
      print("[IDDigitalSDK] POST decode failed for \(response.url?.absoluteString ?? "?"): \(error.localizedDescription)")
      print("[IDDigitalSDK] Raw response: \(raw.prefix(500))")
      #endif
      throw IDDigitalError.badResponse(statusCode: -1, responseBody: "JSON decoding failed: \(error.localizedDescription)")
    }
  }
  
  func postAndExpectEmptyResponse(path: String, body: some Encodable) async throws {
    _ = try await makeRequest(path: path, method: "POST", body: body)
  }

  func postWithJSONBody(path: String, body: [String: Any]) async throws -> (Data, HTTPURLResponse) {
    let bodyData = try JSONSerialization.data(withJSONObject: body)
    return try await makeRequestRaw(path: path, method: "POST", bodyData: bodyData)
  }

  func delete(path: String) async throws {
    _ = try await makeRequest(path: path, method: "DELETE", body: EmptyBody())
  }
  
  private func makeRequest(path: String, method: String, body: some Encodable) async throws -> (Data, HTTPURLResponse) {
    let bodyData: Data? = (body is EmptyBody) ? nil : try encoder.encode(body)
    let (data, httpResponse) = try await makeRequestRaw(path: path, method: method, bodyData: bodyData)
    guard (200...299).contains(httpResponse.statusCode) else {
      let responseBody = String(data: data, encoding: .utf8)
      logNetworkError(url: httpResponse.url, method: method, statusCode: httpResponse.statusCode, responseBody: responseBody)
      throw Self.mapHttpError(statusCode: httpResponse.statusCode, data: data)
    }
    return (data, httpResponse)
  }

  static func mapHttpError(statusCode: Int, data: Data) -> IDDigitalError {
    let responseBody = String(data: data, encoding: .utf8)
    let decoder = JSONDecoder()
    if let errorResponse = try? decoder.decode(ErrorResponse.self, from: data),
       let code = errorResponse.code,
       !code.isEmpty {
      switch code {
      case "invalid-sdk-api-key":
        return .invalidApiKey(reason: errorResponse.message ?? responseBody ?? "Invalid SDK API key")
      case "invalid-device-association-token":
        // Local storage said an association exists, but the backend no longer
        // recognizes its token (e.g. deactivated/removed on ID Digital's side).
        return .deviceNotAssociated
      case "invalid-identity-document":
        return .invalidDocument(reason: errorResponse.message ?? responseBody ?? "Invalid identity document")
      case "transaction-not-found":
        return .transactionNotFound
      case "validation-session-not-found":
        return .validationSessionNotFound
      case "session-has-uncompleted-challenges":
        return .sessionHasUncompletedChallenges
      case "forbidden":
        return .forbidden
      case "challenge-not-found", "invalid-challenge":
        return .invalidChallengeId(reason: errorResponse.message ?? responseBody ?? "Invalid challenge")
      case "too-many-attempts":
        return .tooManyAttempts
      case "invalid-pin":
        return .invalidPin(reason: errorResponse.message ?? "Incorrect PIN")
      case "liveness-failed":
        return .challengeValidationFailed()
      case "invalid-challenge-type":
        return .unexpectedResponse(statusCode: statusCode, responseBody: responseBody)
      default:
        break
      }
    }
    switch statusCode {
    case 400, 404, 422:
      return .badResponse(statusCode: statusCode, responseBody: responseBody)
    case 500...599:
      return .serviceUnavailable(statusCode: statusCode, responseBody: responseBody)
    default:
      return .unexpectedResponse(statusCode: statusCode, responseBody: responseBody)
    }
  }

  private func logNetworkError(url: URL?, method: String, statusCode: Int, responseBody: String?) {
    #if DEBUG
    let body = responseBody ?? "(empty)"
    print("[IDDigitalSDK] HTTP \(statusCode) \(method) \(url?.absoluteString ?? "?")")
    print("[IDDigitalSDK] Response: \(body)")
    #endif
  }

  /// Raw request; caller interprets status (used for challenge execute/validate).
  private func makeRequestRaw(path: String, method: String, bodyData: Data?) async throws -> (Data, HTTPURLResponse) {
    guard let url = URL(string: "\(baseUrl)/\(path)") else {
      throw IDDigitalError.unknown(cause: nil)
    }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
    if let apiKey = self.apiKey {
      request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
    }
    let fingerprint = await deviceIdentifierProvider.getDeviceFingerprint()
    request.setValue(fingerprint, forHTTPHeaderField: "x-device-fingerprint")
    if let association = await deviceAssociationStorage.get() {
      request.setValue("Bearer \(association.token)", forHTTPHeaderField: "Authorization")
    }
    request.httpBody = bodyData
    do {
      let (data, response) = try await urlSession.data(for: request)
      guard let httpResponse = response as? HTTPURLResponse else {
        throw IDDigitalError.unexpectedResponse(statusCode: -1, responseBody: nil)
      }
      return (data, httpResponse)
    } catch {
      if error is IDDigitalError { throw error }
      throw error.toIDDigitalError()
    }
  }
}
