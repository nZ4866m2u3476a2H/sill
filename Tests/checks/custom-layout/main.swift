import CoreGraphics
import Foundation

private var failures = 0
private var passed = 0

private func check(_ condition: Bool, _ label: String) {
    if condition {
        passed += 1
    } else {
        failures += 1
        fputs("FAIL: \(label)\n", stderr)
    }
}

private typealias P = CustomLayoutPolicy

// 1. Scope guards: iPad upright inferred only (never iPhone or foldable .known)
check(P.appliesPortraitResize(isPhoneArrangement: false, isPhoneMetrics: false, fold: .inferred),
      "applies on iPad portrait halves with inferred fold")
check(!P.appliesPortraitResize(isPhoneArrangement: true, isPhoneMetrics: false, fold: .inferred),
      "does not apply on iPhone arrangement")
check(!P.appliesPortraitResize(isPhoneArrangement: false, isPhoneMetrics: true, fold: .inferred),
      "does not apply on phone metrics")
check(!P.appliesPortraitResize(isPhoneArrangement: false, isPhoneMetrics: false, fold: .known(nil)),
      "does not apply on known flat foldable")
check(!P.appliesPortraitResize(isPhoneArrangement: false, isPhoneMetrics: false, fold: .known(CGRect(x: 0, y: 450, width: 669, height: 40))),
      "does not apply on known folded laptop pose")

check(P.appliesCustomKeyboardUI(isPhoneArrangement: false, fold: .inferred),
      "custom keyboard UI applies on iPad inferred")
check(!P.appliesCustomKeyboardUI(isPhoneArrangement: true, fold: .inferred),
      "custom keyboard UI does not apply on iPhone")
check(!P.appliesCustomKeyboardUI(isPhoneArrangement: false, fold: .known(nil)),
      "custom keyboard UI does not apply on known foldable")

// 2. Unset state preserves exact 50/50 split and nil verticalSpan
do {
    let regularControls: CGFloat = 180
    let screenH: CGFloat = 1000
    let r = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: regularControls, storedTrackpadHeight: 0)
    check(r.picture == 500 && r.controls == 500 && r.trackpad == 320 && r.verticalSpan == nil && !r.isCustomized,
          "unset regular 1000pt keeps exact 50/50 and nil verticalSpan")

    let neg = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: regularControls, storedTrackpadHeight: -40)
    check(neg == r, "negative stored height behaves as unset")

    let nanRes = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: regularControls, storedTrackpadHeight: .nan)
    check(nanRes == r, "NaN stored height behaves as unset")
}

// 3. Customized height shrinks trackpad, grows picture, fixes verticalSpan to default 50/50 trackpad height
do {
    let regularControls: CGFloat = 180
    let compactControls: CGFloat = 204
    let screenH: CGFloat = 1000

    let reg = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: regularControls, storedTrackpadHeight: 140)
    check(reg.trackpad == 140 && reg.picture == 680 && reg.controls == 680 && reg.verticalSpan == 320 && reg.isCustomized,
          "regular 140pt trackpad expands picture to 680pt with 320pt verticalSpan")

    let cmp = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: compactControls, storedTrackpadHeight: 140)
    check(cmp.trackpad == 140 && cmp.picture == 656 && cmp.controls == 656 && cmp.verticalSpan == 296 && cmp.isCustomized,
          "compact 140pt trackpad keeps exact 140pt pad height with 296pt verticalSpan")

    // Below minimum clamps to 120pt without mutating stored preference
    let tooSmall = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: regularControls, storedTrackpadHeight: 40)
    check(tooSmall.trackpad == 120 && tooSmall.picture == 700 && tooSmall.verticalSpan == 320,
          "below minimum clamps to 120pt")

    // Fractional screen height keeps actual trackpad >= 120pt strictly (floor splitY)
    let frac = P.resolvePortraitSplit(screenHeight: 1000.5, controlsHeight: regularControls, storedTrackpadHeight: 120)
    check(frac.trackpad >= 120, "fractional screen height never drops below 120pt floor")

    // Above 50/50 clamps to default 320pt
    let tooLarge = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: regularControls, storedTrackpadHeight: 900)
    check(tooLarge.trackpad == 320 && tooLarge.picture == 500 && tooLarge.verticalSpan == 320,
          "above 50/50 clamps to default trackpad height")
}

// 4. Short / narrow window safety & scaled snap tolerance (R4)
do {
    let tiny = P.resolvePortraitSplit(screenHeight: 250, controlsHeight: 204, storedTrackpadHeight: 120)
    check(tiny.picture >= 0 && tiny.controls >= 0 && tiny.trackpad >= 0,
          "short window never produces negative frames")
    check(tiny.verticalSpan == nil || (tiny.verticalSpan! > 0 && tiny.verticalSpan!.isFinite),
          "short window verticalSpan is nil or positive finite")

    let zero = P.resolvePortraitSplit(screenHeight: 0, controlsHeight: 180, storedTrackpadHeight: 120)
    check(zero.picture == 0 && zero.controls == 0 && zero.trackpad == 0 && zero.verticalSpan == nil,
          "zero screen height is safe")

    // Standard pad <= 120pt hides divider handle
    check(!P.canAdjustTrackpad(screenHeight: 600, controlsHeight: 180),
          "screen height 600 (default pad 120pt) does not offer resize handle")
    check(P.canAdjustTrackpad(screenHeight: 1000, controlsHeight: 180),
          "screen height 1000 offers resize handle")

    // Short window (screenHeight 620, default pad 130, min 120): dragging to 120 does NOT accidentally snap back to 0
    let shortCommit = P.committedTrackpadHeight(screenHeight: 620, controlsHeight: 180,
                                                dragStartTrackpadHeight: 130, dragDeltaY: 10)
    check(shortCommit == 120, "short window commit at 120pt is preserved instead of snapping to 0")
}

// 5. Drag direction and commit behavior
do {
    let screenH: CGFloat = 1000
    let controls: CGFloat = 180
    // Dragging down (+100) from 320 shrinks trackpad to 220
    let mid = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: controls,
                                     storedTrackpadHeight: 0, dragStartTrackpadHeight: 320, dragDeltaY: 100)
    check(mid.trackpad == 220 && mid.picture == 600 && mid.verticalSpan == 320 && mid.isCustomized,
          "dragging down (+100) shrinks trackpad from 320 to 220 and grows picture to 600")

    // Dragging up (-50) from 150 grows trackpad to 200
    let up = P.resolvePortraitSplit(screenHeight: screenH, controlsHeight: controls,
                                    storedTrackpadHeight: 150, dragStartTrackpadHeight: 150, dragDeltaY: -50)
    check(up.trackpad == 200 && up.picture == 620,
          "dragging up (-50) grows trackpad from 150 to 200")

    // Commit clamps and snaps near default 320 back to 0 (unset)
    let committedSmall = P.committedTrackpadHeight(screenHeight: screenH, controlsHeight: controls,
                                                   dragStartTrackpadHeight: 320, dragDeltaY: 180)
    check(committedSmall == 140, "commit persists 140pt")

    let committedFloor = P.committedTrackpadHeight(screenHeight: screenH, controlsHeight: controls,
                                                   dragStartTrackpadHeight: 320, dragDeltaY: 500)
    check(committedFloor == 120, "commit clamps floor to 120pt")

    let committedSnap = P.committedTrackpadHeight(screenHeight: screenH, controlsHeight: controls,
                                                  dragStartTrackpadHeight: 200, dragDeltaY: -115)
    check(committedSnap == 0, "commit within 12pt of default snaps to 0 (unset)")
}

// 6. Floating keyboard button visibility, clamping & keyboard avoidance (R2, R5)
do {
    check(P.showsFloatingKeyboardButton(isPhoneArrangement: false, fold: .inferred, chromeHidden: true, keyboardShown: false,
                                        hardwareKeyboardAttached: false, overlayShown: false, tourActive: false,
                                        settingsOpen: false, revealActive: false),
          "floating button shows in iPad full screen when software keyboard is hidden")
    check(!P.showsFloatingKeyboardButton(isPhoneArrangement: false, fold: .known(nil), chromeHidden: true, keyboardShown: false,
                                         hardwareKeyboardAttached: false, overlayShown: false, tourActive: false,
                                         settingsOpen: false, revealActive: false),
          "floating button hidden on known foldable")
    check(!P.showsFloatingKeyboardButton(isPhoneArrangement: true, fold: .inferred, chromeHidden: true, keyboardShown: false,
                                         hardwareKeyboardAttached: false, overlayShown: false, tourActive: false,
                                         settingsOpen: false, revealActive: false),
          "floating button hidden on iPhone")
    check(!P.showsFloatingKeyboardButton(isPhoneArrangement: false, fold: .inferred, chromeHidden: true, keyboardShown: true,
                                         hardwareKeyboardAttached: false, overlayShown: false, tourActive: false,
                                         settingsOpen: false, revealActive: false),
          "floating button hidden while keyboard is shown")
    check(!P.showsFloatingKeyboardButton(isPhoneArrangement: false, fold: .inferred, chromeHidden: true, keyboardShown: false,
                                         hardwareKeyboardAttached: true, overlayShown: false, tourActive: false,
                                         settingsOpen: false, revealActive: false),
          "floating button hidden while hardware keyboard is attached")
    check(!P.showsFloatingKeyboardButton(isPhoneArrangement: false, fold: .inferred, chromeHidden: true, keyboardShown: false,
                                         hardwareKeyboardAttached: false, overlayShown: false, tourActive: false,
                                         settingsOpen: false, revealActive: true),
          "floating button hidden during left-edge reveal")

    let screen = CGSize(width: 820, height: 1180)
    let leftPt = P.clampedButtonCenter(xRatio: 0.0, yRatio: 0.5, in: screen,
                                       safeLeading: 0, safeTrailing: 0, safeTop: 0, safeBottom: 20)
    check(leftPt.x >= P.leftEdgeClearance + P.buttonSize / 2,
          "button clamped clear of left edge swipe band")

    let brPt = P.clampedButtonCenter(xRatio: 1.0, yRatio: 1.0, in: screen,
                                     safeLeading: 0, safeTrailing: 0, safeTop: 0, safeBottom: 0)
    check(brPt.x <= screen.width - P.edgeMargin - P.buttonSize / 2 && brPt.y <= screen.height - P.bottomCornerClearance - P.buttonSize / 2,
          "button clamped inside bottom-trailing clearance")

    let ratios = P.ratios(for: brPt, in: screen)
    check(ratios.x > 0 && ratios.x <= 1 && ratios.y > 0 && ratios.y <= 1, "ratios stay normalized in 0...1")

    // Floating keyboard overlapping the saved bottom-right dismiss button moves button temporarily clear of keyboard
    let floatingOverBR = CGRect(x: 490, y: 880, width: 320, height: 260)
    let avoided = P.avoidingKeyboard(center: brPt, keyboardLocalFrame: floatingOverBR, in: screen,
                                     safeLeading: 0, safeTrailing: 0, safeTop: 0, safeBottom: 0)
    let avoidedRect = CGRect(x: avoided.x - P.buttonSize / 2, y: avoided.y - P.buttonSize / 2,
                             width: P.buttonSize, height: P.buttonSize)
    check(!avoidedRect.intersects(floatingOverBR), "dismiss button temporarily avoids overlapping floating keyboard")
}

// 7. Unified auxiliary key bar placement, horizontal bounds (R1), narrow fallback (R3) & modifier lock carrier
do {
    let screen = CGSize(width: 820, height: 1180)
    let origin = CGPoint.zero
    let dockedKB = CGRect(x: 0, y: 820, width: 820, height: 360)
    let floatingKB = CGRect(x: 420, y: 780, width: 320, height: 260)
    let shiftedKB = CGRect(x: 100, y: 820, width: 820, height: 360)

    // Horizontally shifted keyboard is rejected as docked (R1)
    check(P.dockedKeyboardTop(keyboardWindowFrame: shiftedKB, screenWindowOrigin: origin, screenSize: screen) == nil,
          "horizontally shifted keyboard is not treated as docked")

    // Full screen + docked keyboard -> shows aux bar above keyboard, clear of left swipe band
    let fs = P.auxKeyBarPlacement(
        isPhoneArrangement: false, fold: .inferred, chromeHidden: true, isPortraitHalves: true,
        keyboardShown: true, hardwareKeyboardAttached: false, overlayShown: false,
        tourActive: false, settingsOpen: false, revealActive: false,
        screenSize: screen, screenWindowOrigin: origin, keyboardWindowFrame: dockedKB,
        portraitKeyRowBottomY: nil
    )
    check(fs != nil && fs!.frame.minX >= P.leftEdgeClearance && fs!.frame.maxY == dockedKB.minY - P.auxBarGapAboveKeyboard && fs!.includeArrows,
          "full screen docked keyboard places aux bar above keyboard with arrows and left clearance")

    // Medium narrow window (480pt) -> omits arrows so 7 caps stay >= 44pt
    let medium = CGSize(width: 480, height: 700)
    let mediumKB = CGRect(x: 0, y: 400, width: 480, height: 300)
    let fsMedium = P.auxKeyBarPlacement(
        isPhoneArrangement: false, fold: .inferred, chromeHidden: true, isPortraitHalves: false,
        keyboardShown: true, hardwareKeyboardAttached: false, overlayShown: false,
        tourActive: false, settingsOpen: false, revealActive: false,
        screenSize: medium, screenWindowOrigin: origin, keyboardWindowFrame: mediumKB,
        portraitKeyRowBottomY: nil
    )
    check(fsMedium != nil && !fsMedium!.includeArrows,
          "medium window (480pt) omits arrow keys to preserve touch target size")

    // Very narrow window (320pt) -> nil so full screen falls back to single dismiss button (R3)
    let veryNarrow = CGSize(width: 320, height: 700)
    let veryNarrowKB = CGRect(x: 0, y: 400, width: 320, height: 300)
    let fsVeryNarrow = P.auxKeyBarPlacement(
        isPhoneArrangement: false, fold: .inferred, chromeHidden: true, isPortraitHalves: false,
        keyboardShown: true, hardwareKeyboardAttached: false, overlayShown: false,
        tourActive: false, settingsOpen: false, revealActive: false,
        screenSize: veryNarrow, screenWindowOrigin: origin, keyboardWindowFrame: veryNarrowKB,
        portraitKeyRowBottomY: nil
    )
    check(fsVeryNarrow == nil, "very narrow window (320pt) defers to compact dismiss fallback instead of cramped caps")

    // Floating keyboard -> aux bar nil, dismiss fallback true in full screen
    let fl = P.auxKeyBarPlacement(
        isPhoneArrangement: false, fold: .inferred, chromeHidden: true, isPortraitHalves: true,
        keyboardShown: true, hardwareKeyboardAttached: false, overlayShown: false,
        tourActive: false, settingsOpen: false, revealActive: false,
        screenSize: screen, screenWindowOrigin: origin, keyboardWindowFrame: floatingKB,
        portraitKeyRowBottomY: nil
    )
    check(fl == nil, "floating keyboard does not place docked aux bar")
    check(P.showsKeyboardDismissFallback(isPhoneArrangement: false, fold: .inferred, chromeHidden: true, keyboardShown: true,
                                         hardwareKeyboardAttached: false, overlayShown: false, tourActive: false,
                                         settingsOpen: false, revealActive: false, auxBarShown: false),
          "floating keyboard in full screen shows compact dismiss fallback")

    // Known foldable -> aux bar and dismiss fallback both nil/false (R5)
    let foldFS = P.auxKeyBarPlacement(
        isPhoneArrangement: false, fold: .known(nil), chromeHidden: true, isPortraitHalves: true,
        keyboardShown: true, hardwareKeyboardAttached: false, overlayShown: false,
        tourActive: false, settingsOpen: false, revealActive: false,
        screenSize: screen, screenWindowOrigin: origin, keyboardWindowFrame: dockedKB,
        portraitKeyRowBottomY: nil
    )
    check(foldFS == nil, "known foldable does not show custom aux bar")

    // Portrait normal 50/50 where keyRowBottomY (738) is above keyboard top (820) -> no duplicate aux bar
    let noOverlap = P.auxKeyBarPlacement(
        isPhoneArrangement: false, fold: .inferred, chromeHidden: false, isPortraitHalves: true,
        keyboardShown: true, hardwareKeyboardAttached: false, overlayShown: false,
        tourActive: false, settingsOpen: false, revealActive: false,
        screenSize: screen, screenWindowOrigin: origin, keyboardWindowFrame: dockedKB,
        portraitKeyRowBottomY: 738
    )
    check(noOverlap == nil, "portrait 50/50 with unobstructed key row does not show duplicate aux bar")

    // Portrait shrunk trackpad where keyRowBottomY (1028) is covered by keyboard top (820) -> shows aux bar
    let overlap = P.auxKeyBarPlacement(
        isPhoneArrangement: false, fold: .inferred, chromeHidden: false, isPortraitHalves: true,
        keyboardShown: true, hardwareKeyboardAttached: false, overlayShown: false,
        tourActive: false, settingsOpen: false, revealActive: false,
        screenSize: screen, screenWindowOrigin: origin, keyboardWindowFrame: dockedKB,
        portraitKeyRowBottomY: 1028
    )
    check(overlap != nil && overlap!.frame.maxY == dockedKB.minY - P.auxBarGapAboveKeyboard,
          "portrait shrunk trackpad covered by keyboard shows aux bar above keyboard")

    // Landscape normal mode -> nil (TopBar already shows keyboard button)
    let landscapeNormal = P.auxKeyBarPlacement(
        isPhoneArrangement: false, fold: .inferred, chromeHidden: false, isPortraitHalves: false,
        keyboardShown: true, hardwareKeyboardAttached: false, overlayShown: false,
        tourActive: false, settingsOpen: false, revealActive: false,
        screenSize: CGSize(width: 1180, height: 820), screenWindowOrigin: origin,
        keyboardWindowFrame: CGRect(x: 0, y: 460, width: 1180, height: 360),
        portraitKeyRowBottomY: nil
    )
    check(landscapeNormal == nil, "landscape normal mode does not show aux bar")

    // Modifier carrier helper
    check(P.effectiveKeyRowOnScreen(upstreamKeyRowOnScreen: false, auxKeyBarShown: true),
          "aux bar activates modifier carrier in full screen / landscape")
    check(!P.effectiveKeyRowOnScreen(upstreamKeyRowOnScreen: false, auxKeyBarShown: false),
          "no key row and no aux bar keeps modifier carrier off")

    // Full screen exit keyboard restoration (prevents inversion)
    check(P.shouldRestoreKeyboardOnShowChrome(keyboardBeforeHide: true, touchedDuringFullScreen: false, keyboardCurrentlyShown: false),
          "untouched full screen restores previously open keyboard")
    check(!P.shouldRestoreKeyboardOnShowChrome(keyboardBeforeHide: true, touchedDuringFullScreen: true, keyboardCurrentlyShown: false),
          "closing keyboard in full screen does not auto-reopen on exit")
    check(!P.shouldRestoreKeyboardOnShowChrome(keyboardBeforeHide: true, touchedDuringFullScreen: false, keyboardCurrentlyShown: true),
          "already open keyboard is not toggled again on exit")
    check(!P.shouldRestoreKeyboardOnShowChrome(keyboardBeforeHide: false, touchedDuringFullScreen: true, keyboardCurrentlyShown: true),
          "keyboard opened in full screen stays untouched on exit")
}

if failures > 0 {
    fputs("custom-layout: \(failures) failed, \(passed) passed\n", stderr)
    exit(1)
}
print("custom-layout: \(passed) passed")
