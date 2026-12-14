import Foundation

final class SubscriptionClient: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let allowHTTP: Bool
    private var data = Data()
    private var continuation: CheckedContinuation<Data, Error>?
    private var failure: Error?
    private var redirects = 0
    private let limit = 2_097_152
    init(allowHTTP: Bool) { self.allowHTTP = allowHTTP }
    static func fetch(_ url: URL, allowHTTP: Bool, ownProxy: Bool, configuration supplied: URLSessionConfiguration? = nil) async throws -> Data {
        let delegate = SubscriptionClient(allowHTTP: allowHTTP)
        let configuration = supplied ?? URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        if ownProxy { configuration.connectionProxyDictionary = ["SOCKSEnable": 1, "SOCKSProxy": "127.0.0.1", "SOCKSPort": 10808] }
        let queue = OperationQueue(); queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: queue)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("Jet/0.3 (Xray; v2ray)", forHTTPHeaderField: "User-Agent")
        request.setValue("text/plain, application/json, application/octet-stream;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")
        return try await withCheckedThrowingContinuation { continuation in
            delegate.continuation = continuation
            session.dataTask(with: request).resume()
        }
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            failure = ProxyError.invalid(L("پاسخ سرور اشتراک معتبر نیست.", "Invalid subscription response.")); completionHandler(.cancel); return
        }
        guard (200..<300).contains(http.statusCode) else {
            failure = ProxyError.invalid(L("سرور اشتراک خطای HTTP \(http.statusCode) داد. دسترسی لینک یا زمان اعتبار اشتراک را بررسی کنید.", "Subscription server returned HTTP \(http.statusCode). Check access and subscription expiry.")); completionHandler(.cancel); return
        }
        guard response.expectedContentLength <= limit else {
            failure = ProxyError.invalid(L("اشتراک بیش از ۲ مگابایت است.", "Subscription exceeds 2 MB.")); completionHandler(.cancel); return
        }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive bytes: Data) {
        guard data.count + bytes.count <= limit else {
            failure = ProxyError.invalid(L("اشتراک بیش از ۲ مگابایت است.", "Subscription exceeds 2 MB.")); dataTask.cancel(); return
        }
        data.append(bytes)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let continuation else { return }
        self.continuation = nil
        if let failure { continuation.resume(throwing: failure) }
        else if let error {
            let code = (error as NSError).code
            continuation.resume(throwing: ProxyError.invalid(L("دریافت اشتراک ناموفق بود (شبکه \(code)). دسترسی اینترنت، نام دامنه و گواهی سرور را بررسی کنید.", "Subscription fetch failed (network \(code)). Check connectivity, domain and certificate.")))
        } else { continuation.resume(returning: data) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        redirects += 1
        guard redirects <= 5, request.url?.user == nil, request.url?.password == nil,
              let scheme = request.url?.scheme?.lowercased(), scheme == "https" || (allowHTTP && scheme == "http") else {
            failure = ProxyError.invalid(L("سرور به HTTP بدون رمزگذاری هدایت کرد؛ این اشتراک با تنظیم فعلی مجاز نیست.", "Subscription redirected to unencrypted HTTP, which is not allowed."))
            completionHandler(nil); task.cancel(); return
        }
        completionHandler(request)
    }
}
