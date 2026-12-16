import XCTest
@testable import WeatherCore

final class WindowGeometryTests: XCTestCase {
    func testForegroundWindowSplitsRearTopIntoLocalIntervals() {
        let surfaces = visibleTopSegments(for: [
            WindowGeometry(id: 1, x: 150, y: 20, width: 100, height: 150),
            WindowGeometry(id: 2, x: 100, y: 100, width: 300, height: 200)
        ])
        XCTAssertEqual(surfaces.map(\.id), [1, 2])
        XCTAssertEqual(surfaces[1].segments, [
            SurfaceSegment(minX: 0, maxX: 50),
            SurfaceSegment(minX: 150, maxX: 300)
        ])
        XCTAssertEqual(surfaces[1].x, 100)
        XCTAssertEqual(surfaces[1].y, 100)
    }

    func testFullOcclusionRetainsSurfaceWithNoVisibleSegments() {
        let surfaces = visibleTopSegments(for: [
            WindowGeometry(id: 1, x: -100, y: 0, width: 500, height: 300),
            WindowGeometry(id: 2, x: 0, y: 100, width: 200, height: 150)
        ])
        XCTAssertEqual(surfaces.count, 2)
        XCTAssertEqual(surfaces[1].segments, [])
    }

    func testMultipleOverlappingOccludersAreSubtractedOnce() {
        let surfaces = visibleTopSegments(for: [
            WindowGeometry(id: 1, x: 20, y: 0, width: 80, height: 300),
            WindowGeometry(id: 2, x: 80, y: 10, width: 90, height: 300),
            WindowGeometry(id: 3, x: 0, y: 100, width: 200, height: 150)
        ])
        XCTAssertEqual(surfaces[2].segments, [
            SurfaceSegment(minX: 0, maxX: 20),
            SurfaceSegment(minX: 170, maxX: 200)
        ])
    }

    func testForegroundBelowRearTopDoesNotHideIt() {
        let surfaces = visibleTopSegments(for: [
            WindowGeometry(id: 1, x: 0, y: 110, width: 300, height: 100),
            WindowGeometry(id: 2, x: 0, y: 100, width: 300, height: 200)
        ])
        XCTAssertEqual(surfaces[1].segments, [SurfaceSegment(minX: 0, maxX: 300)])
    }

    func testTouchingBottomAndSideEdgesRemainVisible() {
        let surfaces = visibleTopSegments(for: [
            WindowGeometry(id: 1, x: 100, y: 0, width: 100, height: 100),
            WindowGeometry(id: 2, x: 200, y: 0, width: 100, height: 200),
            WindowGeometry(id: 3, x: 0, y: 100, width: 200, height: 200)
        ])
        XCTAssertEqual(surfaces[2].segments, [SurfaceSegment(minX: 0, maxX: 200)])
    }

    func testEqualTopEdgesRespectFrontToBackOrdering() {
        let surfaces = visibleTopSegments(for: [
            WindowGeometry(id: 1, x: 50, y: 100, width: 50, height: 200),
            WindowGeometry(id: 2, x: 0, y: 100, width: 200, height: 200)
        ])
        XCTAssertEqual(surfaces[1].segments, [
            SurfaceSegment(minX: 0, maxX: 50),
            SurfaceSegment(minX: 100, maxX: 200)
        ])
    }

    func testInvalidBoundsAreNotSurfacesOrOccluders() {
        let surfaces = visibleTopSegments(for: [
            WindowGeometry(id: 1, x: .nan, y: 0, width: 200, height: 200),
            WindowGeometry(id: 2, x: 0, y: 0, width: 0, height: 200),
            WindowGeometry(id: 3, x: 0, y: 0, width: 200, height: -.infinity),
            WindowGeometry(id: 4, x: 0, y: 0, width: 200, height: 100),
            WindowGeometry(id: 5, x: 0, y: 100, width: 200, height: 200)
        ])
        XCTAssertEqual(surfaces.map(\.id), [4, 5])
        XCTAssertEqual(surfaces[1].segments, [SurfaceSegment(minX: 0, maxX: 200)])
    }

    func testRainReachesRearWindowInsideRoundedForegroundCutout() throws {
        let front = WindowGeometry(id: 1, x: 40, y: 100, width: 160, height: 120, cornerRadius: 16)
        let rear = WindowGeometry(id: 2, x: 0, y: 101, width: 300, height: 120, cornerRadius: 16)
        let simulation = WeatherSimulation(width: 360, height: 300)
        simulation.setSurfaces(visibleTopSegments(for: [front, rear]))

        for x in [41.0, 199.0] {
            let hit = try XCTUnwrap(simulation.firstCollision(fromX: x, y: 90, toX: x, y: 103))
            XCTAssertEqual(simulation.piles[hit.pileIndex].surfaceID, rear.id)
            XCTAssertEqual(hit.y, rear.y, accuracy: 0.0001)
        }
        let blocked = try XCTUnwrap(simulation.firstCollision(fromX: 100, y: 90, toX: 100, y: 103))
        XCTAssertEqual(simulation.piles[blocked.pileIndex].surfaceID, front.id)
        XCTAssertNil(simulation.firstCollision(fromX: 100, y: 100.5, toX: 100, y: 110))
    }

    func testForegroundBelowRearTopCanMaskItsDippedCorners() {
        let front = WindowGeometry(id: 1, x: 0, y: 108, width: 200, height: 100)
        let rear = WindowGeometry(id: 2, x: 0, y: 100, width: 200, height: 150, cornerRadius: 16)
        let segments = visibleTopSegments(for: [front, rear])[1].segments
        XCTAssertEqual(segments.count, 1)
        XCTAssertGreaterThan(segments[0].minX, 2)
        XCTAssertLessThan(segments[0].minX, 4)
        XCTAssertEqual(200 - segments[0].maxX, segments[0].minX, accuracy: 0.0001)
    }

    func testRoundedBottomCornersLeavePartOfRearTopExposed() {
        let front = WindowGeometry(id: 1, x: 40, y: 20, width: 160, height: 80, cornerRadius: 16)
        let rear = WindowGeometry(id: 2, x: 0, y: 99, width: 260, height: 120)
        let segments = visibleTopSegments(for: [front, rear])[1].segments
        XCTAssertEqual(segments.count, 2)
        XCTAssertGreaterThan(segments[0].maxX, 41)
        XCTAssertLessThan(segments[1].minX, 199)
        XCTAssertFalse(segments.contains { $0.minX <= 100 && 100 <= $0.maxX })
    }

    func testCoincidentRoundedEdgesRemainFullyCovered() {
        let foreground = WindowGeometry(id: 1, x: 3, y: 100, width: 173, height: 177, cornerRadius: 16)
        var rear = foreground
        rear.id = 2
        XCTAssertEqual(visibleTopSegments(for: [foreground, rear])[1].segments, [])
    }
}
