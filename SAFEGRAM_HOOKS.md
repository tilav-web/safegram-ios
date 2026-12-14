# Safegram hooks in upstream Telegram-iOS files

The checklist for every upstream rebase. Safegram's own code lives in three places that upstream never touches:

- `submodules/SafegramCore` (no UI; also a dep of TelegramCore and the notification extension),
- `submodules/SafegramUI` (screens),
- `submodules/TelegramCore/Sources/Safegram` (TelegramCore-internal Safegram code).

Everything below is a change **inside an upstream file** (or an upstream BUILD file). Line numbers are as of
2026-12-11 (working tree on `main`); they drift, so search for the quoted symbol. "Inline" is the number of lines of
Safegram logic that still sit in the upstream file. Files named `Safegram*.swift` inside upstream modules are
Safegram-owned too: they hold logic moved out of the upstream file next to them (see "Extractions" at the end) and
never conflict.

Regenerate the raw list with:

```sh
grep -rn -i safegram submodules Telegram --include=*.swift \
  | grep -v 'submodules/SafegramCore/\|submodules/SafegramUI/\|submodules/TelegramCore/Sources/Safegram/\|/Safegram[A-Za-z]*\.swift:'
git diff 59f015a28f -- . ':!submodules/SafegramCore' ':!submodules/SafegramUI' ':!submodules/TelegramCore/Sources/Safegram'
```

(`59f015a28f` is `main`'s root commit, the unmodified upstream snapshot; see "How to rebase onto upstream".)

## How to rebase onto upstream

- `master` tracks upstream (`upstream/master`, Telegram-iOS). Today it is at `4334a025cf` ("Merge branch 'master'
  into beta", 13.5).
- `main` is Safegram. **It has unrelated history**: its root commit `59f015a28f` ("chore: import Telegram-iOS 13.5
  (4334a025cf) upstream base") is a snapshot import, not a descendant of `master`. Its tree is byte-identical to
  `4334a025cf` (`git diff --quiet 59f015a28f 4334a025cf` succeeds), so a plain `git merge upstream/master` sees no
  merge base and conflicts in every file.

Recommended procedure:

1. `git fetch upstream && git checkout master && git merge --ff-only upstream/master`.
2. Tell git that `main`'s root is the upstream commit it was imported from, locally only:
   `git replace --graft 59f015a28f 4334a025cf`. (This writes `refs/replace/…`; it is not pushed unless you push
   `refs/replace/*`. After a later sync, graft nothing new: the merge commit below becomes the base.)
3. `git checkout -b sync/upstream-<version> main && git merge master`. Now a real three-way merge: only the files in
   the tables below can conflict.
4. Walk the tables below: for every row, check that the hook is still in place and still at the right spot (upstream
   moves code; a hook can merge cleanly into a function that no longer runs). Pay special attention to
   `State/Sync/StateReplay+Messages.swift` and the other `Sources/State/` hooks: run `Make.py test --suite sync`
   (root `CLAUDE.md`).
5. Re-check the "Toolchain workarounds" section: drop the ones upstream or a newer Xcode made unnecessary.
6. Check `submodules/Postbox/AllowedImporters.txt` / `AllowedPostboxAccess.txt` conflicts: upstream shrinks them
   every wave; a Safegram hook must never add an entry (keep hooks free of `import Postbox` and `.postbox`, or put
   them in TelegramCore, which the check exempts).
7. Full build with `--continueOnError`, then update the line numbers here.

Without the graft, the fallback is to replay upstream's diff: `git diff <old upstream> <new upstream> | git apply -3`
on a branch of `main` (both histories are in this repo, so the 3-way blobs exist).

## Build files and project-level changes

| File | What | Notes |
|---|---|---|
| `submodules/TelegramCore/BUILD:39` | dep `//submodules/SafegramCore` | TelegramCore → SafegramCore (SafegramCore must stay UIKit-free) |
| `submodules/ChatListUI/BUILD:20,157` | deps SafegramCore, SafegramUI (lib + tests) | |
| `submodules/TelegramUI/BUILD:220` | deps SafegramCore, SafegramUI | |
| `submodules/TextFormat/BUILD:17` | dep SafegramCore | |
| `submodules/GalleryUI/BUILD:81-82` | deps SafegramCore, SafegramUI | image entities + translate in the photo gallery (SafegramUI does not depend on GalleryUI, checked 2026-12-11) |
| `submodules/TelegramUI/Components/ChatMediaEditorScreen/BUILD` (end of `deps`) | deps SafegramCore, SafegramUI | Smart Blur in the chat media editor (ChatMediaEditorScreen already reached SafegramUI through GalleryUI; no cycle, checked 2026-12-11) |
| `submodules/WebUI/BUILD:19` | dep SafegramCore | |
| `submodules/TranslateUI/BUILD:45` | dep SafegramCore | free translation (`SafegramTranslator`) |
| `submodules/TelegramUI/Components/Chat/ChatMessageInteractiveFileNode/BUILD:17` | dep SafegramCore | |
| `submodules/TelegramUI/Components/Chat/ChatMessageDateAndStatusNode/BUILD:31` | dep SafegramCore | Anti-Delete marker |
| `submodules/TelegramUI/Components/ChatTitleView/BUILD:39` | dep SafegramCore | Ghost Mode title indicator |
| `submodules/TelegramUI/Components/ChatList/ChatListV2Screen/BUILD:20` | deps SafegramCore, SafegramUI | |
| `submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/BUILD:14` | deps AlertUI, SafegramCore, SafegramUI | |
| `submodules/TelegramUI/Components/Stories/StoryContainerScreen/BUILD` (end of the library's `deps`) | dep SafegramUI | the 888000 story ring opens Safegram's viewer (`OpenStories.swift`). No cycle: SafegramUI's deps (SafegramCore, TelegramCore, AccountContext, Display, ASDK, TelegramPresentationData, PresentationDataUtils, ItemListUI, UndoUI, SwiftSignalKit, TelegramAudio, AppBundle, ItemListPeerItem, TelegramStringFormatting) are all deps of StoryContainerScreen already or below it, checked 2026-12-12 |
| `submodules/TelegramUI/Components/ChatList/ChatListFilterTabContainerNode/BUILD:13` | deps SwiftSignalKit, AppBundle | for icon tabs |
| `submodules/TelegramUI/Components/HorizontalTabsComponent/BUILD:15` | dep AppBundle | for `.icon` tabs |
| `submodules/TelegramUI/Components/ShareScreen/BUILD:15` | `features = ["-swift.opt_uses_osize"]` | toolchain workaround, below |
| `submodules/TelegramCallsUI/BUILD:55` | `linkopts = []` (no weak ScreenCaptureKit) | Xcode 26.3 / iPhoneOS 26.2 SDK has no ScreenCaptureKit |
| `Telegram/NotificationService/BUILD:14,47` | dep SafegramCore (lib + tests) | |
| `Telegram/BUILD` | display names "Safegram", URL scheme `safegram`, `.Intents` bundle id suffix, bank `LSApplicationQueriesSchemes`, usage strings, theme UTI | branding; re-apply by hand on conflicts |
| `Telegram/Telegram-iOS/Info*.plist`, `*.lproj/InfoPlist.strings`, `en.lproj/Localizable.strings`, app icons, `Telegram.icon/`, intro PNGs, `Config-*.xcconfig` | branding | |
| `build-system/Make/Make.py`, `BuildConfiguration.py`, `PrepareSafegramFakeCodesigning.py`, `build-system/safegram-configuration.json` | `--disableExtensions`, `--disableProvisioningProfiles`, `--appStoreSafe` (`-DSAFEGRAM_APPSTORE_SAFE`), `.Intents` profile, CI codesigning | |
| `.bazelrc` | `--macos_minimum_os=15.0` for host tools | Xcode 26.3 on macos-15 runners |
| `.github/workflows/*` | Safegram CI (upstream's `build.yml` deleted) | |
| `submodules/TelegramUI/Images.xcassets/Safegram/`, `Item List/Icons/Safegram.imageset` | assets | new files, no conflicts |
| `submodules/RMIntro/Sources/core/animations.c`, `objects.c`, `platform/ios/RMIntroViewController.m` | intro colours (emerald), uz/ru intro texts | branding |
| `third-party/webrtc/absl/absl/base/nullability.h:226,312` | `#if 0` around `nullability_on_classes` | Xcode 26.3 compile fix, below |

## TelegramCore (privacy, shields, push)

TelegramCore files are exempt from the Postbox import check. Never add UIKit/Display here.

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `PendingMessages/EnqueueMessage.swift:776-886` | `enqueueMessages` filters outgoing messages: blocks 777000 OTP leaks (text, screenshots), hazardous files to others, forwards of 777000; posts `.safegramThreatAlertTriggered` | `SafegramLinkSecurity.shouldBlockOutgoingTextForOtpLeak`, `SafegramFileShield.inspectFile/sha256Hex`, `SafegramPhotoShield.containsActiveOtpSync`, `SafegramConfig.tr` | **~110** (not extracted: OTP code, see "Skipped") |
| `PendingMessages/EnqueueMessage.swift:902` | Hide Read + mark-read on reply (always on since 2026-12-12, not a setting: Telegram rules): forces one read of the chat | `SafegramConfig.isHideRead/isAutoMarkReadOnReplyEnabled/markPeerForceReadOnce` | 6 |
| `PendingMessages/PendingMessageUploadedContent.swift:818-865` | `safegramCheckOutgoingImageResourceForOtp`: OCR of an outgoing photo for a live OTP; deletes the message and fails the upload | `SafegramPhotoShield.containsActiveOtpSync`, `.safegramThreatAlertTriggered` | **~48** (not extracted: OTP code) |
| `PendingMessages/PendingMessageUploadedContent.swift:219,221,264,276,346` | `accountPeerId:` threaded into `uploadedMediaImageContent` / `uploadedMediaFileContent` | — | signature change |
| `PendingMessages/PendingMessageUploadedContent.swift:896,1007,1333-1345` | image upload paths go through the OTP check; `uploadedMediaFileContent` split into a check + `uploadedMediaFileContentImpl` | as above | ~25 |
| `State/ManagedAutoremoveMessageOperations.swift:83` | Save View-Once: skip autoremove of view-once media only | `SafegramConfig.isSaveViewOnceEnabled` | 3 |
| `State/ManagedLocalInputActivities.swift:179` | Hide Typing: send no typing | `SafegramConfig.isHideTyping` | 3 |
| `State/ManagedAccountPresence.swift:26` (`AccountPresenceManagerImpl.init`) | Ghost Mode Hide Online: the account reports itself offline while it is on (`account.updateStatus(offline: true)`, no online keepalive) | `safegramFilteredOnlinePresence` (Sources/Safegram/SafegramCoreOperationHooks.swift) → `SafegramConfig.isHideOnline` | 1 |
| `State/ManagedSynchronizeConsumeMessageContentsOperations.swift:134` | Hide Voice Read / Save View-Once: which consumed ids are reported | `safegramConsumeMessageIdsToSynchronize` (Sources/Safegram/SafegramCoreOperationHooks.swift) | 3 (extracted) |
| `State/ManagedSynchronizeViewStoriesOperations.swift:137` | Hide Stories: no seen-stories push | `SafegramConfig.isHideStories` | 3 |
| `State/Sync/StateReplay+Messages.swift:132-143` | `applyAddMessages`: 777000 OTP capture (inline) + incoming threat shield (local sanitize, alert; no report, no server delete) | `SafegramLinkSecurity.inspectIncomingServiceMessage`; `ReplayContext.safegramApplyIncomingThreatShield` (Sources/Safegram/SafegramStateReplayHooks.swift) | 12 (threat part extracted) |
| `State/Sync/StateReplay+Messages.swift:342-346` | `applyDeleteMessagesWithGlobalIds`: Anti-Delete | `ReplayContext.safegramApplyAntiDeleteMessagesWithGlobalIds` | 5 (extracted) |
| `State/Sync/StateReplay+Messages.swift:363-366` | `applyDeleteMessages`: Anti-Delete | `ReplayContext.safegramApplyAntiDeleteMessages` | 4 (extracted) |
| `State/Sync/StateReplay+Messages.swift:387-392` | `applyEditMessage`: Save View-Once keeps secret media from expiring | `SafegramConfig.isSaveViewOnceEnabled` | 6 |
| `State/Sync/StateReplay+Messages.swift:395-403` | `applyEditMessage`: Edit History records the old text (keyed by account: `accountId: accountPeerId.toInt64()`, added 2026-12-11) | `SafegramHistoryManager.recordOriginalBeforeEdit` | 9 |
| `TelegramEngine/AccountData/RegisterNotificationToken.swift:27,57-69` | APNs token: WebPush (type 10) → APNs bridge, SimplePush (type 4) fallback, unregister both; the registration request became a `primaryRegister` closure | `safegramUnregisterWebPushTokens`, `safegramRegisterApsTokenViaWebPushBridge` (SafegramCoreOperationHooks.swift) → `SafegramSyncService.registerWebPushBridge/cachedWebPushSubscriptionJson` | ~20 (extracted) |
| `TelegramEngine/Messages/ApplyMaxReadIndexInteractively.swift:49` | Hide Read: no read push unless forced once | `SafegramConfig.isHideRead/consumeForceReadPeer` | 3 |
| `TelegramEngine/Messages/DeleteMessagesInteractively.swift:42` | Anti-Delete: marks user's own deletions (keyed by account; remembered 10 min, across restarts) | `SafegramHistoryManager.markUserDeleted` | 3 |
| `State/StoredMessageConfirmation.swift` (first line of `deleteStoredMessagesAsReceivedDeletion`) | Anti-Delete for a history fill's confirmation, the reset ghost tail and the live-location refetch: kept messages are not deleted | `safegramAntiDeleteFilterReceivedDeletion` (SafegramStateReplayHooks.swift) | 1 |
| `State/Holes.swift:805` (`historyFillStore`, `reopenedIds`) | Anti-Delete: no hole reopened over a kept message (it would be fetched again forever) | `safegramIdsWithoutPreservedMessages` | 1 |
| `State/HistoryViewStateValidation.swift:1048,1252,1707` | Anti-Delete for channel validation (old path, reply threads, Lean core path); a kept channel message is stamped with the current pts | `safegramAntiDeleteFilterReceivedDeletion` | 1 each |
| `TelegramEngine/Messages/InstallInteractiveReadMessagesAction.swift:9-17` | 777000 OTP capture on store | `SafegramLinkSecurity.inspectIncomingServiceMessage` | 9 (OTP; left) |
| `TelegramEngine/Messages/InstallInteractiveReadMessagesAction.swift:153,157` | Hide Read | `SafegramConfig.isHideRead` | 2 |
| `TelegramEngine/Messages/MarkMessageContentAsConsumedInteractively.swift:10,22,57,118,180` | Save View-Once / Hide Voice Read; **re-indents ~25 upstream lines** (wrapped in `if !isHideVoiceRead` / `if !isSaveViewOnceEnabled`) | `SafegramConfig.isSaveViewOnceEnabled/isHideVoiceRead` | 8 + re-indent |
| `TelegramEngine/Messages/Stories.swift:2112` | Hide Stories in `_internal_markStoryAsSeen` | `SafegramConfig.isHideStories` | 3 |
| `Sources/Safegram/SafegramServiceInjector.swift` | Safegram-owned (service chat 888000 injection, story items) | — | — |
| `Sources/Safegram/SafegramServiceChat.swift` | Safegram-owned (2026-12-11): `safegramDeleteServiceChat` (local clear of 888000 + out of the chat list), `safegramUpdateServiceStoryRing` / `safegramStartServiceStoryRingSync` (the 888000 ring: an inexact top story id 2 and max seen id 1 or 2 in Postbox, so its story stats give a coloured or grey ring; 888000 has no access hash, so Telegram's story sync never touches them) | — | — |
| `Sources/Safegram/SafegramLoginAlerts.swift` | Safegram-owned (2026-12-14): login alerts: a login code arrived (top 777000 message, `SafegramLinkSecurity.isLoginCodeMessage`, no code in the text), a password-pending session ("Stop the attempt"), a new login; a "turn on two-step verification" button ("sgl:p") while the account has none. `safegramLoginAlertTriggers` (the 777000 top message and unconfirmed session reviews), `safegramCheckNewLogins` (`account.getAuthorizations`, compared with the current session; known hashes per account in UserDefaults, the first check silent), the alert with Terminate / It was me callback buttons ("sgl:t:" / "sgl:c:") posted to 888000, `safegramResolveLoginAlert`. `safegramEnsureServicePeer` is shared with the injector | — | — |
| `Sources/Safegram/SafegramBroadcast.swift` | Safegram-owned (2026-12-14): "send to all chats". `safegramBroadcastTargets` (private chats with people that hold messages; no bots, deleted, service chats, Saved Messages, paid-message users), `safegramBroadcastSend` (a copy, `hideNames`, completes once sent or failed) | — | — |
| `Sources/Safegram/SafegramMessageActions.swift` | Safegram-owned, called only from Safegram UI: `safegramForceReadPeer` (Ghost Mode "Mark as read now"), `safegramApplyPreservedMessagesCleanup` (Anti-Delete cleanup: local-only delete via `_internal_deleteMessages`, or an unchanged rewrite to drop the marker) | — | — |
| `Sources/Safegram/SafegramStateReplayHooks.swift` (Anti-Delete) | Safegram-owned. Since 2026-12-11 keys carry the account, and a kept message is rewritten unchanged (`safegramRefreshPreservedMessage`) so an open chat relayouts its bubble and shows the 🗑 marker. Since 2026-12-12 it also holds `safegramAntiDeleteFilterReceivedDeletion`, `safegramRewritePreservedMessage`, `safegramIdsWithoutPreservedMessages`; `SafegramHistoryManager` re-reads its store when the other process (app or notification extension) wrote (`safegram_history_generation` in the app group defaults) | — | — |

## Chat list (ChatListUI, ChatListV2Screen, filter tabs)

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `ChatListUI/Sources/ChatContextMenus.swift:604-620` | "Hide to Vault / Unhide" context item | `SafegramHiddenChatsManager.canHidePeer/isPeerHidden/setPeerHidden`, `SafegramConfig.tr` | 17 |
| `ChatListUI/Sources/Node/ChatListNodeEntries.swift:730` | hidden (vault) chats skipped in the list | `SafegramHiddenChatsManager.isPeerHidden` | 3 |
| `ChatListUI/Sources/Node/ChatListNode.swift:2493` (`chatListNodeViewTransition` combineLatest) | the old chat list re-filters hidden chats as soon as one is hidden or unhidden | `safegramRefreshingOnHiddenChatsUpdate` (SafegramChatListHooks.swift) → `safegramHiddenChatsUpdates` (SafegramUI) | 1 |
| `TelegramUI/Components/ChatList/ChatListV2Screen/Sources/ChatListV2PageData.swift:351` (`let extras = combineLatest(...)`) | the same for chat list v2 | `safegramRefreshingOnHiddenChatsUpdate` (ChatListUI) | 1 |
| `ChatListUI/Sources/ChatListController.swift` `presentChatListTabBarMenu` (:6897, before `makeContextController`) | "Hidden Chats" item at the end of the Chats tab's long-press menu (both chat list screens use this function); documented in Safegram settings ▸ Hidden Chats footer | `safegramChatListTabBarMenuItems` (SafegramChatListHooks.swift) → `openSafegramHiddenChats` (SafegramUI) | 2 (extracted) |
| `ChatListUI/Sources/ChatListControllerNode.swift:1770-1855` | icon tabs, built-in archive tabs (id < 0) not editable/deletable, `accessibilityLabel` | `safegramChatListTabIconName` | 12 |
| `ChatListUI/Sources/ChatListController.swift:303,707` | `safegramStoriesObserver` property + removal in deinit | — | 4 |
| `ChatListUI/Sources/ChatListController.swift:306-310` | `hasStorySubscriptions` also looks at the ordered (merged) list | — | 3 |
| `ChatListUI/Sources/ChatListController.swift:614-641` | unread-only / filters set up for `.archive` too (`switch`) | — | 4 |
| `ChatListUI/Sources/ChatListController.swift:784-830` | `buildSafegramMergedStorySubscriptions`, `presentSafegramStoriesViewer` (own methods); the viewer gets `audioSession: context.sharedContext.mediaManager.audioSession` (also in ChatListV2Screen/Sources/ChatListV2ScreenStories.swift) | `SafegramSyncService.getActiveStories/getServiceProfile`, `makeSafegramStorySubscriptionItem`, `SafegramStoryViewerController` | 45 (own methods; skipped, see below) |
| `ChatListUI/Sources/ChatListController.swift:836,2132-2147,2160-2172` | story strip uses merged list; `.safegramStoriesUpdated` observer | as above | ~20 |
| `ChatListUI/Sources/ChatListController.swift` (first line inside `if case .chatList(.root) = self.location, self.safegramStoriesObserver == nil`) | starts the 888000 story ring sync for the account (idempotent) | `safegramStartServiceStoryRingSync` (TelegramCore/Sources/Safegram/SafegramServiceChat.swift) | 1 |
| `ChatListUI/Sources/ChatListController.swift:884-889` | no folder context menu in archive / built-in tabs | — | 6 |
| `ChatListUI/Sources/ChatListController.swift:3165,3193,4375,4399` | Safegram service peer (888000) opens Safegram stories viewer | `safegramServicePeerId` | 3 each |
| `ChatListUI/Sources/ChatListController.swift:4048-4090` | archive gets built-in folder tabs; premium limit off in archive | `safegramArchiveFolderTabs` (ChatListUI/Sources/SafegramChatListHooks.swift) | ~30 (logic extracted; the `isArchiveMode` plumbing stays) |
| `ChatListUI/Sources/ChatListController.swift:7285-7296` | Ghost Mode button in the root nav bar | `safegramToggleGhostMode` (SafegramChatListHooks.swift), `SafegramConfig.isGhostModeEnabled/isGhostModeActive` | 12 |
| `ChatList/ChatListFilterTabContainerNode/Sources/ChatListFilterTabContainerNode.swift` (iconNode, `updateText(iconName:)`, `updateLayout`, `updateArea`, `filterCategoriesById` + `updatedChatListFilters` subscription, `safegramIconName(for:)` :795, balanced spacing ~1060) | folder tabs as icons | `safegramChatListTabIconName(categories:/title:)` (SafegramChatListTabIcons.swift, same module) | ~150 (UI node layout, intertwined; see "Skipped") |
| `HorizontalTabsComponent/Sources/HorizontalTabsComponent.swift:240,1204-1545` | `Tab.Content.icon(String)` case + rendering | — | ~40 (generic feature) |
| `ChatListV2Screen/Sources/ChatListV2Screen.swift:180,374` | stories observer property + removal | — | 4 |
| `ChatListV2Screen/Sources/ChatListV2ScreenFolders.swift:270-298` | icon tabs, `accessibilityLabel` | `safegramChatListTabIconName` | 4 |
| `ChatListV2Screen/Sources/ChatListV2ScreenStories.swift:119-131,205,233,712-724,730-748,969,992` | Safegram stories merged into the strip, viewer, observer | `SafegramSyncService`, `makeSafegramStorySubscriptionItem`, `SafegramStoryViewerController`, `safegramServicePeerId` | ~45 |
| `ChatListV2Screen/Sources/ChatListV2ScreenStories.swift` (first line inside `if case .chatList(.root) = self.location, self.safegramStoriesObserver == nil`) | same as the old screen's | `safegramStartServiceStoryRingSync` | 1 |

## Chat screen and messages (TelegramUI)

`submodules/TelegramUI/Sources` is in the Postbox check's scope: a new Safegram file there must not import Postbox or
use `.postbox`.

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `TelegramUI/Sources/Chat/ChatControllerMediaRecording.swift:289` | confirm voice/video before send | `SafegramConfig.isConfirmVoiceVideoEnabled` | 3 |
| `TelegramUI/Sources/Chat/ChatControllerOpenBankCardContextMenu.swift:22-41` | Anti-Fake Banking payment guard on a card number | `SafegramBankManager.findCardMatches/isPaymentRequestSuspicious`, `presentSafegramPaymentGuard` | 20 (skipped: uses Postbox `Message`) |
| `TelegramUI/Sources/ChatControllerOpenMessageShareMenu.swift:103-150` | blocks forwarding 777000 messages and hazardous files | `SafegramLinkSecurity.telegramServicePeerId`, `SafegramFileShield` | **~50** (skipped: OTP + `.postbox`) |
| `TelegramUI/Sources/ChatHistoryViewForLocation.swift:118` | no business intro for 888000 | `safegramServicePeerId` | 1 |
| `TelegramUI/Sources/ChatInterfaceStateInputPanels.swift` (`inputPanelForChatPresentationIntefaceState`, before `isPremiumRequiredForMessaging`) | 888000 is read-only, as Android's service user: no text field, attachments or voice; a red "Bu chatni o'chirish" button; tap → alert → pop + `safegramDeleteServiceChat`. Search and selection panels still come first | `safegramServiceChatInputPanel` / `SafegramServiceChatInputPanelNode` (TelegramUI/Sources/SafegramServiceChatInputPanelNode.swift) | 3 |
| `Stories/StoryContainerScreen/Sources/OpenStories.swift` (`openPeerStoriesCustom`, first lines; `import SafegramUI`) | every "open this peer's stories" (chat list row avatar, chat title avatar, profile avatar, v1 and v2) opens Safegram's viewer for 888000, at the first unseen story | `presentSafegramServiceStories` (SafegramUI/Sources/SafegramServiceStoriesUI.swift) | 4 |
| `TelegramUI/Sources/ChatInterfaceStateContextMenus.swift:1847-1886` | "Edit History" context item (a bottom action sheet since 2026-12-12; the Photo Lens item was removed); Ghost Mode "Mark as read now" (:1849, one line) | `SafegramHistoryManager.getEditHistory(accountId:…)`, `makeSafegramEditHistoryController`, `safegramGhostMarkReadContextItem` (TelegramUI/Sources/SafegramChatHooks.swift) | ~39 (skipped: Postbox `Message`/`MediaResource`) |
| `TelegramUI/Sources/ChatHistoryListNode.swift:1305,2922` | Ghost Mode (Hide Read): visible mentions are not reported as seen (`updateMarkMentionsSeenForMessageIds`); they stay scheduled until Hide Read is off. Condition added to two existing `if`s | `safegramAllowsMentionSeenSync` (SafegramChatHooks.swift) | 0 (inline conditions) |
| `TelegramUI/Sources/ChatController.swift:7578` (`loadDisplayNode`) | translation notices (rate limit / on-device pair missing) shown as a toast in the visible chat; the observer lives as long as the controller (associated object) | `safegramInstallTranslationNoticeObserver` (SafegramChatHooks.swift), `.safegramTranslationNotice` | 1 |
| `Chat/ChatMessageDateAndStatusNode/Sources/StringForMessageTimestampStatus.swift:261` (last line of `stringForMessageTimestampStatus`) | Anti-Delete: an invisible marker before the time of a kept message; every other message's text is returned unchanged | `safegramDeletedMessageMarkerDateText` (ChatMessageDateAndStatusNode/Sources/SafegramDeletedMessageMarker.swift) → `SafegramHistoryManager.isMessagePreservedAfterDelete` | 1 |
| `Chat/ChatMessageDateAndStatusNode/Sources/ChatMessageDateAndStatusNode.swift` (`asyncLayout`: date text, after the impression icon, its apply) | Anti-Delete: strips the marker and draws a red trash icon before the time (`safegramDeletedIcon`), its width added to `impressionWidth` | `safegramParseDeletedMessageMarker`, `safegramDeletedMessageIcon` (SafegramDeletedMessageMarker.swift) | 4 |
| `ChatTitleView/Sources/ChatTitleView.swift:767` (`updateStatus`, before `transitionToState`) | Ghost Mode: 👻 before a peer chat's subtitle ("last seen…", members) while Ghost Mode is on | `safegramGhostModeTitleState` (ChatTitleView/Sources/SafegramGhostModeTitle.swift) | 1 |
| `TelegramUI/Sources/OpenChatMessage.swift:36-66` | File Shield blocks opening hazardous files | `SafegramFileShield.inspectFile/sha256Hex` | ~30 (skipped: `.postbox`) |
| `TelegramUI/Sources/OpenChatMessage.swift:82` | Hide Stories: `readGlobally` | `SafegramConfig.isHideStories` | 1 |
| `TelegramUI/Sources/SharedAccountContext.swift:2655-2660` | anti-phishing / shortener resolution in `openUserGeneratedUrl` | `safegramInterceptUserGeneratedUrl` (TelegramUI/Sources/SafegramUrlShieldHooks.swift) → `SafegramLinkSecurity.inspectUrl/isShortenerUrl/resolveRedirects` | 6 (extracted) |
| `TelegramUI/Sources/ChatControllerNode.swift:1574` | 777000 chat capture-protected (`isSecret`) — **uncommitted, another agent** | `safegramShouldCaptureProtectChat` (TelegramUI/Sources/SafegramOtpCaptureProtection.swift) | 1 |
| `Chat/ChatMessageInteractiveFileNode/Sources/ChatMessageInteractiveFileNode.swift:43-50,466-474,491,511,543,904,936` | Free voice-to-text, no setting: Transcribe "A" always shown; free users get tinyasr, else Apple's on-device recognizer, never the server's trial or Premium prompt | `safegramOffersFreeTranscription()`, `serverTranscriptionUsable()` (same file) | 7 |
| `Chat/ChatMessageInteractiveFileNode/BUILD` | SafegramCore dependency removed | — | 1 |
| `Chat/ChatInputDictation/Sources/ChatInputDictationModels.swift` (`speechToTextAllows`) | Dictation while recording and on-device transcription free: `speech_to_text` "premium" counts for everyone | `allows(isPremium: true)` | 1 |
| `TextFormat/Sources/GenerateTextEntities.swift:386,432` | bank card entities | `appendSafegramBankCardEntities` (TextFormat/Sources/SafegramTextEntityHooks.swift) | 4 (extracted) |
| `WebUI/Sources/WebAppWebView.swift:121-162,167,221-228,262-306` | Mini App OTP web shield: injected JS, `safegramOtpShield` message handler, red warning banner | `SafegramLinkSecurity.matchesActiveOtp`, `SafegramConfig.tr` | **~100** (skipped: OTP code) |
| `AvatarNode/Sources/AvatarNode.swift:30-35,144,149,243,420-428,493,903` | 888000 service avatar (`.safegramServiceIcon`, emerald colours) | — (888000 literal) | ~25 |

## Photo gallery (GalleryUI)

Live Text overlay of a chat photo (`RecognizedContentContainer`, shown with the gallery's Live Text button). Logic in
`GalleryUI/Sources/SafegramRecognizedEntitiesNode.swift` (outlines + tap, translate) and
`SafegramUI/Sources/SafegramEntityActions.swift` (action sheets, shared with Photo Lens). With no entity in the
recognized text `attach` returns nil and every hook below is a no-op.

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `GalleryUI/Sources/Items/ChatImageGalleryItem.swift:444-446` (`setupImageRecognition`, after `barcodeAction`) | gives the entities node the context, a presenter and the gallery's link opener (`footerContentNode.performAction(.url…)`) | `SafegramRecognizedEntitiesNode.configure` | 3 |
| same file `RecognizedContentContainer` :1562 (property), :1580 (`init`, after the mask node), :1593 (`didLoad`), :1613 (`update(size:)`) | entity outlines (emerald, red for dangerous links) and their tap recognizer | `SafegramRecognizedEntitiesNode.attach/installTapRecognizer` | 1 each |
| same file :1574 (`RecognizedContentContainer.init`, the selection node's `performAction`) | "Translate" in the text selection menu goes to SafegramTranslator; upstream's translation screen is the fallback | `safegramTranslateRecognizedText` | 1 |

## Chat media editor: Smart Blur before sending a photo

Safegram Android's Smart Blur (`SafegramSmartBlurDialog`) for the default send path, "attach → pick photo → preview
(ChatMediaEditorScreen, `usesChatMediaEditorV2`) → send", camera captures and single-photo editors. A shield button
below the selection check opens `SafegramUI/Sources/SafegramSmartBlurController.swift` (OCR and mosaic in
`SafegramCore/Sources/SafegramSmartBlur.swift`). The redacted JPEG is kept per item in a side table weakly keyed by the
editor's `ChatMediaEditorItemStore` (`ChatMediaSend/Sources/SafegramSmartBlurRedactions.swift`); the editor page is
rebuilt on it (`ChatMediaEditorScreen/Sources/SafegramSmartBlurEditorHooks.swift`) and the send pipeline swaps it in,
so captions, grouping, timers, spoilers, quality and the editor's own edits keep working. With no redaction every hook
returns its input unchanged. Not covered: the legacy gallery (`TGMediaPickerGalleryController`, only with the V2
killswitch or Debug ▸ legacy editor) and "Send as File" (sends originals, as it does for every V2 edit).

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `ChatMediaSend/Sources/MediaPickerChatMediaSendMapping.swift` `mediaPickerChatMediaSendItems`, last line | `return items` → `return safegramSmartBlurApplyRedactions(items, store: store)` | `safegramSmartBlurApplyRedactions` | 1 |
| `ChatMediaEditorScreen/Sources/ChatMediaEditorCapture.swift` `sendItem`, `.image` case | captured photo's `ChatMediaSendItem` wrapped | `safegramSmartBlurApplyRedaction` | 1 |
| `ChatMediaEditorScreen/Sources/ChatMediaEditorScreen.swift` `Node.init` (`ChatMediaEditorItemComponents(…)`) | `item:` wrapped | `safegramSmartBlurEditorItem` | 1 |
| `ChatMediaEditorScreen/Sources/ChatMediaEditorScreen.swift` `containerLayoutUpdated`, after `updateMuteButton` | shield button layout | `safegramUpdateSmartBlurButton` | 1 |
| `ChatMediaEditorScreen/Sources/ChatMediaEditorScreenGallery.swift` `gifConversionCompleted`, `switchToPage` | `item:` of `ChatMediaEditorItemComponents` wrapped | `safegramSmartBlurEditorItem` | 1 each |
| same file `applyItemComponents`, `teardownCurrentItem` | `private` → internal (used by the page reload) | — | 2 words |

## Profile and settings (PeerInfoScreen)

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `PeerInfo/PeerInfoScreen/Sources/PeerInfoProfileItems.swift:234,661` | Show Chat ID rows (user, channel); a tap copies the id with a "Copied" toast | `safegramPeerIdInfoItem` (PeerInfoScreen/Sources/SafegramPeerInfoHooks.swift), `SafegramConfig.isShowChatId` | 3 each (extracted) |
| `PeerInfo/PeerInfoScreen/Sources/PeerInfoProfileItems.swift` (user branch, after the Show Chat ID row) | "Hikoyalar" (Stories) row in the 888000 profile: stories of the last 30 days (`GET /api/safegram/stories/history`) | `safegramServiceStoriesInfoItem` (SafegramPeerInfoHooks.swift) → `presentSafegramStoryHistory` (SafegramUI) | 3 |
| `PeerInfo/PeerInfoScreen/Sources/PeerInfoScreenOpenURL.swift:61-73` | anti-phishing alert on profile links | `SafegramLinkSecurity.inspectUrl` | 13 |
| `PeerInfo/PeerInfoScreen/Sources/PeerInfoSettingsItems.swift:272-276` | "Safegram Settings" row | `makeSafegramSettingsController`, `PresentationResourcesSettings.safegram` | 5 |

## App lifecycle and notifications

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `TelegramUI/Sources/AppDelegate.swift:342-351` | Safegram state properties | — | 10 |
| `TelegramUI/Sources/AppDelegate.swift:1425-1426` | on account context: language sync, default folders | `safegramSyncAppLanguage`, `safegramProvisionDefaultFoldersIfNeeded` | 2 |
| `TelegramUI/Sources/AppDelegate.swift:1550` | always `authorize: true` for notifications (upstream's iOS 10 branch removed) | — | 1 |
| `TelegramUI/Sources/AppDelegate.swift` (Safegram accounts monitor, after `safegramActiveTelegramId`) | login alerts follow the logged-in accounts | `SafegramLoginWatcher.update` (TelegramUI/Sources/SafegramLoginAlertsUI.swift) | 1 |
| `TelegramUI/Sources/ChatController.swift` (`requestMessageActionCallback`, after `guard let strongSelf`) | callback buttons in the service chat (888000) run locally: the login alert's Terminate / It was me / two-step verification (pushed) | `safegramHandleServiceChatCallback` (SafegramLoginAlertsUI.swift) | 7 |
| `TelegramUI/Sources/ChatInterfaceStateContextMenus.swift` (after the Forward action) | "Send to all chats" for cloud messages | `safegramConfirmBroadcast`, `SafegramBroadcastRunner` (TelegramUI/Sources/SafegramBroadcastUI.swift): one chat every 4 s, progress toast with Stop, stops after 3 failures in a row | 17 |
| `TelegramUI/Sources/AppDelegate.swift:1740,2282` | observers at launch; foreground sync | `registerSafegramRuntimeObservers`, `startSafegramForegroundSync` | 1 each |
| `TelegramUI/Sources/AppDelegate.swift:2202-2217` | background: lock vault, stop sync, offline heartbeat | `SafegramHiddenChatsManager.lockVault`, `SafegramSyncService.stopPeriodicSync/sendHeartbeat` | 16 |
| `TelegramUI/Sources/AppDelegate.swift:2307-2309` | keeps the APNs token hex | — | 3 |
| `TelegramUI/Sources/AppDelegate.swift:2314-2570` | `registerSafegramRuntimeObservers` (threat alerts → in-app `UIAlertController` only, service message injection, logout detection), `startSafegramForegroundSync`, `safegramSyncAppLanguage`, `safegramProvisionDefaultFoldersIfNeeded` — private methods in one block | `SafegramSyncService`, `SafegramConfig`, `safegramInjectServiceMessages`, `.safegramThreatAlertTriggered`, `.safegramServiceMessagesReceived` | **~255** in one contiguous block (skipped, see below) |
| `TelegramUI/Sources/AppDelegate.swift:2627-2636` | silent remote push from Safegram server | `SafegramSyncService.isSafegramRemotePush/enqueueRemotePushServiceMessage/syncPendingMessages/syncBroadcasts/syncStories` | 10 |
| `TelegramUI/Sources/AppDelegate.swift:3563-3603` | tap on a Safegram push opens the 888000 chat | as above + `safegramInjectServiceMessages`, `openChatWhenReady` | ~40 |
| `Telegram/NotificationService/Sources/NotificationService.swift:611` | vault chats (matched by the chat in `userInfo["peerId"]`, not the sender): silent / disguised / "New message" notification | `safegramMaskHiddenChatNotification` (NotificationService/Sources/SafegramNotificationHooks.swift) | 3 (extracted) |
| `Telegram/NotificationService/Sources/NotificationService.swift:2481` (`.deleteMessage`, `MESSAGE_DELETED` push) | Anti-Delete: a message someone else deletes while the app is in the background is kept | `safegramAntiDeleteFilterReceivedDeletion` | 1 |
| `Telegram/NotificationService/Sources/NotificationService.swift:2699-2704` | pre-formatted pushes without `p` delivered as is | — | 6 |
| `AuthorizationUI/Sources/AuthorizationSequenceSplashController.swift:82-91` | uz/ru "Start Messaging" | — | 9 |

## Theme, strings, branding (TelegramPresentationData)

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `DefaultDarkPresentationTheme.swift` (whole file, ~265 lines changed, `safegramObsidian*` / `safegramEmerald*` at :342) | Obsidian + Emerald dark theme | — | palette; on conflicts take upstream's structure and re-apply colours |
| `DefaultDayPresentationTheme.swift` (~72 lines), `DefaultDarkTintedPresentationTheme.swift:6,948` | emerald accents / wallpaper | — | palette |
| `MakePresentationTheme.swift:12-13,68-79,82,98,137,141-155,182,227` | emerald night accent, `safegramOpaqueThemeColor` (24-bit colours), transparent-accent normalisation, no forced blue at night | — | ~30 (another agent's uncommitted change; left in place) |
| `PresentationData.swift:144-161` | `dictFromLocalization` rebrands every string | `safegramRebrandString` (TelegramPresentationData/Sources/SafegramRebrand.swift) | 7 (extracted) |
| `PresentationData.swift` (`updatedPresentationData`, ~:820) | no forced blue accent for automatic Night | — | 4 deleted lines |
| `DefaultPresentationStrings.swift:44-51` | default strings rebranded | `safegramRebrandString` | 8 |
| `Resources/PresentationResourcesSettings.swift:128` | `safegram` settings icon | — | 1 |

## Translation (free, without Premium)

Non-Premium accounts translate messages and whole chats through `SafegramTranslator` (SafegramCore: Google's
`translate_a/single?client=gtx` endpoint, as Safegram Android; memory + LRU file cache, chunking, 429/503 backoff).
When it is rate limited or offline, the on-device translation (`engineExperimentalInternalTranslationService`,
iOS 18+, pair checked with `LanguageAvailability`) is tried; otherwise the failure is handled as upstream handles a
failed translation. Premium accounts keep upstream's paths. Since 2026-12-11: when the pair's on-device models are
already installed (`LanguageAvailability` `.installed`), the on-device translation is used first (no network);
`SafegramConfig.isOnDeviceTranslationOnly` ("Faqat qurilmada tarjima") never calls `SafegramTranslator` (the photo
Live Text translate then opens upstream's screen); a rate limit (or a missing on-device pair) posts
`.safegramTranslationNotice`, shown once by the open chat (`ChatController` hook below). Logic: `TranslateUI/Sources/SafegramTranslation.swift`
(`safegramUsesFreeTranslation`, `safegramTranslationAllowed`, `safegramIgnoresSystemLanguages`, `safegramComposeAIMessage`,
`safegramTranslateMessageIds`) and `TelegramCore/Sources/Safegram/SafegramTranslateMessages.swift`
(`TelegramEngine.Messages.safegramTranslateMessages`: stores `TranslationMessageAttribute`s as
`_internal_translateMessagesByPeerId` does).

| File:line | Hook | Safegram API | Inline |
|---|---|---|---|
| `TranslateUI/Sources/Translate.swift:176` (`canTranslateChats`) | whole-chat translation off for every account since 2026-12-12 (no translation bar, no "Translate Chat", no translated rendering): a message is translated on its own from its menu | `safegramTranslatesWholeChats` | 3 |
| `TranslateUI/Sources/Translate.swift:214` (`canTranslateText`) | Translate context item available without Premium | `safegramUsesFreeTranslation` | 3 |
| `TranslateUI/Sources/Translate.swift:196` (`canTranslateText`, first line) | Translate always offered in a message's or post's menu, whatever "Show Translate Button" (default off upstream) says | `safegramAlwaysShowsTranslateButton` | 1 |
| `TranslateUI/Sources/Translate.swift:332` (`systemLanguageCodes`) | the default "Do not translate" list is the app language only, as on Android (device languages, Russian/English for an Uzbek user, no longer hide the chat translation bar or the per-message Translate) | `safegramIgnoresSystemLanguages` | 3 |
| `TranslateUI/Sources/ChatTranslation.swift:291` (`translateMessageIds`) | chat messages translated by `SafegramTranslator` | `safegramTranslateMessageIds` | 3 |
| `GalleryUI/Sources/SafegramRecognizedEntitiesNode.swift` (Safegram-owned) | Live Text "Translate": with on-device only, upstream's screen instead of `SafegramTranslator` | `SafegramConfig.isOnDeviceTranslationOnly` | — |
| `TextProcessingScreen/Sources/TextProcessingTranslateContentComponent.swift:275,348` | translation sheet: rich messages not sent by id, `composeAIMessage` wrapped | `safegramUsesFreeTranslation`, `safegramComposeAIMessage` | 2 |
| `TranslateHeaderPanelComponent/Sources/TranslateHeaderPanelComponent.swift:11,22` | translation bar's Premium gate (`Info.isPremium`) open | `safegramTranslationAllowed` | 2 |
| `TelegramUI/Sources/ChatControllerContentData.swift:2217` | translation bar shown without Premium | `safegramTranslationAllowed` | 1 |
| `TelegramUI/Sources/ChatHistoryListNode.swift:2483` | translated messages rendered without Premium | `safegramTranslationAllowed` | 1 |
| `SettingsUI/Sources/Language Selection/LocalizationListControllerNode.swift:492,513` | "Show Translate Button" / "Translate Entire Chats" shown and unlocked | `safegramUsesFreeTranslation`, `safegramTranslationAllowed` | 5 |

## Toolchain workarounds (Xcode 26.3 / Swift 6.2.4 on CI)

Not Safegram features: changes that let upstream compile on the CI's Xcode 26.3 (iPhoneOS 26.2 SDK, Swift 6.2.4),
while upstream builds with Xcode 27 / Swift 6.3+ and the iOS 27 SDK. **Do not remove them while CI is on Xcode 26.x.**
Each can be dropped (take upstream's version) once CI moves to Xcode 27 (Swift ≥ 6.3, iOS 27 SDK); verify with a
release (`-Osize`) CI build, since the crashes are release-only.

| File:line | Change | Reason | Remove when |
|---|---|---|---|
| `TelegramUI/Components/ShareScreen/Sources/ShareScreen.swift:337` | `@_optimize(none)` on `ShareScreen.init`, its tail moved into `@inline(never) private func finishPostInitSetup` (:374; `context` read as `self.context`) | Swift 6.2.4 `CopyPropagation` SIL pass crashes `swift-frontend` on `ShareScreen.init` at `-Osize` (commits ebe79fdb98, 48bda2cdff) | compiler ≥ 6.3, or 6.2.x with the fix: remove both the attribute and the split, and the BUILD feature below |
| `TelegramUI/Components/ShareScreen/BUILD:15` | `features = ["-swift.opt_uses_osize"]` | same crash: the module builds at `-O` instead of `-Osize` | same |
| `TelegramUI/Components/RichTextEditor/Sources/RichTextEngineEditor/RichTextEngineEditorView+TableEdits.swift:59-69` | `target` index computed before `deliveringOneChangeNotification` with a plain loop instead of `cell.flatMap { firstIndex … } ?? 0` inside the closure | Swift 6.2.4 `CopyPropagation` SIL crash in `replaceTable` at `-Osize` (b376d0fd04). Same result: first cell whose coordinates equal `cell`, else 0 | compiler ≥ 6.3 |
| `TelegramUI/Components/ButtonComponent/Sources/ButtonComponent.swift:537-541` | radial mask `locations` split into typed locals | Swift 6.2.4 type checker gives up ("unable to type-check in reasonable time") on the one-line expression (4c90063a90) | compiler ≥ 6.3 |
| `TelegramUI/Components/ChatMediaEditorScreen/Sources/ChatMediaEditorScreenCover.swift:154-159` | `duration` via `if let` instead of `?.…?.duration ?? …` | Swift 6.2.4 rejects the double-optional chain (18e1c39aad, 81527733ff) | compiler ≥ 6.3 |
| `Display/Source/ReservedArea.swift:171`, `Display/Source/WindowContent.swift:434` | `#if compiler(>=6.3)` around `reservedRegions(kind:)` (iOS 27.1 API) | API absent from the iOS 26.2 SDK | iOS 27 SDK |
| `WebProxyTransport/Sources/WebProxyWebViewCarrier.swift:381` | `#if compiler(>=6.3)` around the iOS 27 geolocation delegate | same | iOS 27 SDK |
| `DebugSettingsUI/Sources/SimPlanStatusCheck.swift:25-33,212-216` | `normalizedPhoneNumber` moved above, check body under `#if compiler(>=6.3)`, empty stub otherwise | iOS 27-only API | iOS 27 SDK |
| `TelegramCallsUI/BUILD:55` | no `-weak_framework ScreenCaptureKit` | framework missing from the 26.2 SDK | iOS 27 SDK |
| `third-party/webrtc/absl/absl/base/nullability.h:226,312` | `#if 0` instead of `ABSL_HAVE_FEATURE(nullability_on_classes)` | Xcode 26.3 clang rejects `_Nonnull` on WebRTC's C++ templates (a45f4df59c) | newer Xcode / upstream absl fix |
| `.bazelrc:30-31` | `--macos_minimum_os=15.0`, `--host_macos_minimum_os=15.0` | host tools on macos-15 runners | runner/Xcode change |

## Extractions made on 2026-12-11 (pure moves, no behaviour change)

| Upstream site (before → after) | Moved to |
|---|---|
| `State/Sync/StateReplay+Messages.swift` `applyAddMessages`: ~92-line threat block → `self.safegramApplyIncomingThreatShield(&messages[i])` (the 777000 OTP capture before it stays inline) | `TelegramCore/Sources/Safegram/SafegramStateReplayHooks.swift` (`extension ReplayContext`; `inout` element, same order of report → rewrite → alert). Later the same day the delete-mode selector, auto-block and the backend threat report (`reportThreat`, POST /api/safegram/threats) were removed: the hook now always rewrites locally and posts the alert |
| same file, `applyDeleteMessagesWithGlobalIds` (27 lines) and `applyDeleteMessages` (18 lines) Anti-Delete branches → `if isAntiDeleteEnabled { self.safegramApplyAntiDelete…(ids); return }` | same file |
| `State/ManagedSynchronizeConsumeMessageContentsOperations.swift` (17 lines) → `guard let filteredMessageIds = safegramConsumeMessageIdsToSynchronize(…) else { return .complete() }` | `TelegramCore/Sources/Safegram/SafegramCoreOperationHooks.swift` |
| `TelegramEngine/AccountData/RegisterNotificationToken.swift`: endpoint parser, unregister (20 lines) and register (55 lines) WebPush bridge → one call each | same file |
| `TextFormat/Sources/GenerateTextEntities.swift`: `appendSafegramBankCardEntities` (private → internal) | `TextFormat/Sources/SafegramTextEntityHooks.swift` |
| `TelegramPresentationData/Sources/PresentationData.swift`: `safegramPreservedTelegramTerms` + `safegramRebrandString` (50 lines) | `TelegramPresentationData/Sources/SafegramRebrand.swift` |
| `ChatListFilterTabContainerNode.swift`: public `safegramChatListTabIconName(entry:filter:)` (40 lines) and the body of `safegramIconName(for:)` (shared `categories:` / `title:` helpers) | `ChatListFilterTabContainerNode/Sources/SafegramChatListTabIcons.swift` |
| `ChatListController.swift`: archive folder tabs (42 lines), Ghost Mode toggle action (8 lines) | `ChatListUI/Sources/SafegramChatListHooks.swift` |

## Removed hooks (file restored to upstream)

| File | Was | Removed |
|---|---|---|
| `ChatListUI/Sources/ChatListSearchContainerNode.swift` | search-bar secret code opened the vault (`checkSearchBarSecretCode`, a hidden trigger; App Store guideline 2.3.1) | 2026-12-11: byte-identical to upstream (`git diff 59f015a28f` empty). The vault opens from Safegram settings ▸ Hidden Chats and the Chats tab's long-press menu (`openSafegramHiddenChats`) |
| `TelegramCore/Sources/Network/MultipartFetch.swift` | Download Booster (`SafegramConfig.downloadBoosterMode.parallelParts`, 8/12/16 parallel parts) | 2026-12-11: feature removed, file byte-identical to `master` (upstream `parallelParts = 8`). The old `downloadBoosterMode` UserDefaults key is left unread |
| `SharedAccountContext.swift` `openUserGeneratedUrl` (37 lines) → `if let d = safegramInterceptUserGeneratedUrl(…, openUrl: { … }) { return d }` (the upstream `OpenUserGeneratedUrl.openUserGeneratedUrl` call for the resolved URL stays at the call site) | `TelegramUI/Sources/SafegramUrlShieldHooks.swift` |
| `PeerInfoProfileItems.swift` two Show Chat ID rows (25 + 23 lines) | `PeerInfoScreen/Sources/SafegramPeerInfoHooks.swift` |
| `NotificationService.swift` vault notification masking (21 lines) | `Telegram/NotificationService/Sources/SafegramNotificationHooks.swift` |

## Skipped (still inline) and why

- **OTP code** (`EnqueueMessage.swift` outgoing filter, `PendingMessageUploadedContent.swift`
  `safegramCheckOutgoingImageResourceForOtp`, `WebAppWebView.swift` Mini App OTP shield,
  `ChatControllerOpenMessageShareMenu.swift` 777000 forward block, `InstallInteractiveReadMessagesAction.swift` and the
  777000 capture in `StateReplay+Messages.swift`): another change to the OTP shield was in progress when the
  extraction was done. Candidates for the next pass: `EnqueueMessage` → `safegramFilterOutgoingMessages(account:peerId:messages:)`
  in `Sources/Safegram` (TelegramCore, no access changes needed); `WebAppWebView` → JS source, handler install and
  banner into `WebUI/Sources/SafegramWebAppOtpShield.swift` (the banner needs `self` as a `UIView` and a weak banner
  property, which can stay in the class).
- **AppDelegate** (~255 lines of `private` Safegram methods): moving them to an extension in another file needs the
  `private` Safegram properties and upstream members they use (`sharedContextPromise`, `openChatWhenReady`) to become
  internal, and the code uses Postbox (`TelegramUser` via `account.postbox`), which a new
  file in `TelegramUI/Sources` may not import or access (Postbox check). The block is already contiguous and
  Safegram-named, so it rarely conflicts.
- **ChatInterfaceStateContextMenus / ChatControllerOpenBankCardContextMenu / OpenChatMessage /
  ChatControllerOpenMessageShareMenu**: the hooks take Postbox `Message`/`MediaResource` or use `.postbox`; a Safegram
  file would need a Postbox import exception (AllowedImporters/AllowedPostboxAccess only shrink). A future pass could
  retype them to `EngineMessage`.
- **ChatListController** stories (`buildSafegramMergedStorySubscriptions`, `presentSafegramStoriesViewer`): already
  separate methods; moving them needs `shouldFixStorySubscriptionOrder` / `fixedStorySubscriptionOrder` (private
  upstream state) made internal.
- **ChatListFilterTabContainerNode / HorizontalTabsComponent** icon tabs: the layout code works on the node's private
  subnodes; only the name logic could move.
- **MarkMessageContentAsConsumedInteractively**: the hook is a wrap (re-indentation) of upstream code, not logic to move.
  To shrink the diff, it could be rewritten with early `if` flags, but that is a behavioural rewrite, not an extraction.
- **MakePresentationTheme**: another agent's uncommitted change; left alone.
