import Foundation

#if canImport(UIKit)
import UIKit
import WebKit
#endif

/// The extracted article together with its rendered PDF.
struct WebArticlePDF {
    let title: String
    let data: Data
}

enum WebArticleConversionError: LocalizedError {
    case invalidURL
    case noHostWindow
    case timedOut
    case webProcessTerminated
    case emptyPDF
    case unsupportedPlatform

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Enter a valid http or https article URL."
        case .noHostWindow:
            return "The article could not be rendered because no window is available."
        case .timedOut:
            return "The article took too long to load."
        case .webProcessTerminated:
            return "The web content process stopped unexpectedly."
        case .emptyPDF:
            return "The article could not be converted to a PDF."
        case .unsupportedPlatform:
            return "Web-to-PDF conversion is only available on iOS."
        }
    }
}

#if canImport(UIKit)

/// Loads a web article offscreen, runs a reader-mode clean-up script, and
/// captures the result as PDF data with `WKWebView.createPDF`.
@MainActor
final class WebArticleToPDFConverter: NSObject {
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var timeoutTask: Task<Void, Never>?

    /// Loads `url`, strips navigation and ads, applies readable typography, and
    /// returns the rendered PDF.
    func convert(url: URL, hostWindow: UIWindow? = nil) async throws -> WebArticlePDF {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw WebArticleConversionError.invalidURL
        }

        let webView = makeWebView()
        defer {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.removeFromSuperview()
        }

        try attach(webView, to: hostWindow)
        try await load(url, in: webView)

        let title = try await applyReaderMode(in: webView)
        await waitForImages(in: webView)

        let data = try await createPDF(from: webView)
        guard !data.isEmpty else {
            throw WebArticleConversionError.emptyPDF
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return WebArticlePDF(
            title: trimmedTitle.isEmpty ? (url.host ?? "Web Article") : trimmedTitle,
            data: data
        )
    }

    // MARK: - Web view setup

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.isOpaque = true
        return webView
    }

    private func attach(_ webView: WKWebView, to providedWindow: UIWindow?) throws {
        var resolvedWindow = providedWindow
        #if !APP_EXTENSION
        if resolvedWindow == nil {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            resolvedWindow = activeScene?.windows.first(where: \.isKeyWindow) ?? activeScene?.windows.first
        }
        #endif
        guard let window = resolvedWindow else {
            throw WebArticleConversionError.noHostWindow
        }

        webView.frame = CGRect(
            x: 0,
            y: 0,
            width: max(min(window.bounds.width, 820), 680),
            height: max(window.bounds.height, 480)
        )
        webView.isUserInteractionEnabled = false
        window.insertSubview(webView, at: 0)
    }

    // MARK: - Loading

    private func load(_ url: URL, in webView: WKWebView) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loadContinuation = continuation
            startTimeout()
            webView.load(URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 30))
        }
    }

    private func startTimeout() {
        timeoutTask?.cancel()
        timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.finishLoading(.failure(WebArticleConversionError.timedOut))
        }
    }

    private func finishLoading(_ result: Result<Void, Error>) {
        guard let continuation = loadContinuation else { return }
        loadContinuation = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        continuation.resume(with: result)
    }

    // MARK: - Reader mode

    private func applyReaderMode(in webView: WKWebView) async throws -> String {
        let result = try await evaluateJavaScript(Self.readerModeScript, in: webView)
        return (result as? String) ?? ""
    }

    private func waitForImages(in webView: WKWebView) async {
        _ = try? await webView.callAsyncJavaScript(
            Self.waitForImagesScript,
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
    }

    private func evaluateJavaScript(_ script: String, in webView: WKWebView) async throws -> Any? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any?, Error>) in
            webView.evaluateJavaScript(script) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: result)
                }
            }
        }
    }

    // MARK: - PDF

    private func createPDF(from webView: WKWebView) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            webView.createPDF(configuration: WKPDFConfiguration()) { result in
                continuation.resume(with: result)
            }
        }
    }

    // MARK: - Scripts

    /// Clones the main article, removes page chrome and ads, and replaces the
    /// document with clean reader typography. Returns the article title.
    private static let readerModeScript = #"""
    (function () {
      const REMOVE_SELECTORS = [
        'script', 'style', 'noscript', 'template', 'iframe', 'object', 'embed',
        'form', 'button', 'input', 'select', 'textarea', 'label',
        'nav', 'header', 'footer', 'aside',
        '[role="navigation"]', '[role="banner"]', '[role="contentinfo"]',
        '[role="complementary"]', '[role="search"]', '[role="dialog"]',
        '[aria-hidden="true"]', '[hidden]',
        '[class*="advert"]', '[id*="advert"]', '[class*="sponsor"]',
        '[class*="cookie"]', '[class*="consent"]', '[class*="newsletter"]',
        '[class*="subscribe"]', '[class*="social"]', '[class*="share"]',
        '[class*="popup"]', '[class*="modal"]', '[class*="paywall"]',
        '[class*="banner"]', '[class*="sidebar"]', '[class*="navigation"]'
      ];

      const CANDIDATE_SELECTORS = [
        'article', 'main', '[role="main"]',
        '.article-body', '.article__body', '.post-content', '.entry-content',
        '.story-body', '.content', '#content'
      ];

      function textLength(element) {
        if (!element) { return 0; }
        return (element.innerText || '').trim().length;
      }

      function bestCandidate() {
        let best = null;
        let bestScore = 0;
        for (const selector of CANDIDATE_SELECTORS) {
          document.querySelectorAll(selector).forEach((element) => {
            const score = textLength(element);
            if (score > bestScore) {
              best = element;
              bestScore = score;
            }
          });
        }
        if (best && bestScore > 300) { return best; }
        return document.body || document.documentElement;
      }

      const metaTitle = document.querySelector('meta[property="og:title"]');
      const firstHeading = document.querySelector('h1');
      const title = (
        (metaTitle && metaTitle.content) ||
        (firstHeading && firstHeading.innerText) ||
        document.title ||
        location.hostname
      ).trim();

      const article = bestCandidate().cloneNode(true);
      article.querySelectorAll(REMOVE_SELECTORS.join(',')).forEach((element) => element.remove());

      const duplicateHeading = article.querySelector('h1');
      if (duplicateHeading && duplicateHeading.innerText.trim() === title) {
        duplicateHeading.remove();
      }

      article.querySelectorAll('img').forEach((image) => {
        const lazySource =
          image.getAttribute('data-src') ||
          image.getAttribute('data-lazy-src') ||
          image.getAttribute('data-original');
        if (lazySource && !image.getAttribute('src')) {
          image.setAttribute('src', lazySource);
        }
        image.removeAttribute('srcset');
        image.removeAttribute('sizes');
        image.removeAttribute('loading');
      });

      article.querySelectorAll('a').forEach((link) => {
        link.removeAttribute('target');
        link.removeAttribute('rel');
      });

      article.querySelectorAll('div, section').forEach((element) => {
        const hasMedia = element.querySelector('img, video, svg, table, pre, iframe');
        if (!hasMedia && !(element.innerText || '').trim()) {
          element.remove();
        }
      });

      const styles = `
        :root { color-scheme: light; }
        * { box-sizing: border-box; }
        html { background: #ffffff; }
        body {
          margin: 0 auto;
          max-width: 760px;
          padding: 36px 44px 72px;
          color: #1d1d1f;
          background: #ffffff;
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", Arial, sans-serif;
          font-size: 18px;
          line-height: 1.65;
          -webkit-text-size-adjust: 100%;
          -webkit-font-smoothing: antialiased;
        }
        .reader-header h1 {
          margin: 0 0 10px;
          font-size: 2.05em;
          line-height: 1.18;
          letter-spacing: -0.02em;
        }
        .reader-meta {
          margin: 0 0 34px;
          padding-bottom: 18px;
          border-bottom: 1px solid #e5e5e7;
          color: #86868b;
          font-size: 0.82em;
          line-height: 1.4;
          overflow-wrap: anywhere;
        }
        article h1, article h2, article h3, article h4, article h5, article h6 {
          margin: 1.7em 0 0.55em;
          line-height: 1.25;
          letter-spacing: -0.01em;
        }
        article h1 { font-size: 1.75em; }
        article h2 { font-size: 1.45em; }
        article h3 { font-size: 1.2em; }
        article p { margin: 0 0 1.05em; }
        article img, article video, article svg { max-width: 100%; height: auto; }
        article figure { margin: 1.6em 0; }
        article figcaption { margin-top: 6px; color: #86868b; font-size: 0.82em; }
        article blockquote {
          margin: 1.6em 0;
          padding: 2px 0 2px 18px;
          border-left: 3px solid #d2d2d7;
          color: #515154;
        }
        article pre, article code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
        article code { font-size: 0.88em; }
        article pre {
          padding: 14px 16px;
          overflow-wrap: anywhere;
          white-space: pre-wrap;
          background: #f5f5f7;
          border-radius: 10px;
          font-size: 0.82em;
          line-height: 1.5;
        }
        article pre code { font-size: inherit; }
        article ul, article ol { margin: 0 0 1.05em; padding-left: 1.35em; }
        article li { margin: 0.28em 0; }
        article table { width: 100%; border-collapse: collapse; margin: 1.4em 0; font-size: 0.88em; }
        article th, article td {
          padding: 8px 10px;
          border-bottom: 1px solid #e5e5e7;
          text-align: left;
          vertical-align: top;
        }
        article a { color: #0a66c2; text-decoration: none; }
        article hr { margin: 2em 0; border: 0; border-top: 1px solid #e5e5e7; }
        img { break-inside: avoid; }
        h1, h2, h3, h4 { break-after: avoid; }
        p, li, blockquote { orphans: 3; widows: 3; }
      `;

      const head = document.head || document.createElement('head');
      head.innerHTML = '';
      const style = document.createElement('style');
      style.textContent = styles;
      head.appendChild(style);

      const body = document.body || document.createElement('body');
      body.innerHTML = '';

      const header = document.createElement('header');
      header.className = 'reader-header';

      const heading = document.createElement('h1');
      heading.textContent = title;

      const meta = document.createElement('p');
      meta.className = 'reader-meta';
      meta.textContent = location.href;

      header.appendChild(heading);
      header.appendChild(meta);

      body.appendChild(header);
      body.appendChild(article);

      window.scrollTo(0, 0);
      return title;
    })();
    """#

    /// Waits briefly for images to finish loading so they appear in the PDF.
    private static let waitForImagesScript = #"""
    const pending = Array.from(document.images).filter((image) => !image.complete);
    await Promise.race([
      Promise.all(pending.map((image) => new Promise((resolve) => {
        image.addEventListener('load', resolve, { once: true });
        image.addEventListener('error', resolve, { once: true });
      }))),
      new Promise((resolve) => setTimeout(resolve, 3000))
    ]);
    return true;
    """#
}

extension WebArticleToPDFConverter: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoading(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishLoading(.failure(error))
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        finishLoading(.failure(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finishLoading(.failure(WebArticleConversionError.webProcessTerminated))
    }
}

#else

/// Web-to-PDF capture is only available on iOS.
@MainActor
final class WebArticleToPDFConverter {
    func convert(url: URL) async throws -> WebArticlePDF {
        throw WebArticleConversionError.unsupportedPlatform
    }
}

#endif
