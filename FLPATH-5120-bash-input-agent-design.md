# FLPATH-5120 — Bash Input Agent: Design

## Goal

Migrate repositories of standalone Bash automation scripts to Ansible roles, using the existing converter architecture. Bash becomes a new source technology alongside Chef, Puppet, PowerShell, and Salt: the init and analyze phases learn to read Bash, the export phase gains Bash conversion rules, and the migrate pipeline is reused unchanged.

## How Bash fits the existing architecture

The converter runs three phases. Bash plugs into each:

| Phase | What exists today | What changes for Bash |
|---|---|---|
| init | `list_directory_tree()` walks the repo; an LLM agent explores it and writes `migration-plan.md` listing modules | Module definition rules for Bash: a **flow** is a module (see below) |
| analyze | `TechnologyRegistry` dispatches to a technology subagent that writes `migration-plan-<module>.md` | New `BashSubagent` with script analysis services |
| migrate | `ToAnsibleSubagent` converts the module plan to a role; one shared pipeline for all technologies | No code change; new `write_from_bash.md` prompt include with Bash conversion rules |

New code pieces:

- `Technology.BASH` in `src/types/technology.py`, registered in `TechnologyRegistry.register_defaults()` (analyzer = `BashSubagent`; exporter = the shared `ToAnsibleSubagent`)
- `src/inputs/bash/` — subagent, services, models, state
- Prompts following the naming convention: `bash_script_analysis_system.j2` / `bash_script_analysis_task.j2`, report-writer prompts
- `prompts/write_from_bash.md`, included from `export_ansible_write_system.j2` under `{% if source_technology == 'Bash' %}`

## Reading and classifying the source repo

Init reads every file in the source repository. Each file is classified by **how it is used**, not by its name or extension:

- **Root script** — an entry point: nothing calls it, or it is referenced from outside the code (cron entry, README/runbook)
- **Sourced file** — included by another script via `source` or `.`. A sourced file that only sets variables is a variables file; a sourced file with code is a library. Any file can serve as a variables file — what makes it one is the fact that it is sourced, not its name or extension
- **Data or config file** — read (not sourced) by a script; becomes a static file in the role's `files/`
- **Credential file** — a sourced file whose content contains secrets

## What is a module: flows from the call graph

Bash repos have no declared structure, so init reconstructs it:

- **Edges**: one script references another via `source`/`.`, direct invocation (`./x.sh`, `bash x.sh`, `$SCRIPT_DIR/...`). Literal and dynamic references are both detected by the LLM explorer.
- **Roots**: scripts that nothing calls, plus scripts referenced from outside the code — cron entries, README/runbook mentions.
- **A flow** = a root script plus everything it transitively calls or sources. **One flow = one module = one Ansible role.**
- The root script's logic becomes `tasks/main.yml`. Sourced files are **inlined**: variable assignments become role variables, code becomes tasks inserted at the position where the `source` line sat.
- A script shared by several flows becomes **its own role**, referenced by the flow roles through role dependencies (`meta/main.yml`) or `include_role`. It is never run standalone.
- A cron entry belongs to the flow it triggers: the role contains both the script's conversion and the cron task that schedules it.
- Scripts that nothing calls and nothing references are listed in the migration plan as not converted.
- The analyze phase already loops over modules — cookbooks for Chef, modules for Puppet; for Bash it loops over root scripts/flows, producing one `migration-plan-<flow>.md` per flow.

## The example repository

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

### Bash features covered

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

## What the analysis extracts

A new `ScriptExecutionAnalysis` model (Pydantic, via `invoke_structured()`), produced per script by the analysis services. Its core is an **execution tree**: the script's execution represented as a tree of nodes, so the discovered structure is captured in the migration plan instead of being flattened away. Node types:

- **Command node** — one bash command, with its verdict (see next section) and reason
- **Conditional node** — `if`/`case` condition and one subtree per branch
- **Loop node** — `for`/`while` iteration and the body subtree
- **Function definition node** — the function body subtree
- **Script-call/source node** — a reference to another script; the callee's tree appears as a subtree at the position where it is invoked

Around the tree:

- **Variables**: name, value, how it is set (literal, environment, script argument). Script arguments (`$1`, `$2`) become role parameters declared in `meta/argument_specs.yml` with defaults in `defaults/main.yml`; other variables become `defaults/main.yml` entries
- **Existing guards**: `|| true`, `grep -q ... &&`, `-p` flags, `set -euo pipefail`, `trap` — recorded on the command nodes they wrap; they are not converted, they are signals about idempotency and error handling that inform the resulting tasks
- **External touchpoints**: files and directories referenced, services touched, other scripts invoked, cron entries

The split of work between phases: **init** produces the call graph only — which script calls or sources which, the roots, and the flows — enough to list modules in the high-level migration plan. **Analyze** produces the execution trees: per flow, the BashSubagent services build the tree of every script in the flow. This mirrors what the Puppet and Chef analyses already produce (nested execution-order items), so the export phase receives structure, not a flat command list.

## The conversion verdict

Every bash line becomes exactly one of three things. The instruction to the LLM is: *write what an experienced Ansible author would have written for the same purpose; if you cannot, embed it; if even embedding is risky, flag it.*

1. **Converted — a task.** The line expresses an end state an Ansible module can check and enforce: `mkdir -p` → `ansible.builtin.file`, `apt-get install` → `ansible.builtin.package`, `systemctl enable --now` → `ansible.builtin.systemd`, `chmod` → `ansible.builtin.file` with `mode`.
2. **Converted — structure or attributes of other tasks.** The line has no task of its own but translates into Ansible form:
   - `cd /opt/app` → `chdir:` on every task that follows
   - `export VAR=x` → the variable is set on a `block` with `environment:` covering all tasks from that point on (matching bash semantics: everything after the export sees it)
   - a variable that must persist on the machine for other programs (e.g. `/etc/profile.d/` setups) → a template file copied to `/etc/profile.d/`, because a role variable ends when the run ends
   - `if` → `when:`, `for`/`while` → `loop:`, variable assignment → a variable consumed by later tasks
   - `set -euo pipefail` → disappears; "stop on first error" is Ansible's native behavior
   - `$?` checks → `failed_when:` / `register` + `when:`
   - `trap cleanup EXIT` → `block`/`rescue`
   - heredoc writing a file (`cat > path <<EOF`) → `ansible.builtin.copy` with `content:`, or `template` when it interpolates variables
   - `sudo cmd` → `become: true`; `sudo -u postgres cmd` → `become_user: postgres`
   - OS detection via `/etc/os-release` → dropped; use `ansible_distribution` facts, with per-OS values in `vars/` files (the existing Hiera pattern)
   - `curl`/`wget`, `tar`, `git clone` → `get_url`, `unarchive`, `git`
3. **Embedded — stays as Bash.** The fragment is kept and run through `ansible.builtin.script` or a `shell` task with an idempotency guard (`changed_when`/`creates`). This is the home for procedures Ansible cannot express:
   - pipelines over big or streaming data (`pg_dump | gzip > file`) — pipelines over small data (config lines, statuses) are broken into single commands chained with `register`
   - `mktemp`, `flock`, PID files, retry loops with timing, interactive `read`, `eval`, dynamic command construction, load-bearing parameter expansions, lines that `ssh` to other hosts

**Flagged** is the outcome for lines that can be neither converted nor embedded safely. Flagged lines go into a problems list in the migration plan, and the generated role carries a comment block at that position saying the component needs manual attention.

## Kept scripts and cron installation

Kept scripts are deployed, not converted:

- The script file is copied verbatim into the role's `files/` directory (checklist item, category `files`) and deployed with an `ansible.builtin.copy` task
- A script run by cron that is kept as Bash becomes exactly two plan items: copy the file, and one `ansible.builtin.cron` task (name, schedule, command pointing at the deployed path). When the cron entry runs a flow that was fully converted, the entry schedules the flow's run playbook. System-wide installs use a file in `/etc/cron.d` via `copy` or `ansible.builtin.cron` with `cron_file`

All plan items are concrete operations (`category`, `source_path`, `target_path`) — the same checklist format the export pipeline already consumes.

## Secrets

Hardcoded secrets and sourced files containing credentials flow into the existing credential mechanism (the same path used for Chef vaults and Conjur: extracted as AAP credential variables). Secrets never land in `defaults/main.yml` or generated role files.

## Prompts

- **Naming and shape**: bash prompts follow the repo convention `{pipeline}_{phase}_{role}.j2` — `bash_script_analysis_system.j2` (persona, verdict rules, execution-tree schema) and `bash_script_analysis_task.j2` (the concrete script and its flow context). Script content is embedded via `DocumentFile.to_document()`, all dynamic data arrives as Jinja2 variables, and literal Ansible/Jinja examples are wrapped in `{% raw %}`.
- **The verdict instruction lives in the analysis system prompt**: "write what an experienced Ansible author would have written for the same purpose; embed what you cannot express as a task; flag what is risky" — that is where the LLM makes per-command decisions.
- **Command-to-module mappings live on the export side**: the shared export prompt already carries the mapping table (`mkdir` → `ansible.builtin.file`, `systemctl` → `ansible.builtin.systemd`, `curl` → `get_url`, ...) and already names bash as a source of raw commands. `write_from_bash.md` adds only the bash-specific structure rules: `chdir:`, the `environment:` block, sourcing/inlining, heredocs, `become:`.
- **Organizational rules flow through the existing rules mechanism**: `rules/*.md` files are read by `RuleGenerationAgent` in init, which generates `INPUT-AGENTS.md`/`EXPORT-AGENTS.md` filtered by source technology; `RulesMiddleware` injects them into every agent. Bash-specific organizational migration rules can be added under `rules/` with no code change.
- **The analysis task prompt receives the call-graph context** as template variables: which flow the script belongs to, its position in it, and which files are shared — so the LLM knows when it is analyzing a library versus a root script.
