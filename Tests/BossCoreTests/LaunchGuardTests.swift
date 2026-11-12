import Testing
@testable import BossCore

@Test func appLaunchRefusesCliEnvAndUnisolatedDevBuilds() {
    let app = "/Users/p/Applications/Claude Boss.app/Contents/MacOS/ClaudeBoss"
    let dev = "/Users/p/Local Dev/claude-boss/.build/debug/ClaudeBoss"
    let scratch = ["BOSS_VAULT": "/tmp/v", "CFFIXED_USER_HOME": "/tmp/h"]
    #expect(appLaunchRefusal(env: [:], executable: app) == nil)
    #expect(appLaunchRefusal(env: ["BOSS_VAULT": "/tmp/v"], executable: app) == nil)
    #expect(appLaunchRefusal(env: scratch, executable: dev) == nil)
    // `ClaudeBoss ask-run ...` without `cli`, from inside a manager session.
    #expect(appLaunchRefusal(env: ["BOSS_PORT": "1"], executable: app) != nil)
    #expect(appLaunchRefusal(env: scratch.merging(["BOSS_TOKEN": "t"]) { a, _ in a }, executable: dev) != nil)
    // Dev build missing either half of the isolation.
    #expect(appLaunchRefusal(env: [:], executable: dev) != nil)
    #expect(appLaunchRefusal(env: ["BOSS_VAULT": "/tmp/v"], executable: dev) != nil)
    #expect(appLaunchRefusal(env: ["CFFIXED_USER_HOME": "/tmp/h"], executable: dev) != nil)
}

@Test func testInstanceNeverRunsUnderAShippingBundleID() {
    let app = "/tmp/scratch/test.app/Contents/MacOS/ClaudeBoss"
    let vault = ["BOSS_VAULT": "/tmp/v", "CFFIXED_USER_HOME": "/tmp/h"]
    // Under the real ids it would read and write the real app's UserDefaults.
    #expect(appLaunchRefusal(env: vault, executable: app, bundleID: "com.peterv.claudeboss") != nil)
    #expect(appLaunchRefusal(env: vault, executable: app, bundleID: "com.peterv.claudeboss.home") != nil)
    // Its own id, or a bare dev binary (no bundle id), is fine; the real app without BOSS_VAULT too.
    #expect(appLaunchRefusal(env: vault, executable: app, bundleID: "com.peterv.claudeboss.test") == nil)
    #expect(appLaunchRefusal(env: vault, executable: app, bundleID: nil) == nil)
    #expect(appLaunchRefusal(env: [:], executable: app, bundleID: "com.peterv.claudeboss") == nil)
}
