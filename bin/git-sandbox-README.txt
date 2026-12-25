
WHAT IT IS
  A "side-car" git repository sharing the work tree of an official one:

    /path/proj/.git            official repo: history, index, refs untouched
    /path/proj__git-sandbox/   sandbox repo: own history, index, refs
    /path/proj/                work tree, SHARED by both

  It finds the nearest .git directory upwards from the cwd, then runs git with
  GIT_DIR=<proj>__git-sandbox and GIT_WORK_TREE=<proj>.

  It serves two purposes:
    1. Recon: snapshot files, then see exactly what changed since, including
       files the official repo ignores or doesn't track.
    2. Practical experiments: edit, build, break and commit freely without
       disturbing the official history and index.

  Modifying the work tree for exploration is FINE and expected. What must stay
  undisturbed is the official repo's history and index. So don't run plain
  git add/commit/stash/reset/checkout etc. as part of an experiment; use
  git-sandbox.sh instead.

MODUS OPERANDI (differences from git)
  - Only files you explicitly add are known. Untracked files are not reported
    by plain status/diff, so output stays limited to what you chose to track.
  - Plain add/status/diff act on MODIFIED known files, across the whole tree,
    even from a subdirectory. DELETED files are silently skipped.
  - Commit messages are optional and no editor opens. Every commit also runs
    git repack -da and git prune.
  - The sandbox may already hold the user's own history. Look before adding.

SETUP
  Without a sandbox, the first command of any kind (even status) creates
  <proj>__git-sandbox next to the project. It asks for "yes" only when stdin is
  a terminal; otherwise, as in agent sessions, it is created without asking.

COMMANDS
  (none)               help + status of modified files; exits 1, not a failure
  ls                   known files (from a subdirectory: only those below it)
  status               modified/staged known files
  status . | ..        same, limited to that directory
  diff                 unstaged changes in modified known files
  diff -w | --cached   ignore whitespace | staged changes
  diff . | ..          limited to that directory
  add                  stage modified known files (never new or deleted ones)
  add -u | add -A      same as plain add, unlike in git
  add <path>...        start tracking files/directories
  add -f <path>...     same, for files matched by .gitignore
  commit               commit with an empty message
  commit -m "msg"      commit with a message

  Passed to git as-is:
    log show ls-files checkout mv rm repack prune fsck reset restore
    status/diff with other arguments (e.g. diff --stat, diff HEAD~1 -- file)
    As plain git, these do show deletions; status -s also shows untracked.

  Anything else (grep, blame, stash, branch...) is rejected: use exec.

EXEC (escape hatch)
  Runs ANY command, not just git subcommands, with the sandbox's GIT_DIR and
  GIT_WORK_TREE exported. Write "git" explicitly:

    git-sandbox.sh exec git grep -n PATTERN
    git-sandbox.sh exec git blame FILE
    git-sandbox.sh exec git log -p --follow -- FILE

  It has no guard rails.

TYPICAL RECON SESSION
  cd /path/proj
  ls -d ../proj__git-sandbox            # from the project root: exists?
  git-sandbox.sh ls                     # what is tracked
  git-sandbox.sh log --oneline --stat   # what was recorded, and when
  git-sandbox.sh status -s              # changes, deletions, untracked files
  git-sandbox.sh diff                   # content changes since last add

EXPERIMENT WORKFLOW
  git status --short                    # official repo: any uncommitted work?
  git-sandbox.sh status -s              # sandbox: any pending changes?
  git-sandbox.sh add src Makefile       # everything you are going to touch
  git-sandbox.sh commit -m "baseline"   # includes the user's uncommitted work
  ... edit, build, run ...
  git-sandbox.sh status -s              # what changed, deletions included
  git-sandbox.sh diff                   # how
  git-sandbox.sh add
  git-sandbox.sh commit -m "try X"      # optional: checkpoint each attempt

  To undo, go back to the baseline commit for the files you touched:
  git-sandbox.sh log --oneline
  git-sandbox.sh checkout <baseline> -- src Makefile

  This restores modified and deleted files. Files created since the baseline
  stay; remove your own by hand. When done, either undo or tell the user which
  changes were left in the work tree.

CAUTIONS
  - The work tree is shared, so edits are real and show up in the official
    git status. Only files committed to the sandbox can be recovered from it:
    take the baseline BEFORE modifying anything.
  - checkout, restore, rm, mv, reset --hard and exec git stash are fine in an
    experiment, but overwrite or delete real files. Be sure whatever they
    discard is in the baseline. "rm --cached <file>" untracks without deleting.
  - Avoid exec git clean: files unknown to the sandbox count as untracked, even
    if the official repo tracks them, so it can delete most of the project.
  - An empty plain status/diff does not prove nothing changed: deletions are
    hidden. Confirm with status -s.
  - add -f can record secrets (.env, keys) in the sandbox history.
  - Requires a .git DIRECTORY. In linked worktrees and submodules .git is a
    file, so it is skipped and an enclosing repo may be picked up instead.
    Outside any repo: "error: couldn't find GIT_DIR".
  - Reading the official repo with plain git (log, show, diff, blame) is fine.
