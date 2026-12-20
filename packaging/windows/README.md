# Windows packaging

The Release Please workflow builds `cargo-cleanup-<version>-windows-setup.exe` from `cargo-cleanup.iss` for each release and attaches it to the GitHub release. The Inno Setup installer is per user (no admin), installs the script and example config into `%LOCALAPPDATA%\cargo-cleanup`, and runs `installer-actions.ps1` to register the same daily `CargoBuildPrune` scheduled task as `windows\install.ps1` (script in the installed folder, default repo roots `~\git`, daily at 04:00). It also copies the example config to `~\.cargo\config.toml` when that file does not exist yet, and removes an old standalone `~\.cargo\cargo-build-prune.ps1`. Uninstall stops and unregisters the task, and leaves the user's `~\.cargo\config.toml` in place.

CI (`ci.yml`) and the release workflow run `verify-installer.ps1`: it silently installs the installer on the Windows runner, checks installed files, Apps & features metadata, the daily task and config handling, reinstalls over the existing install, then silently uninstalls and checks cleanup and preservation of `~/.cargo/config.toml`.

Users who need custom repo roots can edit the task action or use `windows\install.ps1 -RepoRoots ...` as before.

Release-please creates the release as a draft (`draft` and `force-tag-creation` in `release-please-config.json`), then the workflow uploads the installer and publishes it, so immutable releases do not reject later asset uploads.

The winget manifest (`WentTheFox.CargoCleanup`) is updated by the `winget` job after the release assets are published. It needs the `WINGET_TOKEN` secret: a classic PAT with the `public_repo` scope (wingetcreate does not support fine-grained tokens). Without it the job logs a notice and skips; the release is unaffected.
