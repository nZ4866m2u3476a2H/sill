import CoreGraphics
import Foundation

// Modified for Sill Custom (unofficial fork of Saffsanity/sill, Apache 2.0):
// Pure layout policy for iPad upright divider resizing, sensitivity preservation,
// full-screen floating keyboard button, keyboard avoidance, and unified auxiliary key bar rules.
enum CustomLayoutPolicy {
    // MARK: - iPad Portrait Trackpad Sizing

    static let trackpadHeightKey = "SillCustom.portraitTrackpadHeight"
    static let minimumTrackpadHeight: CGFloat = 120
    static let minimumPictureHeight: CGFloat = 160
    /// Extra vertical height consumed by the divider itself (0: sits in existing 8 pt pane inset + padTop gap).
    static let dividerReservedHeight: CGFloat = 0
    /// Centered drag handle touch target height.
    static let dividerHitHeight: CGFloat = 32
    /// Centered drag handle touch target width (leaves screen edges clear for system gestures).
    static let dividerHitWidth: CGFloat = 132

    /// Applies custom portrait split only on iPad upright halves with inferred fold (never iPhone or known foldable).
    static func appliesPortraitResize(isPhoneArrangement: Bool, isPhoneMetrics: Bool, fold: FoldInfo) -> Bool {
        guard !isPhoneArrangement, !isPhoneMetrics else { return false }
        if case .inferred = fold { return true }
        return false
    }

    /// Applies custom full-screen / overlap keyboard UI only on iPad with inferred fold (keeps foldable `.known` untouched).
    static func appliesCustomKeyboardUI(isPhoneArrangement: Bool, fold: FoldInfo) -> Bool {
        guard !isPhoneArrangement else { return false }
        if case .inferred = fold { return true }
        return false
    }

    /// Standard 50/50 split trackpad height for `screenHeight` and fixed `controlsHeight`.
    static func defaultTrackpadHeight(screenHeight: CGFloat, controlsHeight: CGFloat) -> CGFloat {
        let safeHeight = max(0, screenHeight)
        let half = (safeHeight / 2).rounded()
        return max(0, safeHeight - half - controlsHeight)
    }

    /// Whether the current screen height has meaningful room to shrink the trackpad below 50/50.
    static func canAdjustTrackpad(screenHeight: CGFloat, controlsHeight: CGFloat) -> Bool {
        let safeHeight = max(0, screenHeight)
        let defaultPad = defaultTrackpadHeight(screenHeight: safeHeight, controlsHeight: controlsHeight)
        let maxByPicture = max(0, safeHeight - controlsHeight - dividerReservedHeight - minimumPictureHeight)
        let maxPad = min(defaultPad, maxByPicture)
        return maxPad > minimumTrackpadHeight + 1
    }

    struct ResolvedSplit: Equatable {
        var picture: CGFloat
        var controls: CGFloat
        var trackpad: CGFloat
        var verticalSpan: CGFloat?
        var isCustomized: Bool
    }

    /// Computes portrait split for iPad halves.
    /// - When `storedTrackpadHeight <= 0` (or non-finite) and not dragging (`dragStartTrackpadHeight == nil`),
    ///   preserves exact upstream 50/50 geometry and `verticalSpan == nil`.
    /// - When customized or dragging, clamps trackpad height to `[minPad, maxPad]` and rounds `splitY` downward
    ///   (`floor`) so actual trackpad height never drops below `minPad` even on fractional screen heights.
    /// - Fixes `verticalSpan` to the standard 50/50 trackpad height so pointer movement and two-finger scrolling
    ///   keep their original feel.
    static func resolvePortraitSplit(
        screenHeight: CGFloat,
        controlsHeight: CGFloat,
        storedTrackpadHeight: CGFloat,
        dragStartTrackpadHeight: CGFloat? = nil,
        dragDeltaY: CGFloat = 0
    ) -> ResolvedSplit {
        let safeHeight = max(0, screenHeight)
        let defaultHalf = (safeHeight / 2).rounded()
        let defaultPad = max(0, safeHeight - defaultHalf - controlsHeight)
        let isDragging = dragStartTrackpadHeight != nil

        if !isDragging && (!storedTrackpadHeight.isFinite || storedTrackpadHeight <= 0) {
            return ResolvedSplit(
                picture: defaultHalf,
                controls: defaultHalf,
                trackpad: defaultPad,
                verticalSpan: nil,
                isCustomized: false
            )
        }

        let maxByPicture = max(0, safeHeight - controlsHeight - dividerReservedHeight - minimumPictureHeight)
        let maxPad = min(defaultPad, maxByPicture)
        let minPad = min(minimumTrackpadHeight, maxPad)

        let basePad: CGFloat
        if let dragStart = dragStartTrackpadHeight, dragStart.isFinite {
            basePad = dragStart
        } else if storedTrackpadHeight.isFinite && storedTrackpadHeight > 0 {
            basePad = min(max(storedTrackpadHeight, minPad), maxPad)
        } else {
            basePad = defaultPad
        }

        // Dragging down (+dy) shrinks trackpad and grows the streamed picture; dragging up (-dy) reverses it.
        let desired = isDragging ? (basePad - dragDeltaY) : basePad
        let clampedPad = min(max(desired, minPad), maxPad)
        let splitY = max(0, (safeHeight - controlsHeight - dividerReservedHeight - clampedPad).rounded(.down))
        let actualPad = max(0, safeHeight - splitY - controlsHeight)
        let span: CGFloat? = (defaultPad > 0 && defaultPad.isFinite) ? defaultPad : nil

        return ResolvedSplit(
            picture: splitY,
            controls: splitY,
            trackpad: actualPad,
            verticalSpan: span,
            isCustomized: true
        )
    }

    /// Computes the height to store when a divider drag ends.
    /// Scales snap tolerance down on short windows so a valid shrunk height near the floor is not accidentally reset.
    static func committedTrackpadHeight(
        screenHeight: CGFloat,
        controlsHeight: CGFloat,
        dragStartTrackpadHeight: CGFloat,
        dragDeltaY: CGFloat,
        snapToDefaultTolerance: CGFloat = 12
    ) -> CGFloat {
        let safeHeight = max(0, screenHeight)
        let defaultPad = defaultTrackpadHeight(screenHeight: safeHeight, controlsHeight: controlsHeight)
        let maxByPicture = max(0, safeHeight - controlsHeight - dividerReservedHeight - minimumPictureHeight)
        let maxPad = min(defaultPad, maxByPicture)
        let minPad = min(minimumTrackpadHeight, maxPad)
        let safeStart = dragStartTrackpadHeight.isFinite ? dragStartTrackpadHeight : defaultPad
        let safeDelta = dragDeltaY.isFinite ? dragDeltaY : 0
        let clamped = min(max(safeStart - safeDelta, minPad), maxPad).rounded()
        let adjustableSpan = max(0, maxPad - minPad)
        let effectiveSnap = min(snapToDefaultTolerance, adjustableSpan * 0.25)
        if effectiveSnap > 0, abs(clamped - defaultPad) <= effectiveSnap {
            return 0
        }
        return clamped
    }

    // MARK: - Full-Screen Floating Keyboard Button

    static let buttonXRatioKey = "SillCustom.fsKeyboardButtonXRatio"
    static let buttonYRatioKey = "SillCustom.fsKeyboardButtonYRatio"
    static let buttonSize: CGFloat = 44
    /// Left clearance past `EdgeSwipe.band` (24 pt) so tapping or dragging the button never fights reveal swipe.
    static let leftEdgeClearance: CGFloat = 36
    static let edgeMargin: CGFloat = 14
    /// Bottom clearance to avoid iPadOS windowed resize handle at bottom-trailing corner.
    static let bottomCornerClearance: CGFloat = 28

    static let defaultButtonXRatio: Double = 0.94
    static let defaultButtonYRatio: Double = 0.86

    static func showsFloatingKeyboardButton(
        isPhoneArrangement: Bool,
        fold: FoldInfo,
        chromeHidden: Bool,
        keyboardShown: Bool,
        hardwareKeyboardAttached: Bool,
        overlayShown: Bool,
        tourActive: Bool,
        settingsOpen: Bool,
        revealActive: Bool
    ) -> Bool {
        appliesCustomKeyboardUI(isPhoneArrangement: isPhoneArrangement, fold: fold)
            && chromeHidden
            && !keyboardShown
            && !hardwareKeyboardAttached
            && !overlayShown
            && !tourActive
            && !settingsOpen
            && !revealActive
    }

    static func clampedButtonCenter(
        xRatio: Double,
        yRatio: Double,
        in size: CGSize,
        safeLeading: CGFloat,
        safeTrailing: CGFloat,
        safeTop: CGFloat,
        safeBottom: CGFloat
    ) -> CGPoint {
        let half = buttonSize / 2
        let minX = max(leftEdgeClearance, safeLeading + edgeMargin) + half
        let maxX = max(minX, size.width - max(edgeMargin, safeTrailing + edgeMargin) - half)
        let minY = max(edgeMargin, safeTop + edgeMargin) + half
        let maxY = max(minY, size.height - max(bottomCornerClearance, safeBottom + edgeMargin) - half)

        let rx = xRatio.isFinite ? min(max(xRatio, 0), 1) : defaultButtonXRatio
        let ry = yRatio.isFinite ? min(max(yRatio, 0), 1) : defaultButtonYRatio

        let x = min(max(CGFloat(rx) * size.width, minX), maxX)
        let y = min(max(CGFloat(ry) * size.height, minY), maxY)
        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    /// Temporarily moves a dismiss button out from behind a floating or docked keyboard without altering saved ratios.
    static func avoidingKeyboard(
        center: CGPoint,
        keyboardLocalFrame: CGRect?,
        in size: CGSize,
        safeLeading: CGFloat,
        safeTrailing: CGFloat,
        safeTop: CGFloat,
        safeBottom: CGFloat
    ) -> CGPoint {
        guard let kb = keyboardLocalFrame, kb.width > 0, kb.height > 0 else { return center }
        let half = buttonSize / 2
        let buttonRect = CGRect(x: center.x - half, y: center.y - half, width: buttonSize, height: buttonSize)
        guard buttonRect.intersects(kb.insetBy(dx: -8, dy: -8)) else { return center }

        let minX = max(leftEdgeClearance, safeLeading + edgeMargin) + half
        let maxX = max(minX, size.width - max(edgeMargin, safeTrailing + edgeMargin) - half)
        let minY = max(edgeMargin, safeTop + edgeMargin) + half
        let maxY = max(minY, size.height - max(bottomCornerClearance, safeBottom + edgeMargin) - half)

        // Prefer placing immediately above the keyboard at the same X.
        let aboveY = kb.minY - 12 - half
        if aboveY >= minY {
            return CGPoint(x: min(max(center.x, minX), maxX).rounded(), y: min(aboveY, maxY).rounded())
        }
        // Otherwise move to the opposite horizontal side of the screen.
        let altX = (kb.midX > size.width / 2) ? minX : maxX
        return CGPoint(x: altX.rounded(), y: min(max(center.y, minY), maxY).rounded())
    }

    static func ratios(for center: CGPoint, in size: CGSize) -> (x: Double, y: Double) {
        guard size.width > 0, size.height > 0, center.x.isFinite, center.y.isFinite else {
            return (defaultButtonXRatio, defaultButtonYRatio)
        }
        let rx = min(max(Double(center.x / size.width), 0), 1)
        let ry = min(max(Double(center.y / size.height), 0), 1)
        return (rx, ry)
    }

    // MARK: - Unified Auxiliary Key Bar (Full Screen + Portrait Overlap)

    static let auxBarHeight: CGFloat = 48
    static let auxBarGapAboveKeyboard: CGFloat = 6
    static let auxBarSideInset: CGFloat = 14
    /// Minimum usable bar width for 7 compact caps (esc, tab, 4 modifiers, close) to stay comfortably >= 44 pt.
    static let auxBarCompactMinWidth: CGFloat = 340
    /// Minimum usable bar width for all 11 caps (adds 4 arrow keys).
    static let auxBarFullWidthThreshold: CGFloat = 560

    struct AuxKeyBarPlacement: Equatable {
        var frame: CGRect
        var includeArrows: Bool
    }

    /// Top Y of a docked full-width software keyboard in local stream screen coordinates, or nil when
    /// absent, off-screen, shifted horizontally, or floating.
    static func dockedKeyboardTop(
        keyboardWindowFrame: CGRect?,
        screenWindowOrigin: CGPoint,
        screenSize: CGSize
    ) -> CGFloat? {
        guard let kb = keyboardWindowFrame, screenSize.width > 0, screenSize.height > 0 else { return nil }
        let local = kb.offsetBy(dx: -screenWindowOrigin.x, dy: -screenWindowOrigin.y)
        guard local.height >= 80 else { return nil }
        guard local.minX <= 8, local.maxX >= screenSize.width - 8 else { return nil }
        guard local.maxY >= screenSize.height - 8, local.minY < screenSize.height else { return nil }
        return max(0, local.minY)
    }

    /// Unified rule for placing the auxiliary key bar above the docked software keyboard on iPad:
    /// - Full screen (portrait or landscape): shown whenever a docked software keyboard is up and width >= 340 pt.
    /// - Portrait normal mode: shown when the docked keyboard covers or clips the portrait key row.
    /// Narrow windows (< 340 pt) return nil so full screen falls back to the compact keyboard dismiss chip.
    static func auxKeyBarPlacement(
        isPhoneArrangement: Bool,
        fold: FoldInfo,
        chromeHidden: Bool,
        isPortraitHalves: Bool,
        keyboardShown: Bool,
        hardwareKeyboardAttached: Bool,
        overlayShown: Bool,
        tourActive: Bool,
        settingsOpen: Bool,
        revealActive: Bool,
        screenSize: CGSize,
        screenWindowOrigin: CGPoint,
        keyboardWindowFrame: CGRect?,
        portraitKeyRowBottomY: CGFloat?
    ) -> AuxKeyBarPlacement? {
        guard appliesCustomKeyboardUI(isPhoneArrangement: isPhoneArrangement, fold: fold),
              keyboardShown,
              !hardwareKeyboardAttached,
              !overlayShown,
              !tourActive,
              !settingsOpen,
              !revealActive else { return nil }

        guard let kbTop = dockedKeyboardTop(
            keyboardWindowFrame: keyboardWindowFrame,
            screenWindowOrigin: screenWindowOrigin,
            screenSize: screenSize
        ) else { return nil }

        let needed: Bool
        if chromeHidden {
            needed = true
        } else if isPortraitHalves, let keyRowBottom = portraitKeyRowBottomY {
            needed = kbTop < keyRowBottom + 2
        } else {
            needed = false
        }
        guard needed else { return nil }

        let leftInset = chromeHidden ? max(auxBarSideInset, leftEdgeClearance) : auxBarSideInset
        let rightInset = auxBarSideInset
        let width = max(0, screenSize.width - leftInset - rightInset)
        let y = kbTop - auxBarGapAboveKeyboard - auxBarHeight
        guard width >= auxBarCompactMinWidth, y >= 8 else { return nil }

        return AuxKeyBarPlacement(
            frame: CGRect(x: leftInset, y: y.rounded(), width: width, height: auxBarHeight),
            includeArrows: width >= auxBarFullWidthThreshold
        )
    }

    /// Compact dismiss button shown in full screen if a floating/split software keyboard or narrow window
    /// hides the docked auxiliary bar, ensuring the user always has an on-screen dismiss button.
    static func showsKeyboardDismissFallback(
        isPhoneArrangement: Bool,
        fold: FoldInfo,
        chromeHidden: Bool,
        keyboardShown: Bool,
        hardwareKeyboardAttached: Bool,
        overlayShown: Bool,
        tourActive: Bool,
        settingsOpen: Bool,
        revealActive: Bool,
        auxBarShown: Bool
    ) -> Bool {
        appliesCustomKeyboardUI(isPhoneArrangement: isPhoneArrangement, fold: fold)
            && chromeHidden
            && keyboardShown
            && !hardwareKeyboardAttached
            && !overlayShown
            && !tourActive
            && !settingsOpen
            && !revealActive
            && !auxBarShown
    }

    /// Combines upstream `ModifierLock.keyRowOnScreen` with whether our auxiliary key bar is currently displayed.
    static func effectiveKeyRowOnScreen(upstreamKeyRowOnScreen: Bool, auxKeyBarShown: Bool) -> Bool {
        upstreamKeyRowOnScreen || auxKeyBarShown
    }

    /// Whether exiting full screen should restore the pre-fullscreen keyboard.
    /// Prevents state inversion when the user opened or closed the keyboard while in full screen.
    static func shouldRestoreKeyboardOnShowChrome(
        keyboardBeforeHide: Bool,
        touchedDuringFullScreen: Bool,
        keyboardCurrentlyShown: Bool
    ) -> Bool {
        keyboardBeforeHide && !touchedDuringFullScreen && !keyboardCurrentlyShown
    }
}
