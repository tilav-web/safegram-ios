import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramCore
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import ChatPresentationInterfaceState
import ChatInputPanelNode
import ChatControllerInteraction
import GlassBackgroundComponent
import ComponentFlow
import ComponentDisplayAdapters
import MultilineTextComponent
import SafegramCore

// The Safegram service chat (888000) is read-only, as on Android, where 888000 is a service user
// (`UserObject.isService`): no text field, attachments or voice, only a "Delete this chat" button at the bottom.
// Called from a hook in ChatInterfaceStateInputPanels.swift (see ios/SAFEGRAM_HOOKS.md).

/// The input panel of the service chat, or nil for any other chat.
func safegramServiceChatInputPanel(
    _ chatPresentationInterfaceState: ChatPresentationInterfaceState,
    context: AccountContext,
    currentPanel: ChatInputPanelNode?,
    currentSecondaryPanel: ChatInputPanelNode?,
    chatControllerInteraction: ChatControllerInteraction?,
    interfaceInteraction: ChatPanelInterfaceInteraction?
) -> ChatInputPanelNode? {
    guard case let .peer(peerId) = chatPresentationInterfaceState.chatLocation, peerId == safegramServicePeerId else {
        return nil
    }
    if let currentPanel = (currentPanel as? SafegramServiceChatInputPanelNode) ?? (currentSecondaryPanel as? SafegramServiceChatInputPanelNode) {
        currentPanel.chatControllerInteraction = chatControllerInteraction
        currentPanel.interfaceInteraction = interfaceInteraction
        return currentPanel
    }
    let panel = SafegramServiceChatInputPanelNode()
    panel.context = context
    panel.chatControllerInteraction = chatControllerInteraction
    panel.interfaceInteraction = interfaceInteraction
    return panel
}

/// One red "Delete this chat" button, laid out as `DeleteChatInputPanelNode` (Telegram's "Delete and Exit" panel).
final class SafegramServiceChatInputPanelNode: ChatInputPanelNode {
    private let backgroundView: GlassBackgroundView
    private let title = ComponentView<Empty>()
    private let button: HighlightTrackingButton

    private var presentationInterfaceState: ChatPresentationInterfaceState?

    private static var buttonTitle: String {
        return SafegramConfig.tr(uz: "Bu chatni o'chirish", ru: "Удалить этот чат", en: "Delete this chat")
    }

    override init() {
        self.backgroundView = GlassBackgroundView()
        self.backgroundView.isUserInteractionEnabled = false

        self.button = HighlightTrackingButton()

        super.init()

        self.view.addSubview(self.button)
        self.view.addSubview(self.backgroundView)

        self.button.addTarget(self, action: #selector(self.buttonPressed), for: [.touchUpInside])

        self.button.highligthedChanged = { [weak self] highlighted in
            guard let self else {
                return
            }
            if highlighted {
                self.backgroundView.contentView.alpha = 0.6
            } else {
                self.backgroundView.contentView.alpha = 1.0
                self.backgroundView.contentView.layer.animateAlpha(from: 0.6, to: 1.0, duration: 0.2)
            }
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if self.bounds.contains(point) {
            return self.button
        } else {
            return nil
        }
    }

    @objc private func buttonPressed() {
        guard let context = self.context, let interfaceInteraction = self.interfaceInteraction else {
            return
        }
        let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
        let alertController = textAlertController(
            context: context,
            title: SafegramConfig.tr(uz: "Chatni o'chirish", ru: "Удалить чат", en: "Delete chat"),
            text: SafegramConfig.tr(
                uz: "Safegram bilan chatni o'chirmoqchimisiz? Barcha xabarlar shu qurilmadan o'chiriladi. Yangi xabar kelganda chat yana paydo bo'ladi.",
                ru: "Удалить чат с Safegram? Все сообщения будут удалены с этого устройства. Чат появится снова, когда придёт новое сообщение.",
                en: "Delete the chat with Safegram? All messages will be deleted from this device. The chat will reappear when a new message arrives."
            ),
            actions: [
                TextAlertAction(type: .genericAction, title: strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: strings.Common_Delete, action: { [weak interfaceInteraction] in
                    if let navigationController = interfaceInteraction?.getNavigationController() {
                        let _ = navigationController.popViewController(animated: true)
                    }
                    let _ = safegramDeleteServiceChat(account: context.account).startStandalone()
                })
            ]
        )
        interfaceInteraction.presentController(alertController, nil)
    }

    override func updateLayout(width: CGFloat, leftInset: CGFloat, rightInset: CGFloat, bottomInset: CGFloat, additionalSideInsets: UIEdgeInsets, maxHeight: CGFloat, maxOverlayHeight: CGFloat, isSecondary: Bool, transition: ContainedViewLayoutTransition, interfaceState: ChatPresentationInterfaceState, metrics: LayoutMetrics, deviceMetrics: DeviceMetrics, isMediaInputExpanded: Bool) -> CGFloat {
        self.presentationInterfaceState = interfaceState

        let titleText = SafegramServiceChatInputPanelNode.buttonTitle
        self.button.accessibilityLabel = titleText

        let titleSize = self.title.update(
            transition: .immediate,
            component: AnyComponent(MultilineTextComponent(
                text: .plain(NSAttributedString(string: titleText, font: Font.regular(17.0), textColor: interfaceState.theme.chat.inputPanel.panelControlDestructiveColor))
            )),
            environment: {},
            containerSize: CGSize(width: width - leftInset - rightInset - 16.0 * 2.0, height: 100.0)
        )

        let panelHeight = defaultHeight(metrics: metrics)

        let buttonSize = CGSize(width: titleSize.width + 16.0 * 2.0, height: 40.0)
        let buttonFrame = CGRect(origin: CGPoint(x: leftInset + floor((width - leftInset - rightInset - buttonSize.width) / 2.0), y: floor((panelHeight - buttonSize.height) * 0.5)), size: buttonSize)
        transition.updateFrame(view: self.button, frame: buttonFrame)
        transition.updateFrame(view: self.backgroundView, frame: buttonFrame)
        self.backgroundView.update(size: buttonFrame.size, cornerRadius: buttonFrame.height * 0.5, isDark: interfaceState.theme.overallDarkAppearance, tintColor: .init(kind: .panel), transition: ComponentTransition(transition))

        let titleFrame = CGRect(origin: CGPoint(x: floor((buttonFrame.width - titleSize.width) * 0.5), y: floor((buttonFrame.height - titleSize.height) * 0.5)), size: titleSize)
        if let titleView = self.title.view {
            if titleView.superview == nil {
                self.backgroundView.contentView.addSubview(titleView)
            }
            titleView.frame = titleFrame
        }

        return panelHeight
    }

    override func minimalHeight(interfaceState: ChatPresentationInterfaceState, metrics: LayoutMetrics) -> CGFloat {
        return defaultHeight(metrics: metrics)
    }
}
