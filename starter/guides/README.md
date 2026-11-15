# Starter guides

- `rules` - Starter: Refine your Rules
- `taste` - Starter: Set up a Taste folder
- `gmail` - Starter: Connect your email (Gmail)
- `slack` - Starter: Connect Slack
- `slack-files` - Starter: Send files to Slack
- `log` - Starter: Install /log session notes
- `calendar` - Starter: Connect Google Calendar
- `team-rules` - Starter: Add recommended team rules
- `first-task` - Starter: Write your first real task

How mgr uses them:
mgr runs a starter task itself, in its own chat with the user (teams never do, since they can't talk to the user), by reading `<slug>.md` and following its Steps.
It marks the Tasks.md line `[x]` only after the guide's Verify step passes, or `[-]` if the user skips it.
`boss starter` lists the tasks and bundled skills; `boss starter add-tasks` adds missing lines; skills are installed only after the user says yes.
