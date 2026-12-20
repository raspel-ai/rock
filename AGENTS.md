# Surik installer
Read TZ-0.4.md and TECHNICAL-SPECIFICATION-1.0.md first.
Deliver Bash installer for clean Debian 12 amd64 first; Jitsi is a separate milestone.
Preserve existing unrelated services; detect conflicts and stop. No apt upgrade, purge or autoremove. Never expose secrets. Require explicit confirmation before changes. Use validated inputs, strict shell, quoted expansions, no eval. Never claim successful deployment without service and client tests. Run bash -n and ShellCheck where available. Do not access production servers. Keep documentation minimal. Do not commit unless requested.
