# Slack send-file: one-time setup (~3 minutes)

The app has no bot. It only gives you a user token, so files post as you.

1. Open https://api.slack.com/apps and click **Create New App** > **From a manifest**.
2. Pick your workspace, click **Next**.
3. Choose the **YAML** tab, delete what's there, paste the manifest below, click **Next** > **Create**.
4. In the left menu open **Install App** and click **Install to <your workspace>** > **Allow**.
   If it says **Request to Install** instead, the workspace needs admin approval: send the request and ask your Slack admin to approve it.
5. Still on **Install App**, copy the **User OAuth Token** (starts with `xoxp-`).
6. In a terminal (zsh), run this. It asks for the token and doesn't echo it:
   ```bash
   D="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/automation/slack-send-file" && mkdir -p "$D" && read -rs "T?Paste xoxp token: " && (umask 077; printf 'SLACK_USER_TOKEN=%s\n' "$T" > "$D/.env") && chmod 600 "$D/.env" && unset T && echo saved
   ```
7. Tell Claude "token added". Claude then sends one tiny test file to your own DM.

## Manifest

```yaml
display_information:
  name: Claude File Sender
  description: Lets Claude Code send files as you
oauth_config:
  scopes:
    user:
      - files:write
      - files:read
      - chat:write
      - im:write
      - users:read
      - users:read.email
settings:
  org_deploy_enabled: false
  socket_mode_enabled: false
  token_rotation_enabled: false
```

Why each scope: `files:write` uploads, `files:read` gets the permalink, `chat:write` posts the comment, `im:write` opens a DM, `users:read` and `users:read.email` look up a person by name or email.

To revoke: on the app's page, **Install App** > **Revoke tokens**, or delete the app.
