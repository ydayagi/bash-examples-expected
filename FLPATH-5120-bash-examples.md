# FLPATH-5120 — The bash-examples repository

## Flows

`bash-examples` is the evaluation input for the Bash pipeline. One script per node; an arrow means the script sources or calls the other. Nodes with no arrows are self-contained roots, each a single-script flow:

```mermaid
flowchart TD
    CRON["cron/db-backup.cron"] -->|"external caller"| DBBACKUP["backup/db-backup.sh"]

    subgraph SHARED["Sourced files"]
        COMMON["lib/common.sh"]
        APPENV["config/app.env"]
    end

    DBBACKUP --> COMMON
    DBBACKUP --> APPENV
    DEPLOY["deploy/deploy-app.sh"] --> COMMON
    DEPLOY --> APPENV
    HEALTH["healthcheck/app-healthcheck.sh"] --> COMMON
    HEALTH --> APPENV
    CLEANUP["maintenance/cleanup.sh"] --> COMMON
    CLEANUP --> APPENV
    WATCHDOG["monitoring/service-watchdog.sh"] --> COMMON
    WATCHDOG --> APPENV
    SITES["sites/configure-sites.sh"] --> COMMON
    SITES --> APPENV
    USERS["users/manage-users.sh"] --> COMMON
    USERS --> APPENV
    USERSCSV["users/users.csv"] -.->|"read as argument"| USERS

    ROTATE["backup/rotate-snapshots.sh"]
    WIZARD["bootstrap/setup-wizard.sh"]
    INITDB["db/init-database.sh"]
    PUSH["deploy/push-artifacts.sh"]
    RELEASE["deploy/release.sh"]
    WAITSTEP["deploy/wait-for-step.sh"]
    REMOTE["deploy/run-remote.sh"]
    HUNG["maintenance/restart-hung-workers.sh"]
    INSPECT["maintenance/inspect-config.sh"]
    LOGS["monitoring/analyze-logs.sh"]
    METRICS["monitoring/collect-metrics.sh"]
    REPO["packages/install-repo.sh"]
    CERTS["ssl/renew-certs.sh"]
    VPN["vpn/vpn-install-wizard.sh"]
```

## Bash features covered

1. trap EXIT (cleanup handlers)
2. trap ERR (rollback on failure)
3. trap INT / TERM (signal handling with exit codes 130/143)
4. trap '' INT — ignore a signal, and trap - SIGNAL — reset to default
5. set -E (errtrace) with FUNCNAME / BASH_LINENO / BASH_SOURCE stack traces
6. background jobs (&)
7. wait for a specific child (wait "$pid", with the 127 already-reaped case)
8. wait -n (unblock on the first finished job)
9. polling a foreign process with kill -0 and a timeout
10. killing child processes on failure or interrupt
11. flock file locking (non-blocking)
12. bounded worker pool via mkfifo + exec 3<> + read -u 3
13. mktemp files and directories with trap cleanup
14. atomic file writes (same-filesystem temp, chmod/chown --reference, cmp, mv)
15. associative arrays (declare -A), lookup with default, iteration over keys
16. indexed arrays as command options ("${arr[@]}")
17. namerefs (local -n)
18. variable indirection (${!var})
19. dynamic variable names (PROFILE_${profile^^}_PACKAGES)
20. printf -v / declare -g (parsing a config without source or eval)
21. for / while / until loops
22. C-style arithmetic for ((...))
23. if / elif / else and case dispatch
24. brace expansion ({1..30})
25. while-read loops over files (IFS=, read), including the missing-trailing-newline guard
26. mapfile (line mode and -d '' null-delimited mode) fed by process substitution < <(...)
27. getopts, and manual long-option parsing (while + case + shift)
28. select menus
29. arithmetic expansion $((...)), including bitwise ops (CIDR to netmask)
30. regex matching (=~) with BASH_REMATCH, used for input validation
31. parameter expansion: ${var%%:*}, ${var##*/}, ${var:+word}, ${var:-word}, ${var:+=value}
32. pipelines, multi-stage (awk | sort | uniq -c | sort -rn | head)
33. PIPESTATUS with temporary pipefail toggling
34. heredocs: quoted (static), unquoted (expanding), and piped into a command's stdin
35. here-strings (<<<)
36. exec redirection through process substitution (exec >> >(tee ...))
37. find -print0 for arbitrary filenames
38. shopt -s nullglob
39. read -rp prompts and read -s passwords
40. eval and dynamic command construction (the flag-bait pattern)
41. sourcing shared files (source)
42. environment variable defaults (BUILD_DIR:-, API_BASE:-)
43. self-elevation (EUID check, exec sudo, SUDO_USER + getent)
44. ssh ControlMaster sockets, printf %q argument quoting, declare -f function shipping
45. curl/wget fallback and retry with escalating backoff honoring Retry-After
46. command -v availability checks
47. logger, and printf '%(%F %T)T' strftime
48. cron entry as an external caller
