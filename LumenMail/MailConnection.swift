//
//  MailConnection.swift
//  LumenMail
//
//  Small blocking TLS socket used by the IMAP and SMTP clients. CFStream
//  supports both implicit TLS (IMAP 993) and STARTTLS (SMTP 587) on iPhone.
//

import Foundation

enum MailServiceError: LocalizedError {
    case message(String)
    case offline(String)
    case auth(String)
    case server(String)
    case timeout

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .offline(let text): return text
        case .auth(let text): return text
        case .server(let text): return text
        case .timeout: return "The mail server took too long to answer."
        }
    }

    var isOffline: Bool {
        switch self {
        case .offline: return true
        case .timeout: return true
        default: return false
        }
    }

    var isAuth: Bool {
        if case .auth = self { return true }
        return false
    }
}

final class MailConnection {
    private var input: InputStream?
    private var output: OutputStream?
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var timedOut = false
    private var closed = false
    private let timeout: TimeInterval

    init(timeout: TimeInterval = 25) {
        self.timeout = timeout
    }

    deinit {
        close()
    }

    func open(host: String, port: Int, security: MailSecurity) throws {
        guard !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, port > 0, port <= 65535 else {
            throw MailServiceError.message("Check the server address and port.")
        }
        var readStream: InputStream?
        var writeStream: OutputStream?
        Stream.getStreamsToHost(
            withName: host,
            port: port,
            inputStream: &readStream,
            outputStream: &writeStream
        )
        guard let readStream, let writeStream else {
            throw MailServiceError.message("Could not open a connection to \(host).")
        }
        input = readStream
        output = writeStream

        if security == .tls {
            applyTLS(host: host)
        }

        readStream.open()
        writeStream.open()
    }

    func startTLS(host: String) throws {
        applyTLS(host: host)
    }

    private func applyTLS(host: String) {
        let settings: [String: Any] = [
            kCFStreamSSLPeerName as String: host,
            kCFStreamSSLValidatesCertificateChain as String: true
        ]
        let key = Stream.PropertyKey(kCFStreamPropertySSLSettings as String)
        input?.setProperty(settings, forKey: key)
        output?.setProperty(settings, forKey: key)
    }

    func write(_ text: String) throws {
        try write(Data(text.utf8))
    }

    func write(_ data: Data) throws {
        guard let output else { throw MailServiceError.offline("Not connected.") }
        var offset = 0
        while offset < data.count {
            armTimeout()
            let chunkSize = min(data.count - offset, 16384)
            let chunk = data.subdata(in: offset..<(offset + chunkSize))
            let written = chunk.withUnsafeBytes { raw -> Int in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return -1 }
                return output.write(base, maxLength: chunkSize)
            }
            if written <= 0 {
                throw streamFailure(output.streamError, fallback: "The mail server closed the connection.")
            }
            offset += written
        }
    }

    func readLine() throws -> String {
        guard let input else { throw MailServiceError.offline("Not connected.") }
        armTimeout()
        var bytes: [UInt8] = []
        var byte: UInt8 = 0
        while true {
            let count = input.read(&byte, maxLength: 1)
            if count < 0 {
                throw streamFailure(input.streamError, fallback: "The mail server closed the connection.")
            }
            if count == 0 {
                if bytes.isEmpty {
                    throw MailServiceError.offline("The mail server closed the connection.")
                }
                break
            }
            if byte == 10 { break }
            if byte != 13 { bytes.append(byte) }
            if bytes.count > 1_000_000 {
                throw MailServiceError.server("The mail server sent an unexpected answer.")
            }
        }
        if let text = String(bytes: bytes, encoding: .utf8) {
            return text
        }
        return String(bytes: bytes, encoding: .isoLatin1) ?? ""
    }

    func readExactly(_ count: Int) throws -> Data {
        guard let input else { throw MailServiceError.offline("Not connected.") }
        guard count > 0 else { return Data() }
        var result = Data()
        result.reserveCapacity(count)
        var buffer = [UInt8](repeating: 0, count: min(count, 16_384))
        while result.count < count {
            armTimeout()
            let remaining = count - result.count
            let want = min(remaining, buffer.count)
            let got = input.read(&buffer, maxLength: want)
            if got < 0 {
                throw streamFailure(input.streamError, fallback: "The mail server closed the connection.")
            }
            if got == 0 {
                throw MailServiceError.offline("The mail server closed the connection.")
            }
            result.append(buffer, count: got)
        }
        return result
    }

    func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        timer?.cancel()
        timer = nil
        let currentInput = input
        let currentOutput = output
        input = nil
        output = nil
        lock.unlock()
        currentInput?.close()
        currentOutput?.close()
    }

    private func armTimeout() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        if timer == nil {
            let source = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            source.setEventHandler { [weak self] in
                guard let self else { return }
                self.lock.lock()
                self.timedOut = true
                let currentInput = self.input
                let currentOutput = self.output
                self.lock.unlock()
                currentInput?.close()
                currentOutput?.close()
            }
            timer = source
            source.resume()
        }
        timer?.schedule(deadline: .now() + timeout)
        lock.unlock()
    }

    private func streamFailure(_ error: Error?, fallback: String) -> MailServiceError {
        lock.lock()
        let didTimeout = timedOut
        let isClosed = closed
        lock.unlock()
        if didTimeout {
            return .timeout
        }
        if let error {
            return Self.friendly(error)
        }
        if isClosed {
            return .offline("The mail server closed the connection.")
        }
        return .offline(fallback)
    }

    static func friendly(_ error: Error) -> MailServiceError {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain || ns.domain == kCFErrorDomainCFNetwork as String {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet,
                 NSURLErrorTimedOut,
                 NSURLErrorCannotFindHost,
                 NSURLErrorCannotConnectToHost,
                 NSURLErrorNetworkConnectionLost,
                 NSURLErrorDNSLookupFailed,
                 NSURLErrorInternationalRoamingOff,
                 NSURLErrorDataNotAllowed:
                return .offline("Can't reach the mail server. Check your connection and try again.")
            default:
                return .offline("Couldn't connect to the mail server. Check the server settings and try again.")
            }
        }
        let lower = ns.localizedDescription.lowercased()
        if lower.contains("ssl") || lower.contains("certificate") || lower.contains("secure") || lower.contains("handshake") {
            return .message("Couldn't connect securely. Check the server address, port, and security.")
        }
        return .offline("Couldn't connect to the mail server. Check your connection and try again.")
    }
}
