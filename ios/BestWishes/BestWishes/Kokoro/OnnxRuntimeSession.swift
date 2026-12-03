import Foundation

/// A minimal CPU-only ONNX Runtime session over the C API: three named inputs, one float output.
/// Core ML is deliberately not used: building its plan costs seconds on first load.
nonisolated final class OnnxRuntimeSession: @unchecked Sendable {
    struct OrtFailure: Error, CustomStringConvertible {
        let description: String
    }

    private let api: OrtApi
    private var env: OpaquePointer?
    private var options: OpaquePointer?
    private var session: OpaquePointer?
    private var memoryInfo: OpaquePointer?

    init(modelPath: String, intraOpThreads: Int32 = 3) throws {
        guard let base = OrtGetApiBase(), let raw = base.pointee.GetApi(UInt32(ORT_API_VERSION)) else {
            throw OrtFailure(description: "ONNX Runtime API unavailable")
        }
        api = raw.pointee
        do {
            try check(api.CreateEnv(ORT_LOGGING_LEVEL_ERROR, "hopesvoice", &env))
            try check(api.CreateSessionOptions(&options))
            try check(api.SetIntraOpNumThreads(options, intraOpThreads))
            try check(api.SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL))
            // Spinning workers burn CPU while idle, which hurts battery and iOS's background CPU limit.
            try check(api.AddSessionConfigEntry(options, "session.intra_op.allow_spinning", "0"))
            try check(api.CreateSession(env, modelPath, options, &session))
            try check(api.CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memoryInfo))
        } catch {
            release()
            throw error
        }
    }

    deinit { release() }

    private func release() {
        if let memoryInfo { api.ReleaseMemoryInfo(memoryInfo) }
        if let session { api.ReleaseSession(session) }
        if let options { api.ReleaseSessionOptions(options) }
        if let env { api.ReleaseEnv(env) }
        memoryInfo = nil; session = nil; options = nil; env = nil
    }

    private func check(_ status: OpaquePointer?) throws {
        guard let status else { return }
        let message = api.GetErrorMessage(status).map { String(cString: $0) } ?? "unknown error"
        api.ReleaseStatus(status)
        throw OrtFailure(description: message)
    }

    /// Runs the Kokoro graph: tokens (int64 [1,n]), style (float [1,256]), speed (float [1]) -> audio.
    func runKokoro(tokens: [Int64], style: [Float], speed: Float) throws -> [Float] {
        var tokens = tokens
        var style = style
        var speed = speed
        var tokenShape: [Int64] = [1, Int64(tokens.count)]
        var styleShape: [Int64] = [1, Int64(style.count)]
        var speedShape: [Int64] = [1]
        var inputs: [OpaquePointer?] = [nil, nil, nil]
        defer { for value in inputs { if let value { api.ReleaseValue(value) } } }

        try tokens.withUnsafeMutableBytes { raw in
            try check(api.CreateTensorWithDataAsOrtValue(
                memoryInfo, raw.baseAddress, raw.count, &tokenShape, tokenShape.count,
                ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &inputs[0]))
        }
        try style.withUnsafeMutableBytes { raw in
            try check(api.CreateTensorWithDataAsOrtValue(
                memoryInfo, raw.baseAddress, raw.count, &styleShape, styleShape.count,
                ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &inputs[1]))
        }
        try withUnsafeMutableBytes(of: &speed) { raw in
            try check(api.CreateTensorWithDataAsOrtValue(
                memoryInfo, raw.baseAddress, raw.count, &speedShape, speedShape.count,
                ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &inputs[2]))
        }

        let inputNames: [UnsafePointer<CChar>?] = [UnsafePointer(strdup("tokens")), UnsafePointer(strdup("style")), UnsafePointer(strdup("speed"))]
        let outputNames: [UnsafePointer<CChar>?] = [UnsafePointer(strdup("audio"))]
        defer {
            for name in inputNames + outputNames { free(UnsafeMutablePointer(mutating: name)) }
        }
        var output: OpaquePointer?
        let constInputs: [OpaquePointer?] = inputs
        try check(api.Run(session, nil, inputNames, constInputs, 3, outputNames, 1, &output))
        defer { if let output { api.ReleaseValue(output) } }

        var dataPointer: UnsafeMutableRawPointer?
        try check(api.GetTensorMutableData(output, &dataPointer))
        var info: OpaquePointer?
        try check(api.GetTensorTypeAndShape(output, &info))
        defer { if let info { api.ReleaseTensorTypeAndShapeInfo(info) } }
        var count = 0
        try check(api.GetTensorShapeElementCount(info, &count))
        guard let dataPointer, count > 0 else { throw OrtFailure(description: "empty audio output") }
        let floats = dataPointer.bindMemory(to: Float.self, capacity: count)
        return Array(UnsafeBufferPointer(start: floats, count: count))
    }
}
