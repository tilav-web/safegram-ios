import Foundation
import SwiftSignalKit
import Display
import TelegramPresentationData
import AccountContext
import PresentationDataUtils
import SafegramCore

// Safegram logic called from SharedAccountContext.swift (`openUserGeneratedUrl`). Moved out of the upstream file
// verbatim (see ios/SAFEGRAM_HOOKS.md).

/// Anti-phishing for a user-generated URL: a dangerous URL shows an alert instead of opening; a shortener URL is
/// resolved first and opens through `openUrl` (the resolved URL) unless that is dangerous. nil: open `url` as usual.
func safegramInterceptUserGeneratedUrl(context: AccountContext, presentationData: PresentationData, url: String, present: @escaping (ViewController) -> Void, openUrl: @escaping (String) -> Disposable) -> Disposable? {
    let lang = presentationData.strings.baseLanguageCode
    let verdict = SafegramLinkSecurity.shared.inspectUrl(url, lang: lang)
    if verdict.isDangerous {
        let alert = textAlertController(
            context: context,
            title: SafegramConfig.tr(uz: "🛡️ Safegram Fishing Qalqoni", ru: "🛡️ Анти-фишинг Safegram", en: "🛡️ Safegram Anti-Phishing Shield", lang: lang),
            text: verdict.localizedAlert,
            actions: [
                TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_Cancel, action: {})
            ]
        )
        present(alert)
        return EmptyDisposable
    }
    if SafegramLinkSecurity.shared.isShortenerUrl(url) {
        let metaDisposable = MetaDisposable()
        SafegramLinkSecurity.shared.resolveRedirects(urlString: url, maxHops: 4) { resolvedUrlString in
            DispatchQueue.main.async {
                let finalVerdict = SafegramLinkSecurity.shared.inspectUrl(resolvedUrlString, lang: lang)
                if finalVerdict.isDangerous {
                    let alert = textAlertController(
                        context: context,
                        title: SafegramConfig.tr(uz: "🛡️ Safegram Fishing Qalqoni", ru: "🛡️ Анти-фишинг Safegram", en: "🛡️ Safegram Anti-Phishing Shield", lang: lang),
                        text: "\(finalVerdict.localizedAlert)\n\n→ \(resolvedUrlString)",
                        actions: [
                            TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_Cancel, action: {})
                        ]
                    )
                    present(alert)
                } else {
                    let d = openUrl(resolvedUrlString)
                    metaDisposable.set(d)
                }
            }
        }
        return metaDisposable
    }
    return nil
}
