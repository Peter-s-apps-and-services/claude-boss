import Testing
@testable import BossCore

@Test func vaultChangeMatchesTasksAndLogsOnly() {
    #expect(vaultChange(["/private/tmp/v/Tasks.md"]) == VaultChange(tasks: true))
    #expect(vaultChange(["/v/Logs/team-a.md", "/v/Logs"]) == VaultChange(logs: true))
    #expect(vaultChange(["/v/state.json", "/v/Rules.md", "/v/MyTasks.md.tmp"]) == VaultChange())
    #expect(vaultChange([]) == VaultChange())
}
