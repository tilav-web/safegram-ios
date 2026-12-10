import Foundation
import UIKit
import TelegramCore
import TelegramUIPreferences

public let defaultDarkPresentationTheme = makeDefaultDarkPresentationTheme(preview: false)
public let defaultDarkColorPresentationTheme = customizeDefaultDarkPresentationTheme(theme: defaultDarkPresentationTheme, editing: false, title: nil, accentColor: UIColor(rgb: 0x34D399), backgroundColors: [], bubbleColors: [0x1E5948, 0x0D7A56], animateBubbleColors: false, wallpaper: nil, baseColor: nil)

private extension PresentationThemeBaseColor {
    var colorWallpaper: (BuiltinWallpaperData, Int32, [UInt32])? {
        switch self {
        case .blue:
            return nil
        case .cyan:
            return (.variant5, -30, [0xa4dbff, 0x009fdd, 0x527bdd])
        case .green:
            return (.variant3, -20, [0x7fa381, 0xfff5c5, 0x336f55, 0xfbe37d])
        case .pink:
            return (.variant9, -35, [0xe4b2ea, 0x8376c2, 0xeab9d9, 0xb493e6])
        case .orange:
            return (.variant2, -40, [0xfec496, 0xdd6cb9, 0x962fbf, 0x4f5bd5])
        case .purple:
            return (.variant6, -30, [0x8adbf2, 0x888dec, 0xe39fea, 0x679ced])
        case .red:
            return (.variant4, -35, [0xe4b2ea, 0x8376c2, 0xeab9d9, 0xb493e6])
        case .yellow:
            return (.variant1, -30, [0xeaa36e, 0xf0e486, 0xf29ebf, 0xe8c06e])
        case .gray:
            return nil
        case .black:
            return nil
        case .white:
            return nil
        case .custom, .preset, .theme:
            return nil
        }
    }
}

public func customizeDefaultDarkPresentationTheme(theme: PresentationTheme, editing: Bool, title: String?, accentColor: UIColor?, backgroundColors: [UInt32], bubbleColors: [UInt32], animateBubbleColors: Bool?, wallpaper forcedWallpaper: TelegramWallpaper? = nil, baseColor: PresentationThemeBaseColor? = nil) -> PresentationTheme {
    if (theme.referenceTheme != .night) {
        return theme
    }
       
    var intro = theme.intro
    var rootController = theme.rootController
    var list = theme.list
    var chatList = theme.chatList
    var chat = theme.chat
    var actionSheet = theme.actionSheet
    
    var bubbleColors = bubbleColors
    var monochrome = false
    if bubbleColors.isEmpty, editing {
        let accentColor = accentColor ?? UIColor(rgb: 0xffffff)
        if accentColor.rgb == 0xffffff {
            monochrome = true
            bubbleColors = [UIColor(rgb: 0x313131).rgb, UIColor(rgb: 0x313131).rgb]
        } else if accentColor.rgb == 0x3e88f7 {
            bubbleColors = [
                0x0771ff,
                0x9047ff,
                0xa256bf,
            ].reversed()
        } else {
            bubbleColors = [accentColor.withMultiplied(hue: 0.966, saturation: 0.61, brightness: 0.98).rgb, accentColor.rgb]
        }
    } else {
        let accentColor = accentColor ?? UIColor(rgb: 0xffffff)
        if accentColor.rgb == 0xffffff {
            monochrome = true
        }
    }
    
    var badgeFillColor: UIColor?
    var badgeTextColor: UIColor?
    var secondaryBadgeTextColor: UIColor?
    
    var accentColor = accentColor
    if let initialAccentColor = accentColor {
        if monochrome {
            badgeFillColor = UIColor(rgb: 0xffffff)
            badgeTextColor = UIColor(rgb: 0x000000)
            secondaryBadgeTextColor = UIColor(rgb: 0x000000)
        } else {
            badgeFillColor = UIColor(rgb: 0xeb5545)
            badgeTextColor = UIColor(rgb: 0xffffff)
            if initialAccentColor.lightness > 0.735 {
                secondaryBadgeTextColor = UIColor(rgb: 0x000000)
            } else {
                secondaryBadgeTextColor = UIColor(rgb: 0xffffff)
                
                let hsb = initialAccentColor.hsb
                accentColor = UIColor(hue: hsb.0, saturation: hsb.1, brightness: max(hsb.2, 0.55), alpha: 1.0)
            }
        }
        
        intro = intro.withUpdated(accentTextColor: accentColor, startButtonColor: accentColor)
        rootController = rootController.withUpdated(
            tabBar: rootController.tabBar.withUpdated(selectedIconColor: accentColor, selectedTextColor: accentColor, badgeBackgroundColor: badgeFillColor, badgeTextColor: badgeTextColor),
            navigationBar: rootController.navigationBar.withUpdated(buttonColor: accentColor, accentTextColor: accentColor, badgeBackgroundColor: badgeFillColor, badgeTextColor: badgeTextColor),
            navigationSearchBar: rootController.navigationSearchBar.withUpdated(accentColor: accentColor)
        )
        list = list.withUpdated(
            itemAccentColor: accentColor,
            itemCheckColors: list.itemCheckColors.withUpdated(fillColor: accentColor, foregroundColor: secondaryBadgeTextColor),
            itemBarChart: list.itemBarChart.withUpdated(color1: accentColor)
        )
        chatList = chatList.withUpdated(
            checkmarkColor: accentColor,
            unreadBadgeActiveBackgroundColor: accentColor,
            unreadBadgeActiveTextColor: secondaryBadgeTextColor,
            verifiedIconFillColor: accentColor,
            verifiedIconForegroundColor: badgeTextColor
        )
        actionSheet = actionSheet.withUpdated(
            standardActionTextColor: accentColor,
            controlAccentColor: accentColor,
            checkContentColor: secondaryBadgeTextColor
        )
    }
    
    var defaultWallpaper: TelegramWallpaper?
    if let forcedWallpaper = forcedWallpaper {
        defaultWallpaper = forcedWallpaper
    } else if let baseColor = baseColor, let (variant, intensity, colors) = baseColor.colorWallpaper, !colors.isEmpty {
        defaultWallpaper = defaultBuiltinWallpaper(data: variant, colors: colors, intensity: intensity)
    } else if !backgroundColors.isEmpty {
        if backgroundColors.count >= 2 {
            defaultWallpaper = .gradient(TelegramWallpaper.Gradient(id: nil, colors: backgroundColors, settings: WallpaperSettings()))
        } else {
            defaultWallpaper = .color(backgroundColors[0])
        }
    }
    
    var outgoingBubbleFillColors: [UIColor]?
    var outgoingPrimaryTextColor: UIColor?
    var outgoingSecondaryTextColor: UIColor?
    var outgoingLinkTextColor: UIColor?
    var outgoingScamColor: UIColor?
    var outgoingCheckColor: UIColor?
   
    if !bubbleColors.isEmpty {
        var topBubbleColor = UIColor(rgb: bubbleColors[0])
        var bottomBubbleColor = UIColor(rgb: bubbleColors.last ?? bubbleColors[0])

        if topBubbleColor.rgb != bottomBubbleColor.rgb {
            let topBubbleColorLightness = topBubbleColor.lightness
            let bottomBubbleColorLightness = bottomBubbleColor.lightness
            if abs(topBubbleColorLightness - bottomBubbleColorLightness) > 0.7 {
                if topBubbleColorLightness > bottomBubbleColorLightness {
                    topBubbleColor = topBubbleColor.withMultiplied(hue: 1.0, saturation: 1.0, brightness: 0.85)
                } else {
                    bottomBubbleColor = bottomBubbleColor.withMultiplied(hue: 1.0, saturation: 1.0, brightness: 0.85)
                }
            }
        }
        
        outgoingBubbleFillColors = bubbleColors.map(UIColor.init(rgb:))
     
        let lightnessColor = topBubbleColor.mixedWith(bottomBubbleColor, alpha: 0.5)
        if lightnessColor.lightness > 0.735 {
            outgoingPrimaryTextColor = UIColor(rgb: 0x000000)
            outgoingSecondaryTextColor = UIColor(rgb: 0x000000, alpha: 0.5)
            outgoingLinkTextColor = UIColor(rgb: 0x000000)
            outgoingScamColor = UIColor(rgb: 0x000000)
            outgoingCheckColor = UIColor(rgb: 0x000000, alpha: 0.5)
        } else {
            outgoingPrimaryTextColor = UIColor(rgb: 0xffffff)
            outgoingSecondaryTextColor = UIColor(rgb: 0xffffff, alpha: 0.5)
            outgoingLinkTextColor = UIColor(rgb: 0xffffff)
            outgoingScamColor = UIColor(rgb: 0xffffff)
            outgoingCheckColor = UIColor(rgb: 0xffffff)
        }
    }
    
    // Reaction pills on outgoing bubbles are drawn in the outgoing text colour, so a light bubble's black text gets
    // black counters rather than white ones that vanish on it.
    let outgoingReactionColor = outgoingPrimaryTextColor ?? theme.chat.message.outgoing.primaryTextColor
    
    var highlightedBubbleFillColor: UIColor?
    if let outgoingBubbleFillColors {
        let middleBubbleFillColor = outgoingBubbleFillColors[Int(floor(Float(outgoingBubbleFillColors.count) / 2))]
        if middleBubbleFillColor.brightness > 0.98 {
            highlightedBubbleFillColor = middleBubbleFillColor.withMultiplied(hue: 1.0, saturation: 0.87, brightness: 1.0)
        } else {
            highlightedBubbleFillColor = middleBubbleFillColor.withMultiplied(hue: 1.0, saturation: 1.1, brightness: 1.121)
        }
    }
    
    chat = chat.withUpdated(
        defaultWallpaper: defaultWallpaper,
        animateMessageColors: animateBubbleColors,
        message: chat.message.withUpdated(
            incoming: chat.message.incoming.withUpdated(
                bubble: chat.message.outgoing.bubble.withUpdated(
                    withWallpaper: chat.message.incoming.bubble.withWallpaper.withUpdated(
                        reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.07),
                        reactionInactiveForeground: UIColor(rgb: 0xffffff),
                        reactionActiveBackground: accentColor,
                        reactionActiveForeground: monochrome ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
                        reactionInactiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1),
                        reactionActiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1)
                    ),
                    withoutWallpaper: chat.message.incoming.bubble.withoutWallpaper.withUpdated(
                        reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.07),
                        reactionInactiveForeground: UIColor(rgb: 0xffffff),
                        reactionActiveBackground: accentColor,
                        reactionActiveForeground: monochrome ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
                        reactionInactiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1),
                        reactionActiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1)
                    )
                ),
                linkTextColor: accentColor,
                linkHighlightColor: accentColor?.withAlphaComponent(0.5),
                accentTextColor: accentColor,
                accentControlColor: accentColor,
                mediaActiveControlColor: accentColor,
                mediaInactiveControlColor: accentColor?.withAlphaComponent(0.4),
                fileTitleColor: accentColor,
                polls: chat.message.incoming.polls.withUpdated(
                    radioProgress: accentColor,
                    highlight: UIColor(rgb: 0xffffff, alpha: 0.5),
                    bar: accentColor,
                    barIconForeground: accentColor.flatMap { accentColor -> UIColor in
                        if accentColor.rgb == 0xffffff {
                            return .clear
                        } else {
                            return .white
                        }
                    }
                ),
                textSelectionColor: accentColor?.withAlphaComponent(0.2),
                textSelectionKnobColor: accentColor
            ),
            outgoing: chat.message.outgoing.withUpdated(
                bubble: chat.message.outgoing.bubble.withUpdated(
                    withWallpaper: chat.message.outgoing.bubble.withWallpaper.withUpdated(
                        fill: outgoingBubbleFillColors,
                        highlightedFill: highlightedBubbleFillColor,
                        stroke: .clear,
                        reactionInactiveBackground: outgoingReactionColor.withAlphaComponent(0.12),
                        reactionInactiveForeground: outgoingReactionColor,
                        reactionActiveBackground: outgoingReactionColor,
                        reactionActiveForeground: UIColor(rgb: 0x000000, alpha: 0.0),
                        reactionInactiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1),
                        reactionActiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1)
                    ),
                    withoutWallpaper: chat.message.outgoing.bubble.withoutWallpaper.withUpdated(
                        fill: outgoingBubbleFillColors,
                        highlightedFill: highlightedBubbleFillColor,
                        stroke: .clear,
                        reactionInactiveBackground: outgoingReactionColor.withAlphaComponent(0.12),
                        reactionInactiveForeground: outgoingReactionColor,
                        reactionActiveBackground: outgoingReactionColor,
                        reactionActiveForeground: UIColor(rgb: 0x000000, alpha: 0.0),
                        reactionInactiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1),
                        reactionActiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1)
                    )
                ),
                primaryTextColor: outgoingPrimaryTextColor,
                secondaryTextColor: outgoingSecondaryTextColor,
                linkTextColor: outgoingLinkTextColor,
                scamColor: outgoingScamColor,
                accentTextColor: outgoingPrimaryTextColor,
                accentControlColor: outgoingPrimaryTextColor,
                mediaActiveControlColor: outgoingPrimaryTextColor,
                mediaInactiveControlColor: outgoingSecondaryTextColor,
                mediaControlInnerBackgroundColor: outgoingBubbleFillColors?.first,
                pendingActivityColor: outgoingSecondaryTextColor,
                fileTitleColor: outgoingPrimaryTextColor,
                fileDescriptionColor: outgoingSecondaryTextColor,
                fileDurationColor: outgoingSecondaryTextColor,
                polls: chat.message.outgoing.polls.withUpdated(radioButton: outgoingSecondaryTextColor, radioProgress: outgoingPrimaryTextColor, highlight: outgoingPrimaryTextColor?.withAlphaComponent(0.12), separator: outgoingSecondaryTextColor, bar: outgoingPrimaryTextColor)
            ),
            freeform: chat.message.freeform.withUpdated(
                withWallpaper: chat.message.freeform.withWallpaper.withUpdated(
                    reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.07),
                    reactionInactiveForeground: UIColor(rgb: 0xffffff),
                    reactionActiveBackground: accentColor,
                    reactionActiveForeground: monochrome ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
                    reactionInactiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1),
                    reactionActiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1)
                ),
                withoutWallpaper: chat.message.freeform.withoutWallpaper.withUpdated(
                    reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.07),
                    reactionInactiveForeground: UIColor(rgb: 0xffffff),
                    reactionActiveBackground: accentColor,
                    reactionActiveForeground: monochrome ? UIColor(rgb: 0x000000) : UIColor(rgb: 0xffffff),
                    reactionInactiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1),
                    reactionActiveMediaPlaceholder: UIColor(rgb: 0xffffff, alpha: 0.1)
                )
            ),
            infoLinkTextColor: accentColor,
            outgoingCheckColor: outgoingCheckColor,
            selectionControlColors: chat.message.selectionControlColors.withUpdated(fillColor: accentColor, foregroundColor: badgeTextColor)
        ),
        inputPanel: chat.inputPanel.withUpdated(
            panelControlAccentColor: accentColor,
            actionControlFillColor: accentColor,
            actionControlForegroundColor: secondaryBadgeTextColor,
            mediaRecordingControl: chat.inputPanel.mediaRecordingControl.withUpdated(
                buttonColor: accentColor,
                micLevelColor: accentColor?.withAlphaComponent(0.2),
                activeIconColor: secondaryBadgeTextColor
            )
        ),
        historyNavigation: chat.historyNavigation.withUpdated(
            badgeBackgroundColor: accentColor,
            badgeStrokeColor: accentColor,
            badgeTextColor: badgeTextColor
        )
    )
    
    return PresentationTheme(
        name: title.flatMap { .custom($0) } ?? theme.name,
        index: theme.index,
        referenceTheme: theme.referenceTheme,
        overallDarkAppearance: theme.overallDarkAppearance,
        intro: intro,
        passcode: theme.passcode,
        rootController: rootController,
        list: list,
        chatList: chatList,
        chat: chat,
        actionSheet: actionSheet,
        contextMenu: theme.contextMenu,
        inAppNotification: theme.inAppNotification,
        chart: theme.chart,
        preview: theme.preview
    )
}

public let defaultDarkWallpaperGradientColors: [UIColor] = [
    UIColor(rgb: 0x0D1117),
    UIColor(rgb: 0x0E2A22),
    UIColor(rgb: 0x0A1F1A),
    UIColor(rgb: 0x12382D)
]

public func makeDefaultDarkPresentationTheme(extendingThemeReference: PresentationThemeReference? = nil, preview: Bool) -> PresentationTheme {
    let safegramObsidianBg = UIColor(rgb: 0x0D1117)
    let safegramObsidianSurface = UIColor(rgb: 0x161B22)
    let safegramObsidianInput = UIColor(rgb: 0x1F242C)
    let safegramEmeraldAccent = UIColor(rgb: 0x10B981)
    let safegramMintAccent = UIColor(rgb: 0x34D399)
    let rootNavigationBar = PresentationThemeRootNavigationBar(
        buttonColor: safegramMintAccent,
        disabledButtonColor: UIColor(rgb: 0x525252),
        primaryTextColor: UIColor(rgb: 0xffffff),
        secondaryTextColor: UIColor(rgb: 0xffffff, alpha: 0.5),
        controlColor: UIColor(rgb: 0x767676),
        accentTextColor: safegramMintAccent,
        blurredBackgroundColor: safegramObsidianSurface.withAlphaComponent(0.92),
        opaqueBackgroundColor: safegramObsidianSurface,
        separatorColor: UIColor(rgb: 0x545458, alpha: 0.45),
        badgeBackgroundColor: safegramEmeraldAccent,
        badgeStrokeColor: safegramObsidianSurface,
        badgeTextColor: UIColor(rgb: 0xffffff),
        segmentedBackgroundColor: UIColor(rgb: 0xffffff, alpha: 0.11),
        segmentedForegroundColor: safegramEmeraldAccent.withAlphaComponent(0.35),
        segmentedTextColor: UIColor(rgb: 0xffffff),
        segmentedDividerColor: UIColor(rgb: 0x505155),
        clearButtonBackgroundColor: UIColor(rgb: 0xffffff, alpha: 0.1),
        clearButtonForegroundColor: UIColor(rgb: 0xffffff)
    )

    let rootTabBar = PresentationThemeRootTabBar(
        backgroundColor: rootNavigationBar.blurredBackgroundColor,
        separatorColor: UIColor(rgb: 0x545458, alpha: 0.45),
        iconColor: UIColor(rgb: 0x8d96a0),
        selectedIconColor: safegramMintAccent,
        textColor: UIColor(rgb: 0x8d96a0),
        selectedTextColor: safegramMintAccent,
        badgeBackgroundColor: safegramEmeraldAccent,
        badgeStrokeColor: safegramObsidianSurface,
        badgeTextColor: UIColor(rgb: 0xffffff)
    )

    let navigationSearchBar = PresentationThemeNavigationSearchBar(
        backgroundColor: safegramObsidianSurface,
        accentColor: safegramMintAccent,
        inputFillColor: safegramObsidianInput,
        inputTextColor: UIColor(rgb: 0xffffff),
        inputPlaceholderTextColor: UIColor(rgb: 0x8f8f8f),
        inputIconColor: UIColor(rgb: 0x8f8f8f),
        inputClearButtonColor: UIColor(rgb: 0x8f8f8f),
        separatorColor: UIColor(rgb: 0x545458, alpha: 0.45)
    )

    let intro = PresentationThemeIntro(
        statusBarStyle: .white,
        primaryTextColor: UIColor(rgb: 0xffffff),
        accentTextColor: safegramMintAccent,
        disabledTextColor: UIColor(rgb: 0x525252),
        startButtonColor: safegramEmeraldAccent,
        dotColor: UIColor(rgb: 0x48525c)
    )

    let passcode = PresentationThemePasscode(
        backgroundColors: PresentationThemeGradientColors(topColor: safegramObsidianBg, bottomColor: UIColor(rgb: 0x0A261E)),
        buttonColor: safegramObsidianSurface
    )

    let rootController = PresentationThemeRootController(
        statusBarStyle: .white,
        tabBar: rootTabBar,
        navigationBar: rootNavigationBar,
        navigationSearchBar: navigationSearchBar,
        keyboardColor: .dark
    )

    let switchColors = PresentationThemeSwitch(
        frameColor: UIColor(rgb: 0x39393d),
        handleColor: UIColor(rgb: 0x121212),
        contentColor: safegramEmeraldAccent,
        positiveColor: safegramEmeraldAccent,
        negativeColor: UIColor(rgb: 0xeb5545)
    )

    let list = PresentationThemeList(
        blocksBackgroundColor: safegramObsidianBg,
        modalBlocksBackgroundColor: safegramObsidianSurface,
        plainBackgroundColor: safegramObsidianBg,
        modalPlainBackgroundColor: safegramObsidianSurface,
        itemPrimaryTextColor: UIColor(rgb: 0xffffff),
        itemSecondaryTextColor: UIColor(rgb: 0x98989e),
        itemDisabledTextColor: UIColor(rgb: 0x8f8f8f),
        itemAccentColor: safegramMintAccent,
        itemHighlightedColor: safegramEmeraldAccent,
        itemDestructiveColor: UIColor(rgb: 0xeb5545),
        itemPlaceholderTextColor: UIColor(rgb: 0x4d4d4d),
        itemBlocksBackgroundColor: safegramObsidianSurface,
        itemModalBlocksBackgroundColor: safegramObsidianInput,
        itemHighlightedBackgroundColor: safegramObsidianInput,
        itemBlocksSeparatorColor: UIColor(rgb: 0x545458, alpha: 0.45),
        itemPlainSeparatorColor: UIColor(rgb: 0x545458, alpha: 0.45),
        disclosureArrowColor: UIColor(rgb: 0xffffff, alpha: 0.28),
        sectionHeaderTextColor: UIColor(rgb: 0x8d8e93),
        freeTextColor: UIColor(rgb: 0x8d8e93),
        freeTextErrorColor: UIColor(rgb: 0xcf3030),
        freeTextSuccessColor: safegramMintAccent,
        freeMonoIconColor: UIColor(rgb: 0x8d8e93),
        itemSwitchColors: switchColors,
        itemDisclosureActions: PresentationThemeItemDisclosureActions(
            neutral1: PresentationThemeFillForeground(fillColor: UIColor(rgb: 0x1E5948), foregroundColor: UIColor(rgb: 0xffffff)),
            neutral2: PresentationThemeFillForeground(fillColor: UIColor(rgb: 0xcd7800), foregroundColor: UIColor(rgb: 0xffffff)),
            destructive: PresentationThemeFillForeground(fillColor: UIColor(rgb: 0xc70c0c), foregroundColor: UIColor(rgb: 0xffffff)),
            constructive: PresentationThemeFillForeground(fillColor: safegramEmeraldAccent, foregroundColor: UIColor(rgb: 0xffffff)),
            accent: PresentationThemeFillForeground(fillColor: safegramEmeraldAccent, foregroundColor: UIColor(rgb: 0xffffff)),
            warning: PresentationThemeFillForeground(fillColor: UIColor(rgb: 0xcd7800), foregroundColor: UIColor(rgb: 0xffffff)),
            inactive: PresentationThemeFillForeground(fillColor: UIColor(rgb: 0x666666), foregroundColor: UIColor(rgb: 0xffffff))
        ),
        itemCheckColors: PresentationThemeFillStrokeForeground(
            fillColor: safegramEmeraldAccent,
            strokeColor: UIColor(rgb: 0xffffff, alpha: 0.3),
            foregroundColor: UIColor(rgb: 0xffffff)
        ),
        controlSecondaryColor: UIColor(rgb: 0xffffff, alpha: 0.5),
        freeInputField: PresentationInputFieldTheme(
            backgroundColor: safegramObsidianInput,
            strokeColor: safegramObsidianInput,
            placeholderColor: UIColor(rgb: 0x98989e),
            primaryColor: UIColor(rgb: 0xffffff),
            controlColor: UIColor(rgb: 0x98989e)
        ),
        freePlainInputField: PresentationInputFieldTheme(
            backgroundColor: safegramObsidianInput,
            strokeColor: safegramObsidianInput,
            placeholderColor: UIColor(rgb: 0x98989e),
            primaryColor: UIColor(rgb: 0xffffff),
            controlColor: UIColor(rgb: 0x98989e)
        ),
        mediaPlaceholderColor: UIColor(rgb: 0xffffff).mixedWith(safegramObsidianSurface, alpha: 0.9),
        scrollIndicatorColor: UIColor(rgb: 0xffffff, alpha: 0.5),
        pageIndicatorInactiveColor: UIColor(white: 1.0, alpha: 0.3),
        inputClearButtonColor: UIColor(rgb: 0x8b9197),
        itemBarChart: PresentationThemeItemBarChart(color1: safegramEmeraldAccent, color2: UIColor(rgb: 0x929196), color3: UIColor(rgb: 0x333333)),
        itemInputField: PresentationInputFieldTheme(backgroundColor: safegramObsidianInput, strokeColor: safegramObsidianInput, placeholderColor: UIColor(rgb: 0x8f8f8f), primaryColor: UIColor(rgb: 0xffffff), controlColor: UIColor(rgb: 0x8f8f8f)),
        paymentOption: PresentationThemeList.PaymentOption(
            inactiveFillColor: safegramEmeraldAccent.withMultipliedAlpha(0.3),
            inactiveForegroundColor: safegramMintAccent,
            activeFillColor: safegramEmeraldAccent,
            activeForegroundColor: UIColor(rgb: 0xffffff)
        )
    )

    let chatList = PresentationThemeChatList(
        backgroundColor: safegramObsidianBg,
        itemSeparatorColor: UIColor(rgb: 0x545458, alpha: 0.45),
        itemBackgroundColor: safegramObsidianBg,
        pinnedItemBackgroundColor: safegramObsidianSurface,
        itemHighlightedBackgroundColor: safegramObsidianInput,
        pinnedItemHighlightedBackgroundColor: safegramObsidianInput,
        itemSelectedBackgroundColor: safegramObsidianInput,
        titleColor: UIColor(rgb: 0xffffff),
        secretTitleColor: safegramMintAccent,
        dateTextColor: UIColor(rgb: 0x8d8e93),
        authorNameColor: UIColor(rgb: 0xffffff),
        messageTextColor: UIColor(rgb: 0x8d8e93),
        messageHighlightedTextColor: UIColor(rgb: 0xffffff),
        messageDraftTextColor: UIColor(rgb: 0xdd4b39),
        checkmarkColor: safegramMintAccent,
        pendingIndicatorColor: safegramMintAccent,
        failedFillColor: UIColor(rgb: 0xeb5545),
        failedForegroundColor: UIColor(rgb: 0xffffff),
        muteIconColor: UIColor(rgb: 0x8d8e93),
        unreadBadgeActiveBackgroundColor: safegramEmeraldAccent,
        unreadBadgeActiveTextColor: UIColor(rgb: 0xffffff),
        unreadBadgeInactiveBackgroundColor: UIColor(rgb: 0x4b5563),
        unreadBadgeInactiveTextColor: UIColor(rgb: 0xffffff),
        reactionBadgeActiveBackgroundColor: UIColor(rgb: 0xFF2D55),
        pinnedBadgeColor: UIColor(rgb: 0x767677),
        pinnedSearchBarColor: safegramObsidianInput,
        regularSearchBarColor: safegramObsidianInput,
        sectionHeaderFillColor: safegramObsidianBg,
        sectionHeaderTextColor: UIColor(rgb: 0x8d8e93),
        verifiedIconFillColor: safegramEmeraldAccent,
        verifiedIconForegroundColor: UIColor(rgb: 0xffffff),
        secretIconColor: safegramMintAccent,
        pinnedArchiveAvatarColor: PresentationThemeArchiveAvatarColors(backgroundColors: PresentationThemeGradientColors(topColor: safegramMintAccent, bottomColor: UIColor(rgb: 0x059669)), foregroundColor: UIColor(rgb: 0xffffff)),
        unpinnedArchiveAvatarColor: PresentationThemeArchiveAvatarColors(backgroundColors: PresentationThemeGradientColors(topColor: UIColor(rgb: 0x4b5563), bottomColor: UIColor(rgb: 0x374151)), foregroundColor: UIColor(rgb: 0xffffff)),
        onlineDotColor: safegramMintAccent,
        storyUnseenColors: PresentationThemeGradientColors(topColor: safegramMintAccent, bottomColor: safegramEmeraldAccent),
        storyUnseenPrivateColors: PresentationThemeGradientColors(topColor: UIColor(rgb: 0x7CD636), bottomColor: UIColor(rgb: 0x059669)),
        storySeenColors: PresentationThemeGradientColors(topColor: UIColor(rgb: 0x48484A), bottomColor: UIColor(rgb: 0x48484A))
    )

    let incomingBubbleAlpha: CGFloat = 0.94
    
    let message = PresentationThemeChatMessage(
        incoming: PresentationThemePartedColors(
            bubble: PresentationThemeBubbleColor(
                withWallpaper: PresentationThemeBubbleColorComponents(
                    fill: [UIColor(rgb: 0x1E5948, alpha: incomingBubbleAlpha)],
                    highlightedFill: UIColor(rgb: 0x2A755F),
                    stroke: .clear,
                    shadow: nil,
                    reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.08),
                    reactionInactiveForeground: UIColor(rgb: 0xffffff),
                    reactionActiveBackground: safegramEmeraldAccent,
                    reactionActiveForeground: .white,
                    reactionStarsInactiveBackground: UIColor(rgb: 0xD3720A, alpha: 0.2),
                    reactionStarsInactiveForeground: UIColor(rgb: 0xFFD738),
                    reactionStarsActiveBackground: UIColor(rgb: 0xD3720A, alpha: 1.0),
                    reactionStarsActiveForeground: .white,
                    reactionInactiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1),
                    reactionActiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1)
                ),
                withoutWallpaper: PresentationThemeBubbleColorComponents(
                    fill: [UIColor(rgb: 0x1E5948, alpha: incomingBubbleAlpha)],
                    highlightedFill: UIColor(rgb: 0x2A755F),
                    stroke: .clear,
                    shadow: nil,
                    reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.08),
                    reactionInactiveForeground: UIColor(rgb: 0xffffff),
                    reactionActiveBackground: safegramEmeraldAccent,
                    reactionActiveForeground: .white,
                    reactionStarsInactiveBackground: UIColor(rgb: 0xD3720A, alpha: 0.2),
                    reactionStarsInactiveForeground: UIColor(rgb: 0xFFD738),
                    reactionStarsActiveBackground: UIColor(rgb: 0xD3720A, alpha: 1.0),
                    reactionStarsActiveForeground: .white,
                    reactionInactiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1),
                    reactionActiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1)
                )
            ),
            primaryTextColor: UIColor(rgb: 0xffffff),
            secondaryTextColor: UIColor(rgb: 0xffffff, alpha: 0.6), linkTextColor: safegramMintAccent, linkHighlightColor: safegramMintAccent.withAlphaComponent(0.3), scamColor: UIColor(rgb: 0xeb5545), textHighlightColor: UIColor(rgb: 0xf5c038), accentTextColor: safegramMintAccent, accentControlColor: safegramMintAccent, accentControlDisabledColor: UIColor(rgb: 0xffffff, alpha: 0.5), mediaActiveControlColor: safegramMintAccent, mediaInactiveControlColor: UIColor(rgb: 0xffffff, alpha: 0.4), mediaControlInnerBackgroundColor: UIColor(rgb: 0x134538), pendingActivityColor: UIColor(rgb: 0xffffff, alpha: 0.5), fileTitleColor: safegramMintAccent, fileDescriptionColor: UIColor(rgb: 0xffffff, alpha: 0.6), fileDurationColor: UIColor(rgb: 0xffffff, alpha: 0.6), mediaPlaceholderColor: UIColor(rgb: 0x134538), polls: PresentationThemeChatBubblePolls(radioButton: UIColor(rgb: 0x737373), radioProgress: safegramMintAccent, highlight: safegramMintAccent.withAlphaComponent(0.3), separator: UIColor(rgb: 0x0D1117), bar: safegramMintAccent, barIconForeground: .clear, barPositive: safegramEmeraldAccent, barNegative: UIColor(rgb: 0xFE3824)), actionButtonsFillColor: PresentationThemeVariableColor(withWallpaper: UIColor(rgb: 0x134538, alpha: 0.85), withoutWallpaper: UIColor(rgb: 0x134538, alpha: 0.85)), actionButtonsStrokeColor: PresentationThemeVariableColor(color: UIColor(rgb: 0x34D399, alpha: 0.25)), actionButtonsTextColor: PresentationThemeVariableColor(color: safegramMintAccent), textSelectionColor: safegramMintAccent.withAlphaComponent(0.25), textSelectionKnobColor: safegramMintAccent
        ),
        outgoing: PresentationThemePartedColors(
            bubble: PresentationThemeBubbleColor(
                withWallpaper: PresentationThemeBubbleColorComponents(
                    fill: [UIColor(rgb: 0x0D7A56), UIColor(rgb: 0x059669)],
                    highlightedFill: UIColor(rgb: 0x109B6D),
                    stroke: .clear,
                    shadow: nil,
                    reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.12),
                    reactionInactiveForeground: UIColor(rgb: 0xffffff),
                    reactionActiveBackground: UIColor(rgb: 0xffffff, alpha: 1.0),
                    reactionActiveForeground: .clear,
                    reactionStarsInactiveBackground: UIColor(rgb: 0xD3720A, alpha: 0.2),
                    reactionStarsInactiveForeground: UIColor(rgb: 0xFFD738),
                    reactionStarsActiveBackground: UIColor(rgb: 0xD3720A, alpha: 1.0),
                    reactionStarsActiveForeground: .white,
                    reactionInactiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1),
                    reactionActiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1)
                ),
                withoutWallpaper: PresentationThemeBubbleColorComponents(
                    fill: [UIColor(rgb: 0x0D7A56), UIColor(rgb: 0x059669)],
                    highlightedFill: UIColor(rgb: 0x109B6D),
                    stroke: .clear,
                    shadow: nil,
                    reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.12),
                    reactionInactiveForeground: UIColor(rgb: 0xffffff),
                    reactionActiveBackground: UIColor(rgb: 0xffffff, alpha: 1.0),
                    reactionActiveForeground: .clear,
                    reactionStarsInactiveBackground: UIColor(rgb: 0xD3720A, alpha: 0.2),
                    reactionStarsInactiveForeground: UIColor(rgb: 0xFFD738),
                    reactionStarsActiveBackground: UIColor(rgb: 0xD3720A, alpha: 1.0),
                    reactionStarsActiveForeground: .white,
                    reactionInactiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1),
                    reactionActiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1)
                )
            ), primaryTextColor: UIColor(rgb: 0xffffff), secondaryTextColor: UIColor(rgb: 0xffffff, alpha: 0.65), linkTextColor: UIColor(rgb: 0xffffff), linkHighlightColor: UIColor(rgb: 0xffffff, alpha: 0.5), scamColor: UIColor(rgb: 0xeb5545), textHighlightColor: UIColor(rgb: 0xf5c038), accentTextColor: UIColor(rgb: 0xffffff), accentControlColor: UIColor(rgb: 0xffffff), accentControlDisabledColor: UIColor(rgb: 0xffffff, alpha: 0.5), mediaActiveControlColor: UIColor(rgb: 0xffffff), mediaInactiveControlColor: UIColor(rgb: 0xffffff, alpha: 0.5), mediaControlInnerBackgroundColor: UIColor(rgb: 0x0A5C41), pendingActivityColor: UIColor(rgb: 0xffffff, alpha: 0.6), fileTitleColor: UIColor(rgb: 0xffffff), fileDescriptionColor: UIColor(rgb: 0xffffff, alpha: 0.65), fileDurationColor: UIColor(rgb: 0xffffff, alpha: 0.65), mediaPlaceholderColor: UIColor(rgb: 0xffffff, alpha: 0.2), polls: PresentationThemeChatBubblePolls(radioButton: UIColor(rgb: 0xffffff, alpha: 0.5), radioProgress: UIColor(rgb: 0xffffff), highlight: UIColor(rgb: 0xffffff).withAlphaComponent(0.12), separator: UIColor(rgb: 0xffffff, alpha: 0.5), bar: UIColor(rgb: 0xffffff), barIconForeground: .clear, barPositive: UIColor(rgb: 0xffffff), barNegative: UIColor(rgb: 0xffffff)), actionButtonsFillColor: PresentationThemeVariableColor(withWallpaper: UIColor(rgb: 0x134538, alpha: 0.85), withoutWallpaper: UIColor(rgb: 0x134538, alpha: 0.85)), actionButtonsStrokeColor: PresentationThemeVariableColor(color: UIColor(rgb: 0x34D399, alpha: 0.25)), actionButtonsTextColor: PresentationThemeVariableColor(color: safegramMintAccent), textSelectionColor: UIColor(rgb: 0xffffff, alpha: 0.2), textSelectionKnobColor: UIColor(rgb: 0xffffff)
        ),
        freeform: PresentationThemeBubbleColor(
            withWallpaper: PresentationThemeBubbleColorComponents(
                fill: [UIColor(rgb: 0x1f1f1f)],
                highlightedFill: UIColor(rgb: 0x2a2a2a),
                stroke: UIColor(rgb: 0x1f1f1f),
                shadow: nil,
                reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.07),
                reactionInactiveForeground: UIColor(rgb: 0xffffff),
                reactionActiveBackground: UIColor(rgb: 0xffffff, alpha: 1.0),
                reactionActiveForeground: .clear,
                reactionStarsInactiveBackground: UIColor(rgb: 0xD3720A, alpha: 0.2),
                reactionStarsInactiveForeground: UIColor(rgb: 0xFFD738),
                reactionStarsActiveBackground: UIColor(rgb: 0xD3720A, alpha: 1.0),
                reactionStarsActiveForeground: .white,
                reactionInactiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1),
                reactionActiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1)
            ),
            withoutWallpaper: PresentationThemeBubbleColorComponents(
                fill: [UIColor(rgb: 0x1f1f1f)],
                highlightedFill: UIColor(rgb: 0x2a2a2a),
                stroke: UIColor(rgb: 0x1f1f1f),
                shadow: nil,
                reactionInactiveBackground: UIColor(rgb: 0xffffff, alpha: 0.07),
                reactionInactiveForeground: UIColor(rgb: 0xffffff),
                reactionActiveBackground: UIColor(rgb: 0xffffff, alpha: 1.0),
                reactionActiveForeground: .clear,
                reactionStarsInactiveBackground: UIColor(rgb: 0xD3720A, alpha: 0.2),
                reactionStarsInactiveForeground: UIColor(rgb: 0xFFD738),
                reactionStarsActiveBackground: UIColor(rgb: 0xD3720A, alpha: 1.0),
                reactionStarsActiveForeground: .white,
                reactionInactiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1),
                reactionActiveMediaPlaceholder: UIColor(rgb: 0x000000, alpha: 0.1)
            )
        ),
        infoPrimaryTextColor: UIColor(rgb: 0xffffff),
        infoLinkTextColor: UIColor(rgb: 0xffffff),
        outgoingCheckColor: UIColor(rgb: 0xffffff),
        mediaDateAndStatusFillColor: UIColor(white: 0.0, alpha: 0.3),
        mediaDateAndStatusTextColor: UIColor(rgb: 0xffffff),
        shareButtonFillColor: PresentationThemeVariableColor(withWallpaper: UIColor(rgb: 0x000000, alpha: 0.5), withoutWallpaper: UIColor(rgb: 0x000000, alpha: 0.5)),
        shareButtonStrokeColor: PresentationThemeVariableColor(withWallpaper: UIColor(rgb: 0xb2b2b2, alpha: 0.18), withoutWallpaper: UIColor(rgb: 0xb2b2b2, alpha: 0.18)),
        shareButtonForegroundColor: PresentationThemeVariableColor(withWallpaper: UIColor(rgb: 0xffffff), withoutWallpaper: UIColor(rgb: 0xffffff)),
        mediaOverlayControlColors: PresentationThemeFillForeground(fillColor: UIColor(rgb: 0x000000, alpha: 0.6), foregroundColor: UIColor(rgb: 0xffffff)),
        selectionControlColors: PresentationThemeFillStrokeForeground(fillColor: UIColor(rgb: 0xffffff), strokeColor: UIColor(rgb: 0xffffff), foregroundColor:  UIColor(rgb: 0x000000)),
        deliveryFailedColors: PresentationThemeFillForeground(fillColor: UIColor(rgb: 0xeb5545), foregroundColor: UIColor(rgb: 0xffffff)),
        mediaHighlightOverlayColor: UIColor(white: 1.0, alpha: 0.6),
        stickerPlaceholderColor: PresentationThemeVariableColor(withWallpaper: UIColor(rgb: 0xffffff, alpha: 0.1), withoutWallpaper: UIColor(rgb: 0xffffff, alpha: 0.1)),
        stickerPlaceholderShimmerColor: PresentationThemeVariableColor(withWallpaper: UIColor(rgb: 0xffffff, alpha: 0.1), withoutWallpaper: UIColor(rgb: 0xffffff, alpha: 0.1))
    )
    
    let serviceMessage = PresentationThemeServiceMessage(
        components: PresentationThemeServiceMessageColor(withDefaultWallpaper: PresentationThemeServiceMessageColorComponents(fill: UIColor(rgb: 0x1f1f1f, alpha: 1.0), primaryText: UIColor(rgb: 0xffffff), linkHighlight: UIColor(rgb: 0xffffff, alpha: 0.12), scam: UIColor(rgb: 0xeb5545), dateFillStatic: UIColor(rgb: 0x000000, alpha: 0.2), dateFillFloating: UIColor(rgb: 0x000000, alpha: 0.2)), withCustomWallpaper: PresentationThemeServiceMessageColorComponents(fill: UIColor(rgb: 0x1f1f1f, alpha: 1.0), primaryText: UIColor(rgb: 0xffffff), linkHighlight: UIColor(rgb: 0xffffff, alpha: 0.12), scam: UIColor(rgb: 0xeb5545), dateFillStatic: UIColor(rgb: 0x000000, alpha: 0.2), dateFillFloating: UIColor(rgb: 0x000000, alpha: 0.2))),
        unreadBarFillColor: UIColor(rgb: 0x1b1b1b),
        unreadBarStrokeColor: UIColor(rgb: 0x1b1b1b),
        unreadBarTextColor: UIColor(rgb: 0xffffff),
        dateTextColor: PresentationThemeVariableColor(color: UIColor(rgb: 0xffffff))
    )

    let inputPanelMediaRecordingControl = PresentationThemeChatInputPanelMediaRecordingControl(
        buttonColor: safegramEmeraldAccent,
        micLevelColor: safegramEmeraldAccent.withAlphaComponent(0.25),
        activeIconColor: UIColor(rgb: 0xffffff)
    )

    let inputPanel = PresentationThemeChatInputPanel(
        panelBackgroundColor: rootNavigationBar.blurredBackgroundColor,
        panelBackgroundColorNoWallpaper: safegramObsidianSurface,
        panelSeparatorColor: UIColor(rgb: 0x545458, alpha: 0.45),
        panelControlAccentColor: safegramMintAccent,
        panelControlColor: UIColor(rgb: 0xffffff),
        panelControlDisabledColor: UIColor(rgb: 0x808080, alpha: 0.5),
        panelControlDestructiveColor: UIColor(rgb: 0xff3b30),
        inputBackgroundColor: safegramObsidianInput.withAlphaComponent(0.95),
        inputStrokeColor: UIColor(rgb: 0xffffff, alpha: 0.1),
        inputPlaceholderColor: UIColor(rgb: 0xffffff, alpha: 0.48),
        inputTextColor: UIColor(rgb: 0xffffff),
        inputControlColor: UIColor(rgb: 0xffffff, alpha: 0.5),
        actionControlFillColor: safegramEmeraldAccent,
        actionControlForegroundColor: UIColor(rgb: 0xffffff),
        primaryTextColor: UIColor(rgb: 0xffffff),
        secondaryTextColor: UIColor(rgb: 0xffffff, alpha: 0.5),
        mediaRecordingDotColor: UIColor(rgb: 0xeb5545),
        mediaRecordingControl: inputPanelMediaRecordingControl
    )
    
    let inputMediaBackgroundColor = UIColor(rgb: 0xffffff, alpha: 0.14).blitOver(.black, alpha: 1.0).withAlphaComponent(0.95).withMultipliedAlpha(0.7)

    let inputMediaPanel = PresentationThemeInputMediaPanel(
        panelSeparatorColor: UIColor(rgb: 0x545458, alpha: 0.55),
        panelIconColor: UIColor(rgb: 0x808080),
        panelHighlightedIconBackgroundColor: UIColor(rgb: 0x808080).withMultipliedAlpha(0.25),
        panelHighlightedIconColor: UIColor(rgb: 0x808080).mixedWith(UIColor(rgb: 0xffffff), alpha: 0.35),
        panelContentVibrantOverlayColor: UIColor(rgb: 0x808080),
        panelContentControlVibrantOverlayColor: UIColor(rgb: 0x808080).mixedWith(UIColor(rgb: 0x000000), alpha: 0.35),
        panelContentControlVibrantSelectionColor: UIColor(white: 1.0, alpha: 0.1),
        panelContentControlOpaqueOverlayColor: UIColor(white: 1.0, alpha: 0.1),
        panelContentControlOpaqueSelectionColor: UIColor(white: 1.0, alpha: 0.1),
        panelContentVibrantSearchOverlayColor: UIColor(rgb: 0x808080),
        panelContentVibrantSearchOverlaySelectedColor: UIColor(rgb: 0x808080),
        panelContentVibrantSearchOverlayHighlightColor: UIColor(rgb: 0x808080).withMultipliedAlpha(0.25),
        panelContentOpaqueSearchOverlayColor: UIColor(rgb: 0x808080),
        panelContentOpaqueSearchOverlaySelectedColor: UIColor(rgb: 0x808080),
        panelContentOpaqueSearchOverlayHighlightColor: UIColor(rgb: 0x808080).withMultipliedAlpha(0.25),
        stickersBackgroundColor: inputMediaBackgroundColor,
        stickersSectionTextColor: UIColor(rgb: 0x7b7b7b),
        stickersSearchBackgroundColor: UIColor(rgb: 0x1c1c1d),
        stickersSearchPlaceholderColor: UIColor(rgb: 0x8d8e93),
        stickersSearchPrimaryColor: UIColor(rgb: 0xffffff),
        stickersSearchControlColor: UIColor(rgb: 0x8d8e93),
        gifsBackgroundColor: inputMediaBackgroundColor,
        backgroundColor: inputMediaBackgroundColor
    )

    let inputButtonPanel = PresentationThemeInputButtonPanel(
        panelSeparatorColor: UIColor(rgb: 0x545458, alpha: 0.3),
        panelBackgroundColor: UIColor(rgb: 0x141414, alpha: 0.85),
        buttonFillColor: UIColor(rgb: 0xe9e9e9, alpha: 0.85),
        buttonHighlightColor: UIColor(rgb: 0xffffff, alpha: 0.05),
        buttonStrokeColor: UIColor(rgb: 0x000000, alpha: 0.85),
        buttonHighlightedFillColor: UIColor(rgb: 0x5a5a5a, alpha: 0.7),
        buttonHighlightedStrokeColor: UIColor(rgb: 0x0c0c0c),
        buttonTextColor: UIColor(rgb: 0xffffff)
    )

    let historyNavigation = PresentationThemeChatHistoryNavigation(
        fillColor: safegramObsidianSurface,
        strokeColor: UIColor(rgb: 0x545458, alpha: 0.45),
        foregroundColor: UIColor(rgb: 0xffffff),
        badgeBackgroundColor: safegramEmeraldAccent,
        badgeStrokeColor: safegramEmeraldAccent,
        badgeTextColor: UIColor(rgb: 0xffffff)
    )

    let defaultPatternWallpaper: TelegramWallpaper = defaultBuiltinWallpaper(data: .default, colors: defaultDarkWallpaperGradientColors.map(\.rgb), intensity: -34)
    
    let chat = PresentationThemeChat(
        defaultWallpaper: defaultPatternWallpaper,
        animateMessageColors: false,
        message: message,
        serviceMessage: serviceMessage,
        inputPanel: inputPanel,
        inputMediaPanel: inputMediaPanel,
        inputButtonPanel: inputButtonPanel,
        historyNavigation: historyNavigation
    )

    let actionSheet = PresentationThemeActionSheet(
        dimColor: UIColor(white: 0.0, alpha: 0.5),
        backgroundType: .dark,
        opaqueItemBackgroundColor: safegramObsidianSurface,
        itemBackgroundColor: safegramObsidianSurface.withAlphaComponent(0.92),
        opaqueItemHighlightedBackgroundColor: safegramObsidianInput,
        itemHighlightedBackgroundColor: safegramObsidianInput.withAlphaComponent(0.8),
        opaqueItemSeparatorColor: UIColor(rgb: 0x545458, alpha: 0.45),
        standardActionTextColor: safegramMintAccent,
        destructiveActionTextColor: UIColor(rgb: 0xeb5545),
        disabledActionTextColor: UIColor(rgb: 0x4d4d4d),
        primaryTextColor: UIColor(rgb: 0xffffff),
        secondaryTextColor: UIColor(rgb: 0x5e5e5e),
        controlAccentColor: safegramMintAccent,
        inputBackgroundColor: safegramObsidianInput,
        inputHollowBackgroundColor: safegramObsidianInput,
        inputBorderColor: safegramObsidianInput,
        inputPlaceholderColor: UIColor(rgb: 0x8f8f8f),
        inputTextColor: UIColor(rgb: 0xffffff),
        inputClearButtonColor: UIColor(rgb: 0x8f8f8f),
        checkContentColor: UIColor(rgb: 0xffffff)
    )
    
    let contextMenu = PresentationThemeContextMenu(
        dimColor: UIColor(rgb: 0x000000, alpha: 0.6),
        backgroundColor: UIColor(rgb: 0x252525, alpha: 0.78),
        itemSeparatorColor: UIColor(rgb: 0xffffff, alpha: 0.15),
        sectionSeparatorColor: UIColor(rgb: 0x000000, alpha: 0.2),
        itemBackgroundColor: UIColor(rgb: 0x000000, alpha: 0.0),
        itemHighlightedBackgroundColor: UIColor(rgb: 0xffffff, alpha: 0.15),
        primaryColor: UIColor(rgb: 0xffffff, alpha: 1.0),
        secondaryColor: UIColor(rgb: 0xffffff, alpha: 0.5),
        destructiveColor: UIColor(rgb: 0xeb5545),
        badgeFillColor: UIColor(rgb: 0xffffff),
        badgeForegroundColor: UIColor(rgb: 0x000000),
        badgeInactiveFillColor: UIColor(rgb: 0xffffff).withAlphaComponent(0.5),
        badgeInactiveForegroundColor: UIColor(rgb: 0x000000),
        extractedContentTintColor: UIColor(rgb: 0xffffff, alpha: 1.0)
    )

    let inAppNotification = PresentationThemeInAppNotification(
        fillColor: UIColor(rgb: 0x1c1c1d),
        primaryTextColor: UIColor(rgb: 0xffffff),
        expandedNotification: PresentationThemeExpandedNotification(
            backgroundType: .dark,
            navigationBar: PresentationThemeExpandedNotificationNavigationBar(
                backgroundColor: UIColor(rgb: 0x1c1c1d),
                primaryTextColor: UIColor(rgb: 0xffffff),
                controlColor: UIColor(rgb: 0xffffff),
                separatorColor: UIColor(rgb: 0x000000)
            )
        )
    )
    let chart = PresentationThemeChart(
        labelsColor: UIColor(rgb: 0x8e8e93),
        helperLinesColor: UIColor(rgb: 0xd8d8d8, alpha: 0.35),
        strongLinesColor: UIColor(rgb: 0xd8d8d8, alpha: 0.35),
        barStrongLinesColor: UIColor(rgb: 0xd8d8d8, alpha: 0.45),
        detailsTextColor: UIColor(rgb: 0xffffff),
        detailsArrowColor: UIColor(rgb: 0xd8d8d8),
        detailsViewColor: UIColor(rgb: 0x000000),
        rangeViewFrameColor: UIColor(rgb: 0x6d6d72),
        rangeViewMarkerColor: UIColor(rgb: 0xffffff)
    )

    return PresentationTheme(
        name: extendingThemeReference?.name ?? .builtin(.night),
        index: extendingThemeReference?.index ?? PresentationThemeReference.builtin(.night).index,
        referenceTheme: .night,
        overallDarkAppearance: true,
        intro: intro,
        passcode: passcode,
        rootController: rootController,
        list: list,
        chatList: chatList,
        chat: chat,
        actionSheet: actionSheet,
        contextMenu: contextMenu,
        inAppNotification: inAppNotification,
        chart: chart,
        preview: preview
    )
}
