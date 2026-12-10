import CoreGraphics
import XCTest

@testable import SlotsKit

final class PaletteLayoutTests: XCTestCase {
    private let stack = PaletteStack()
    private var centre: CGPoint { stack.centre }

    private let panelSize = CGSize(width: 672, height: 518)
    private let menuBar: CGFloat = 25

    private func expectedPanelFrame(on screen: PaletteScreen) -> CGRect {
        CGRect(
            x: (screen.frame.width - panelSize.width) / 2,
            y: menuBar + ((screen.visible.height - panelSize.height) / 2).rounded(.up),
            width: panelSize.width,
            height: panelSize.height
        )
    }

    func testPanelIsCentredOnTheVisibleArea() {
        let screen = PaletteScreen(
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visible: CGRect(x: 0, y: 0, width: 1920, height: 1055)
        )
        XCTAssertEqual(PaletteLayout.panelFrame(on: screen), expectedPanelFrame(on: screen))
        XCTAssertEqual(PaletteLayout.panelFrame(on: screen), CGRect(x: 624, y: 294, width: 672, height: 518))
    }

    func testPanelFollowsTheVisibleAreaOfASecondScreen() {
        let screen = PaletteScreen(
            frame: CGRect(x: 1920, y: 0, width: 1280, height: 800),
            visible: CGRect(x: 1920, y: 0, width: 1280, height: 775)
        )
        let panel = PaletteLayout.panelFrame(on: screen)
        XCTAssertEqual(panel, expectedPanelFrame(on: screen))
        XCTAssertEqual(panel.minY, 154)
    }

    func testPanelOpensOnTheScreenUnderThePoint() {
        let screens = [
            CGRect(x: 0, y: 0, width: 1920, height: 1080),
            CGRect(x: 1920, y: 0, width: 1280, height: 800),
        ]
        XCTAssertEqual(PaletteLayout.screenIndex(containing: CGPoint(x: 100, y: 100), screens: screens), 0)
        XCTAssertEqual(PaletteLayout.screenIndex(containing: CGPoint(x: 2500, y: 700), screens: screens), 1)
        XCTAssertEqual(PaletteLayout.screenIndex(containing: CGPoint(x: 2500, y: 795), screens: screens), 1)
    }

    func testAPointBetweenDisplaysOpensOnTheNearestOne() {
        let screens = [
            CGRect(x: 0, y: 0, width: 1920, height: 1080),
            CGRect(x: 2120, y: 0, width: 1280, height: 800),
        ]
        XCTAssertEqual(PaletteLayout.screenIndex(containing: CGPoint(x: 2060, y: 100), screens: screens), 1)
        XCTAssertEqual(PaletteLayout.screenIndex(containing: CGPoint(x: 1960, y: 100), screens: screens), 0)
        XCTAssertNil(PaletteLayout.screenIndex(containing: .zero, screens: []))
    }

    func testEachStepAwayIsFourteenPercentSmaller() {
        XCTAssertEqual(stack.size(at: 0), CGSize(width: 172, height: 112))
        XCTAssertEqual(stack.size(at: 1).width, 147.92, accuracy: 0.001)
        XCTAssertEqual(stack.size(at: 1).height, 96.32, accuracy: 0.001)
        XCTAssertEqual(stack.size(at: 2).width, 127.2112, accuracy: 0.001)
        XCTAssertEqual(stack.size(at: -3), stack.size(at: 3))
    }

    func testTheSelectionIsCentredAndTheStackIsFlat() {
        XCTAssertEqual(stack.frame(at: 0), CGRect(x: 28, y: 198, width: 172, height: 112))
        XCTAssertEqual(stack.frame(at: 0).midX, centre.x)
        XCTAssertEqual(stack.frame(at: 0).midY, centre.y)
        for distance in -3...3 {
            XCTAssertEqual(stack.frame(at: distance).midX, centre.x, accuracy: 0.001)
        }
    }

    func testEachStepClearsHalfOfTheCardInFrontOfIt() {
        XCTAssertEqual(stack.frame(at: 1).midY, centre.y + 56, accuracy: 0.001)
        XCTAssertEqual(stack.frame(at: 2).midY, centre.y + 104.16, accuracy: 0.001)
        XCTAssertEqual(stack.frame(at: -1).midY, centre.y - 56, accuracy: 0.001)
    }

    func testTheStackDrawsThreeOnEachSideFarthestFirst() {
        XCTAssertEqual(stack.drawOrder(above: 3, below: 3), [-3, 3, -2, 2, -1, 1, 0])
        XCTAssertEqual(stack.drawOrder(above: 0, below: 0), [0])
        XCTAssertEqual(stack.drawOrder(above: 0, below: 1), [1, 0])
        XCTAssertEqual(stack.drawOrder(above: 1, below: 0), [-1, 0])
        XCTAssertEqual(stack.drawOrder(above: 5, below: 9), [-3, 3, -2, 2, -1, 1, 0])
    }

    func testTheBroughtForwardCardIsDrawnOverEveryCard() {
        XCTAssertEqual(stack.drawOrder(above: 3, below: 3, hovered: 2), [-3, -2, -1, 0, 1, 3, 2])
        XCTAssertEqual(stack.drawOrder(above: 3, below: 3, hovered: -1), [3, 2, -3, 1, -2, 0, -1])
    }

    func testThePointerOverTheSelectedCardAsksForTheRestingLayering() {
        XCTAssertEqual(stack.drawOrder(above: 3, below: 3, hovered: 0), [-3, 3, -2, 2, -1, 1, 0])
    }

    func testTheStackIsLayeredByDistanceFromTheBroughtForwardCard() {
        for hovered in -3...3 {
            let order = stack.drawOrder(above: 3, below: 3, hovered: hovered)
            let distances = order.map { abs($0 - hovered) }
            XCTAssertEqual(distances, distances.sorted(by: >), "hovered \(hovered)")
            XCTAssertEqual(order.last, hovered)
            XCTAssertEqual(Set(order), Set(-3...3))
        }
    }

    func testTheSideThatEndsKeepsTheLayeringToWhatIsThere() {
        XCTAssertEqual(stack.drawOrder(above: 0, below: 2, hovered: 2), [0, 1, 2])
        XCTAssertEqual(stack.drawOrder(above: 1, below: 3, hovered: 3), [-1, 0, 1, 2, 3])
    }

    func testTheStackDrawsEachVisibleShotOnceByItsDistance() {
        let cards = stack.cards(selected: 4, count: 9)
        XCTAssertEqual(cards.map(\.index), [1, 7, 2, 6, 3, 5, 4])
        XCTAssertEqual(cards.map(\.distance), [-3, 3, -2, 2, -1, 1, 0])
        XCTAssertEqual(Set(cards.map(\.index)).count, cards.count)
    }

    func testTheCardsStopAtTheEndsOfTheSlot() {
        XCTAssertEqual(stack.cards(selected: 0, count: 2).map(\.index), [1, 0])
        XCTAssertEqual(stack.cards(selected: 0, count: 1).map(\.index), [0])
        XCTAssertTrue(stack.cards(selected: 0, count: 0).isEmpty)
    }

    func testABroughtForwardCardIsStillOneCardAndComesLast() {
        let cards = stack.cards(selected: 5, count: 9, hovered: 2)
        XCTAssertEqual(cards.map(\.index), [2, 3, 4, 5, 6, 8, 7])
        XCTAssertEqual(cards.last?.distance, 2)
    }

    func testAHoverTheStackNoLongerDrawsIsNoHover() {
        XCTAssertEqual(stack.cards(selected: 0, count: 2, hovered: 2).map(\.index), [1, 0])
        XCTAssertEqual(stack.cards(selected: 1, count: 3, hovered: -2).map(\.index), [0, 2, 1])
        XCTAssertTrue(stack.cards(selected: 0, count: 0, hovered: 2).isEmpty)
    }

    func testAClickOnTheMenuBarIconIsLeftToToggleThePalette() {
        let panel = CGRect(x: 300, y: 200, width: 672, height: 518)
        let icon = CGRect(x: 1000, y: 1030, width: 30, height: 24)
        XCTAssertFalse(
            PaletteLayout.clickCloses(at: CGPoint(x: 1010, y: 1040), panel: panel, icon: icon)
        )
        XCTAssertTrue(
            PaletteLayout.clickCloses(at: CGPoint(x: 3000, y: 1040), panel: panel, icon: icon)
        )
    }

    func testAClickOnThePanelItselfKeepsIt() {
        let panel = CGRect(x: 300, y: 200, width: 672, height: 518)
        XCTAssertFalse(
            PaletteLayout.clickCloses(at: CGPoint(x: 400, y: 300), panel: panel, icon: nil)
        )
    }

    func testAClickAnywhereElseClosesIt() {
        let panel = CGRect(x: 300, y: 200, width: 672, height: 518)
        let icon = CGRect(x: 1000, y: 1030, width: 30, height: 24)
        XCTAssertTrue(PaletteLayout.clickCloses(at: CGPoint(x: 50, y: 100), panel: panel, icon: icon))
        XCTAssertTrue(PaletteLayout.clickCloses(at: CGPoint(x: 310, y: 100), panel: panel, icon: nil))
    }

    func testAPointIsOverTheCardWhoseBandItIsIn() {
        let above = stack.frame(at: -1)
        XCTAssertEqual(stack.distance(at: CGPoint(x: centre.x, y: above.minY + 5), above: 3, below: 3), -1)
        XCTAssertEqual(stack.distance(at: CGPoint(x: centre.x, y: centre.y), above: 3, below: 3), 0)
        let below = stack.frame(at: 2)
        XCTAssertEqual(stack.distance(at: CGPoint(x: centre.x, y: below.maxY - 5), above: 3, below: 3), 2)
        XCTAssertEqual(stack.distance(at: CGPoint(x: centre.x, y: stack.frame(at: -3).minY + 2), above: 3, below: 3), -3)
    }

    func testAPointBehindTheCardInFrontBelongsToTheCardInFront() {
        let point = CGPoint(x: centre.x, y: stack.frame(at: 0).minY + 6)
        XCTAssertTrue(stack.frame(at: 0).contains(point))
        XCTAssertEqual(stack.distance(at: point, above: 3, below: 3), 0)
        let behind = CGPoint(x: centre.x, y: stack.frame(at: -1).minY + 5)
        XCTAssertTrue(stack.frame(at: -2).contains(behind))
        XCTAssertEqual(stack.distance(at: behind, above: 3, below: 3), -1)
    }

    func testAshotsThatIsNotThereIsNotHovered() {
        let point = CGPoint(x: centre.x, y: stack.frame(at: -2).minY + 2)
        XCTAssertNil(stack.distance(at: point, above: 1, below: 1))
    }

    func testAPointPastTheOutermostCardIsOverNothing() {
        let outside = CGPoint(x: centre.x, y: stack.frame(at: -3).minY - 40)
        XCTAssertNil(stack.distance(at: outside, above: 3, below: 3))
        XCTAssertNil(stack.distance(at: CGPoint(x: 300, y: centre.y), above: 3, below: 3))
    }

    func testATrackpadStepIsTwentyFourPoints() {
        var scrolling = PaletteScrolling()
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 12, precise: true), 0)
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 12, precise: true), -1)
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 48, precise: true), -2)
    }

    func testAWheelNotchIsOneStepHoweverCoarse() {
        var scrolling = PaletteScrolling()
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 1, precise: false), -1)
        XCTAssertEqual(scrolling.selectionSteps(deltaY: -3, precise: false), 1)
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 0, precise: false), 0)
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 0, precise: true), 0)
    }

    func testLeftoverTravelIsSpentOnTheNextScroll() {
        var scrolling = PaletteScrolling()
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 30, precise: true), -1)
        XCTAssertEqual(scrolling.travelled, 6, accuracy: 0.001)
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 18, precise: true), -1)
        XCTAssertEqual(scrolling.travelled, 0, accuracy: 0.001)
    }

    func testTurningAroundDropsTheTravelSoFar() {
        var scrolling = PaletteScrolling()
        XCTAssertEqual(scrolling.selectionSteps(deltaY: 20, precise: true), 0)
        XCTAssertEqual(scrolling.selectionSteps(deltaY: -5, precise: true), 0)
        XCTAssertEqual(scrolling.travelled, -5, accuracy: 0.001)
    }

    func testTheBannerTakesItsOwnRowAboveTheChips() {
        let banner = PaletteLayout.bannerFrame
        XCTAssertEqual(banner, CGRect(x: 16, y: 16, width: 640, height: 24))
        let chips = PaletteLayout.chipsFrame(showingBanner: true)
        XCTAssertEqual(chips.minY, 16 + 24 + 12)
        XCTAssertEqual(PaletteLayout.bodyFrame(showingBanner: true).minY, chips.maxY + 12)
        XCTAssertEqual(
            PaletteLayout.stackFrame(showingBanner: true).minY,
            PaletteLayout.stackFrame().minY + 36
        )
        XCTAssertEqual(
            PaletteLayout.commentFrame(showingBanner: true).minY,
            PaletteLayout.commentFrame().minY + 36
        )
    }

    func testTheStackFollowsTheBannerLikeEveryOtherRow() {
        let bare = PaletteStack()
        let withBanner = PaletteStack(showingBanner: true)
        XCTAssertEqual(bare.centre, PaletteLayout.stackCentre(showingBanner: false))
        XCTAssertEqual(withBanner.centre, PaletteLayout.stackCentre(showingBanner: true))
        XCTAssertEqual(withBanner.centre.y, bare.centre.y + 36)
        for distance in -PaletteStack.reach...PaletteStack.reach {
            XCTAssertTrue(
                PaletteLayout.stackFrame().contains(bare.frame(at: distance)),
                "distance \(distance)"
            )
            XCTAssertTrue(
                PaletteLayout.stackFrame(showingBanner: true).contains(withBanner.frame(at: distance)),
                "distance \(distance)"
            )
            let point = CGPoint(
                x: withBanner.centre.x,
                y: distance < 0 ? withBanner.frame(at: distance).minY + 1
                    : distance > 0 ? withBanner.frame(at: distance).maxY - 1
                    : withBanner.centre.y
            )
            XCTAssertEqual(withBanner.distance(at: point, above: 3, below: 3), distance)
        }
    }

    func testThePanelGrowsByTheBannerAndStaysCentred() {
        let screen = PaletteScreen(
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visible: CGRect(x: 0, y: 0, width: 1920, height: 1055)
        )
        XCTAssertEqual(PaletteLayout.size(showingBanner: true), CGSize(width: 672, height: 554))
        let panel = PaletteLayout.panelFrame(on: screen, showingBanner: true)
        XCTAssertEqual(panel, CGRect(x: 624, y: 25 + 251, width: 672, height: 554))
        XCTAssertEqual(PaletteLayout.footerFrame(showingBanner: true).maxY, panel.height - 16)
    }

    func testADropOnTheSelectedCardLandsWhereTheSelectionIs() {
        XCTAssertEqual(stack.dropIndex(at: CGPoint(x: centre.x, y: centre.y), selected: 2, count: 5), 2)
    }

    func testADropOneCardAwayLandsOneShotAway() {
        let step = stack.frame(at: 1).midY - stack.frame(at: 0).midY
        XCTAssertEqual(stack.dropIndex(at: CGPoint(x: centre.x, y: centre.y + step), selected: 2, count: 5), 3)
        XCTAssertEqual(stack.dropIndex(at: CGPoint(x: centre.x, y: centre.y - step), selected: 2, count: 5), 1)
    }

    func testADropPastTheEndOfTheColumnReachesTheLastShot() {
        XCTAssertEqual(stack.dropIndex(at: CGPoint(x: centre.x, y: centre.y + 5_000), selected: 0, count: 5), 4)
        XCTAssertEqual(stack.dropIndex(at: CGPoint(x: centre.x, y: centre.y - 5_000), selected: 4, count: 5), 0)
    }

    func testADropCannotLeaveTheSlot() {
        XCTAssertEqual(stack.dropIndex(at: CGPoint(x: centre.x, y: centre.y + 400), selected: 0, count: 1), 0)
    }

    func testADropOverAChipMeansThatSlot() {
        let chip = PaletteLayout.chipFrame(4)
        XCTAssertEqual(
            PaletteLayout.dropSpot(
                at: CGPoint(x: chip.midX, y: chip.midY),
                stack: stack,
                selected: 1,
                count: 3,
                draggedSlot: 1
            ),
            .chip(4)
        )
    }

    func testADropOverTheChipOfTheShotSOwnSlotMeansNothing() {
        let chip = PaletteLayout.chipFrame(4)
        XCTAssertNil(
            PaletteLayout.dropSpot(
                at: CGPoint(x: chip.midX, y: chip.midY),
                stack: stack,
                selected: 1,
                count: 3,
                draggedSlot: 4
            )
        )
    }

    func testADropOverTheStackMeansTheShotItsCardIsAt() {
        XCTAssertEqual(
            PaletteLayout.dropSpot(
                at: CGPoint(x: centre.x, y: centre.y),
                stack: stack,
                selected: 1,
                count: 3,
                draggedSlot: 1
            ),
            .stack(1)
        )
    }

    func testADropElsewhereInThePanelMeansNothing() {
        let point = CGPoint(
            x: PaletteLayout.size.width - PaletteLayout.padding - 4,
            y: PaletteLayout.chipsFrame().maxY + 2
        )
        XCTAssertNil(
            PaletteLayout.dropSpot(at: point, stack: stack, selected: 0, count: 1, draggedSlot: 1)
        )
    }

    func testTheFittedImageSitsCentredInsideTheLargeView() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 300)
        XCTAssertEqual(
            PaletteLayout.fitted(CGSize(width: 800, height: 300), in: rect),
            CGRect(x: 0, y: 75, width: 400, height: 150)
        )
    }

    func testAnImageWithNoSizeFillsTheLargeView() {
        let rect = PaletteLayout.largeImageFrame()
        XCTAssertEqual(PaletteLayout.fitted(.zero, in: rect), rect)
    }
}
