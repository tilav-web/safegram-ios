import Foundation
import Postbox
import SwiftSignalKit
import SafegramCore

// Safegram's free chat translation (no Premium): the messages of a translated chat go through `SafegramTranslator`
// (SafegramCore), and the results are stored as `TranslationMessageAttribute`s exactly as
// `_internal_translateMessagesByPeerId` (Translate.swift) stores Telegram's, so the chat renders them unchanged.
// Called from TranslateUI's `translateMessageIds` for non-Premium accounts (see ios/SAFEGRAM_HOOKS.md).

public extension TelegramEngine.Messages {
    /// Translates the messages' texts, polls and voice transcriptions into `toLang`; `fromLang` is the source language
    /// of the on-device translation service (`engineExperimentalInternalTranslationService`, iOS 18+).
    /// - When `localInstalled` gives true (the pair's models are already on the device), the on-device service is
    ///   used first: no network. If it fails, the online path below is taken (unless `onDeviceOnly`).
    /// - Otherwise `SafegramTranslator` (it detects each request's source language; a chat can mix languages). When it
    ///   is rate limited or offline, the on-device service is tried if `localFallbackAvailable` gives true for the
    ///   pair; otherwise fails (`.limitExceeded` for a rate limit).
    /// - With `onDeviceOnly`, `SafegramTranslator` is never called: the on-device service if `localFallbackAvailable`
    ///   gives true, else `.invalidLanguage`.
    /// Rich messages (`RichTextMessageAttribute`) are left untranslated.
    func safegramTranslateMessages(messageIds: [EngineMessage.Id], fromLang: String?, toLang: String, localInstalled: Signal<Bool, NoError>, localFallbackAvailable: Signal<Bool, NoError>, onDeviceOnly: Bool) -> Signal<Never, TranslationError> {
        return _internal_safegramTranslateMessages(account: self.account, messageIds: messageIds, fromLang: fromLang, toLang: toLang, localInstalled: localInstalled, localFallbackAvailable: localFallbackAvailable, onDeviceOnly: onDeviceOnly)
    }
}

private struct SafegramMessageTranslationJob {
    enum Kind {
        case text
        case audioTranscription
        case poll(TelegramMediaPoll, hasSolution: Bool)
    }

    let messageId: MessageId
    let kind: Kind
    /// The job's texts in the flat list sent to the translator.
    let range: Range<Int>
}

private func _internal_safegramTranslateMessages(account: Account, messageIds: [EngineMessage.Id], fromLang: String?, toLang: String, localInstalled: Signal<Bool, NoError>, localFallbackAvailable: Signal<Bool, NoError>, onDeviceOnly: Bool) -> Signal<Never, TranslationError> {
    return account.postbox.transaction { transaction -> ([SafegramMessageTranslationJob], [String]) in
        var jobs: [SafegramMessageTranslationJob] = []
        var texts: [String] = []
        for messageId in messageIds {
            guard let message = transaction.getMessage(messageId) else {
                continue
            }
            if message.attributes.contains(where: { $0 is RichTextMessageAttribute }) {
                continue
            }
            if let poll = message.media.first(where: { $0 is TelegramMediaPoll }) as? TelegramMediaPoll {
                let start = texts.count
                texts.append(poll.text)
                for option in poll.options {
                    texts.append(option.text)
                }
                var hasSolution = false
                if let solution = poll.results.solution {
                    texts.append(solution.text)
                    hasSolution = true
                }
                jobs.append(SafegramMessageTranslationJob(messageId: messageId, kind: .poll(poll, hasSolution: hasSolution), range: start ..< texts.count))
            } else if !message.text.isEmpty {
                jobs.append(SafegramMessageTranslationJob(messageId: messageId, kind: .text, range: texts.count ..< texts.count + 1))
                texts.append(message.text)
            } else if let audioTranscription = message.attributes.first(where: { $0 is AudioTranscriptionMessageAttribute }) as? AudioTranscriptionMessageAttribute, !audioTranscription.text.isEmpty && !audioTranscription.isPending {
                jobs.append(SafegramMessageTranslationJob(messageId: messageId, kind: .audioTranscription, range: texts.count ..< texts.count + 1))
                texts.append(audioTranscription.text)
            }
        }
        return (jobs, texts)
    }
    |> castError(TranslationError.self)
    |> mapToSignal { jobs, texts -> Signal<Never, TranslationError> in
        if jobs.isEmpty {
            return .complete()
        }
        return safegramTranslateTexts(texts, fromLang: fromLang, toLang: toLang, localInstalled: localInstalled, localFallbackAvailable: localFallbackAvailable, onDeviceOnly: onDeviceOnly)
        |> mapToSignal { translated -> Signal<Never, TranslationError> in
            return account.postbox.transaction { transaction -> Void in
                safegramStoreTranslations(transaction: transaction, jobs: jobs, translated: translated, toLang: toLang)
            }
            |> castError(TranslationError.self)
            |> ignoreValues
        }
    }
}

private func safegramTranslateTexts(_ texts: [String], fromLang: String?, toLang: String, localInstalled: Signal<Bool, NoError>, localFallbackAvailable: Signal<Bool, NoError>, onDeviceOnly: Bool) -> Signal<[String], TranslationError> {
    if onDeviceOnly {
        return safegramLocalTranslateTexts(texts, fromLang: fromLang, toLang: toLang, localFallbackAvailable: localFallbackAvailable, failure: .invalidLanguage)
    }
    let online = safegramRemoteTranslateTexts(texts, fromLang: fromLang, toLang: toLang, localFallbackAvailable: localFallbackAvailable)
    guard engineExperimentalInternalTranslationService != nil, let fromLang = fromLang, !fromLang.isEmpty else {
        return online
    }
    return localInstalled
    |> take(1)
    |> castError(TranslationError.self)
    |> mapToSignal { isInstalled -> Signal<[String], TranslationError> in
        if !isInstalled {
            return online
        }
        return safegramLocalTranslateTexts(texts, fromLang: fromLang, toLang: toLang, localFallbackAvailable: .single(true), failure: .generic)
        |> `catch` { _ -> Signal<[String], TranslationError> in
            return online
        }
    }
}

/// `SafegramTranslator`, with the on-device service as the fallback when it is rate limited or offline.
private func safegramRemoteTranslateTexts(_ texts: [String], fromLang: String?, toLang: String, localFallbackAvailable: Signal<Bool, NoError>) -> Signal<[String], TranslationError> {
    let remote = Signal<[String], SafegramTranslatorError> { subscriber in
        SafegramTranslator.shared.translateBatch(texts, from: nil, to: toLang, completion: { result in
            switch result {
            case let .success(translated):
                subscriber.putNext(translated)
                subscriber.putCompletion()
            case let .failure(error):
                subscriber.putError(error)
            }
        })
        return EmptyDisposable
    }
    return remote
    |> `catch` { error -> Signal<[String], TranslationError> in
        switch error {
        case .rateLimited:
            return safegramLocalTranslateTexts(texts, fromLang: fromLang, toLang: toLang, localFallbackAvailable: localFallbackAvailable, failure: .limitExceeded)
        case .network:
            return safegramLocalTranslateTexts(texts, fromLang: fromLang, toLang: toLang, localFallbackAvailable: localFallbackAvailable, failure: .generic)
        case .unsupported:
            return .fail(.invalidLanguage)
        case .invalidResponse:
            return .fail(.generic)
        }
    }
}

/// The on-device translation service upstream uses for `enableLocalIfPossible`, when it exists (iOS 18+), the source
/// language is known and the pair is available; else `failure`.
private func safegramLocalTranslateTexts(_ texts: [String], fromLang: String?, toLang: String, localFallbackAvailable: Signal<Bool, NoError>, failure: TranslationError) -> Signal<[String], TranslationError> {
    guard let service = engineExperimentalInternalTranslationService, let fromLang = fromLang, !fromLang.isEmpty else {
        return .fail(failure)
    }
    return localFallbackAvailable
    |> take(1)
    |> castError(TranslationError.self)
    |> mapToSignal { isAvailable -> Signal<[String], TranslationError> in
        if !isAvailable {
            return .fail(failure)
        }
        var mappedTexts: [AnyHashable: String] = [:]
        for (index, text) in texts.enumerated() where !text.isEmpty {
            mappedTexts[AnyHashable(index)] = text
        }
        return service.translate(texts: mappedTexts, fromLang: fromLang, toLang: toLang)
        |> castError(TranslationError.self)
        |> mapToSignal { result -> Signal<[String], TranslationError> in
            guard let result = result else {
                return .fail(failure)
            }
            var translated: [String] = []
            for (index, text) in texts.enumerated() {
                translated.append(result[AnyHashable(index)] ?? text)
            }
            return .single(translated)
        }
    }
}

private func safegramStoreTranslations(transaction: Transaction, jobs: [SafegramMessageTranslationJob], translated: [String], toLang: String) {
    for job in jobs {
        guard job.range.upperBound <= translated.count else {
            continue
        }
        let results = Array(translated[job.range])
        let updatedAttribute: TranslationMessageAttribute
        switch job.kind {
        case .text, .audioTranscription:
            updatedAttribute = TranslationMessageAttribute(text: results[0], entities: [], toLang: toLang)
        case let .poll(poll, hasSolution):
            var options: [TranslationMessageAttribute.Additional] = []
            for (i, option) in poll.options.enumerated() {
                let text = i + 1 < results.count ? results[i + 1] : ""
                if text.isEmpty {
                    options.append(TranslationMessageAttribute.Additional(text: option.text, entities: option.entities))
                } else {
                    options.append(TranslationMessageAttribute.Additional(text: text, entities: []))
                }
            }
            var solution: TranslationMessageAttribute.Additional?
            if hasSolution, let solutionText = results.last, !solutionText.isEmpty {
                solution = TranslationMessageAttribute.Additional(text: solutionText, entities: [])
            }
            let title: (String, [MessageTextEntity]) = results[0].isEmpty ? (poll.text, poll.textEntities) : (results[0], [])
            updatedAttribute = TranslationMessageAttribute(text: title.0, entities: title.1, additional: options, pollSolution: solution, toLang: toLang)
        }
        transaction.updateMessage(job.messageId, update: { currentMessage in
            let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
            var attributes = currentMessage.attributes.filter { !($0 is TranslationMessageAttribute) }
            attributes.append(updatedAttribute)
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
        })
    }
}
