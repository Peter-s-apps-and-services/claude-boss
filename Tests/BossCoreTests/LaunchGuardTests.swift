import Testing
@testable import BossCore

@Test func appLaunchRefusesCliEnvAndUnisolatedDevBuilds() {
    let app = "/Users/sam/Applications/Claude Boss.app/Contents/MacOS/ClaudeBoss"
    let dev = "/Users/sam/Local Dev/claude-boss/.build/debug/ClaudeBoss"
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

@Test func testDriveOnlyInTestInstances() {
    let vault = ["BOSS_VAULT": "/tmp/v"]
    #expect(testDriveEnabled(env: vault, bundleID: "com.peterv.claudeboss.test"))
    #expect(testDriveEnabled(env: vault, bundleID: nil))   // dev binary from .build (needs BOSS_VAULT to start)
    // Alex's apps: no BOSS_VAULT, and even with one a shipping id never gets the drive actions.
    #expect(!testDriveEnabled(env: [:], bundleID: "com.peterv.claudeboss"))
    #expect(!testDriveEnabled(env: [:], bundleID: "com.peterv.claudeboss.test"))
    #expect(!testDriveEnabled(env: vault, bundleID: "com.peterv.claudeboss"))
    #expect(!testDriveEnabled(env: vault, bundleID: "com.peterv.claudeboss.home"))
}

@Test func testUpdateRepoNeedsVaultAndFakeHome() {
    let repo = ["BOSS_TEST_UPDATE_REPO": "/tmp/s/upd/repo"]
    #expect(testUpdateRepo(env: repo.merging(["BOSS_VAULT": "/v", "CFFIXED_USER_HOME": "/h"]) { a, _ in a }) == "/tmp/s/upd/repo")
    // Without the fake home, install.sh would install into /Applications: never.
    #expect(testUpdateRepo(env: repo.merging(["BOSS_VAULT": "/v"]) { a, _ in a }) == nil)
    #expect(testUpdateRepo(env: repo) == nil)
}
