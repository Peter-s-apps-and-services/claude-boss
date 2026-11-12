import Testing
@testable import BossCore

@Suite struct PaneWidthTests {
    @Test func clamp() {
        #expect(ManagerWidth.clamp(0, window: 1500) == 460)
        #expect(ManagerWidth.clamp(.nan, window: 1500) == 460)
        #expect(ManagerWidth.clamp(100, window: 1500) == 280)
        #expect(ManagerWidth.clamp(400, window: 1500) == 400)
        #expect(ManagerWidth.clamp(5000, window: 1500) == 900)
        #expect(ManagerWidth.clamp(500, window: 300) == 280)
    }
}
