import Flutter
import Foundation
import PhrLlm
import os

/// Serves the local_llm channel. All native work runs on one serial queue, so calls are
/// serialized and never block the main thread. Logs carry the model file name, counts and
/// durations, never prompt or output text.
final class LocalLlmBridge {
  private struct LlmError: Error {
    let code: String
    let message: String
  }

  private static let errorBufferSize = 512
  private static let logger = Logger(subsystem: "tech.softwareologists.phr", category: "PhrLlm")

  private let queue = DispatchQueue(label: "tech.softwareologists.phr.local_llm")

  private let cancelLock = NSLock()
  private var liveModel: OpaquePointer?
  private var issued: Int64 = 0
  private var cancelledUpTo: Int64 = 0

  // Touched only on `queue`.
  private var model: OpaquePointer?
  private var loadedPath: String?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "isSupported":
      perform(result, failureCode: "INTERNAL") { vl_is_supported() != 0 }
    case "loadModel":
      guard let path = args?["path"] as? String,
            let contextTokens = (args?["contextTokens"] as? NSNumber)?.int32Value,
            let threads = (args?["threads"] as? NSNumber)?.int32Value else {
        result(FlutterError(code: "LOAD_FAILED", message: "Missing loadModel arguments.", details: nil))
        return
      }
      perform(result, failureCode: "LOAD_FAILED") {
        try self.load(path: path, contextTokens: contextTokens, threads: threads)
        return nil
      }
    case "generateJson":
      generate(args, result: result, schema: args?["jsonSchema"] as? String, requiresSchema: true)
    case "getBackendInfo":
      perform(result, failureCode: "INTERNAL") {
        guard let model = self.model else { return "" }
        return Self.backendInfo(model)
      }
    case "cancelGeneration":
      cancelGeneration()
      result(nil)
    case "setBackgroundWorkActive":
      result(nil)
    case "unloadModel":
      let reason = (args?["reason"] as? String) ?? "requested"
      perform(result, failureCode: "INTERNAL") {
        self.unload(reason: reason)
        return nil
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func unloadForMemoryWarning() {
    queue.async { self.unload(reason: "memory_warning") }
  }

  private func cancelGeneration() {
    cancelLock.lock()
    cancelledUpTo = issued
    let current = liveModel
    cancelLock.unlock()
    if let current = current {
      vl_cancel(current)
    }
  }

  private func generate(
    _ args: [String: Any]?,
    result: @escaping FlutterResult,
    schema: String?,
    requiresSchema: Bool
  ) {
    guard let system = args?["systemPrompt"] as? String,
          let user = args?["userPrompt"] as? String,
          let maxTokens = (args?["maxTokens"] as? NSNumber)?.int32Value,
          let temperature = (args?["temperature"] as? NSNumber)?.floatValue,
          !(requiresSchema && schema == nil) else {
      result(FlutterError(code: "GENERATE_FAILED", message: "Missing generate arguments.", details: nil))
      return
    }
    cancelLock.lock()
    issued += 1
    let ticket = issued
    cancelLock.unlock()
    perform(result, failureCode: "GENERATE_FAILED") {
      if let m = self.model { vl_reset_cancel(m) }
      self.cancelLock.lock()
      let isCancelled = ticket <= self.cancelledUpTo
      self.cancelLock.unlock()
      if isCancelled {
        throw LlmError(code: "CANCELLED", message: "cancelled")
      }
      guard let model = self.model else {
        throw LlmError(code: "NOT_LOADED", message: "No model is loaded.")
      }
      return try self.generateLoaded(
        model, system: system, user: user, schema: schema, maxTokens: maxTokens, temperature: temperature)
    }
  }

  private func generateLoaded(
    _ model: OpaquePointer,
    system: String,
    user: String,
    schema: String?,
    maxTokens: Int32,
    temperature: Float
  ) throws -> String {
    var stats = vl_stats()
    var errorBuffer = [CChar](repeating: 0, count: Self.errorBufferSize)
    let name = Self.fileName(loadedPath)
    let errorLength = errorBuffer.count
    let output: UnsafeMutablePointer<CChar>? = system.withCString { systemPtr in
      user.withCString { userPtr in
        Self.withOptionalCString(schema) { schemaPtr in
          vl_generate(
            model, systemPtr, userPtr, schemaPtr, maxTokens, temperature,
            &stats, &errorBuffer, errorLength)
        }
      }
    }
    let grammar = schema != nil ? "yes" : "no"
    guard let output = output else {
      let message = String(cString: errorBuffer)
      if message == "cancelled" {
        throw LlmError(code: "CANCELLED", message: message)
      }
      Self.logger.error(
        "generate failed model=\(name, privacy: .public) grammar=\(grammar, privacy: .public)")
      throw LlmError(code: "GENERATE_FAILED", message: message.isEmpty ? "Generation failed." : message)
    }
    defer { vl_free_string(output) }
    Self.logger.info(
      "generate model=\(name, privacy: .public) promptTokens=\(stats.prompt_tokens, privacy: .public) cachedTokens=\(stats.cached_prompt_tokens, privacy: .public) outputTokens=\(stats.output_tokens, privacy: .public) durationMs=\(stats.duration_ms, privacy: .public) grammar=\(grammar, privacy: .public)"
    )
    return String(cString: output)
  }

  private func load(path: String, contextTokens: Int32, threads: Int32) throws {
    if model != nil && loadedPath == path { return }
    if model != nil { unload(reason: "replaced") }
    let name = Self.fileName(path)
    let started = DispatchTime.now().uptimeNanoseconds
    var errorBuffer = [CChar](repeating: 0, count: Self.errorBufferSize)
    let errorLength = errorBuffer.count
    let loaded = path.withCString { vl_load($0, contextTokens, threads, &errorBuffer, errorLength) }
    let durationMs = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
    guard let loaded = loaded else {
      let message = String(cString: errorBuffer)
      Self.logger.error(
        "load failed model=\(name, privacy: .public) contextTokens=\(contextTokens, privacy: .public) threads=\(threads, privacy: .public) durationMs=\(durationMs, privacy: .public)"
      )
      throw LlmError(code: "LOAD_FAILED", message: message.isEmpty ? "Model load failed." : message)
    }
    model = loaded
    cancelLock.lock()
    liveModel = loaded
    cancelLock.unlock()
    loadedPath = path
    let backend = Self.backendInfo(loaded)
    Self.logger.info(
      "load model=\(name, privacy: .public) backend=\(backend, privacy: .public) contextTokens=\(contextTokens, privacy: .public) threads=\(threads, privacy: .public) durationMs=\(durationMs, privacy: .public)"
    )
  }

  private func unload(reason: String) {
    guard let current = model else { return }
    let name = Self.fileName(loadedPath)
    cancelLock.lock()
    liveModel = nil
    cancelLock.unlock()
    vl_unload(current)
    model = nil
    loadedPath = nil
    Self.logger.info("unload model=\(name, privacy: .public) reason=\(reason, privacy: .public)")
  }

  private func perform(
    _ result: @escaping FlutterResult,
    failureCode: String,
    _ block: @escaping () throws -> Any?
  ) {
    queue.async {
      let outcome: Any?
      do {
        outcome = try block()
      } catch let error as LlmError {
        DispatchQueue.main.async { result(FlutterError(code: error.code, message: error.message, details: nil)) }
        return
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: failureCode, message: error.localizedDescription, details: nil))
        }
        return
      }
      DispatchQueue.main.async { result(outcome) }
    }
  }

  private static func withOptionalCString<T>(
    _ value: String?,
    _ body: (UnsafePointer<CChar>?) -> T
  ) -> T {
    guard let value = value else { return body(nil) }
    return value.withCString { body($0) }
  }

  private static func backendInfo(_ model: OpaquePointer) -> String {
    var buffer = [CChar](repeating: 0, count: 256)
    vl_backend_info(model, &buffer, buffer.count)
    return String(cString: buffer)
  }

  private static func fileName(_ path: String?) -> String {
    return URL(fileURLWithPath: path ?? "").lastPathComponent
  }
}
