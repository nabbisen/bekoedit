//! Task 026: a fourth WebView run -- the release walkthrough's phase-1 checks
//! #2, #3, #4 and #8, by machine, on the release binary.
//!
//! `--webview-release-checks <profile-root> <scenario>`: **one process launch
//! per scenario**, because these are launch-time behaviours and one scenario's
//! state must not reach the next. Each scenario seeds its own isolated profile
//! (`seed.rs`), so no native dialog is ever involved.
//!
//! **How "the Start Screen never mounted" is observed from the first render.**
//! A driver injected after first render cannot see a mount that has already
//! come and gone. So the observation is a fact the app records:
//! `StartScreen` calls `webview_smoke::note_start_screen_mounted` in a
//! `use_hook`, which counts mounts in a static, and only in a run that has a
//! `release_checks` launch config. `create_app_state` decides and opens the
//! workspace before the first render (`app.rs`, inside `use_hook`), so a
//! reopen that works never mounts the Start Screen at all.
//!
//! Everything else is read from the same signals the app renders from
//! (`AppState`, the toast list), plus a DOM snapshot for what is on screen.
//! Assertions are pure functions (`launch.rs`, `bytes.rs`) that name the
//! scenario, the check and what they saw; none of them is a timeout.

use std::sync::atomic::{AtomicU8, Ordering};

use dioxus::desktop::DesktopContext;
use dioxus::prelude::*;

use bekoedit_core::AppState;

use bekoedit_ui_contract::EditorMode;

use crate::components::toast::Toast;
use crate::i18n::Lang;
use crate::source_sync::SourceSyncState;

mod a11y_tree;
mod bytes;
mod ctrl_b_toggles_explorer;
mod dom;
mod empty_heading_survives;
mod focus_trace;
mod form_field_commits_before_mode_switch;
mod form_trace;
mod form_undo_redo;
mod keyboard_mode_switch_commits_pending_field;
mod launch;
mod link_clicks;
mod link_judge;
mod link_layer_two;
mod mode_switch;
mod paste_conversion;
mod paste_probe;
mod paste_report;
mod save;
mod save_pending_field;
mod seed;
mod table_column_operations;
mod table_keyboard_and_tidy;
mod table_row_insert_and_delete;
mod toolbar_probe;
#[cfg(test)]
pub(crate) use a11y_tree::A11Y_NOTE;
pub(super) use focus_trace::{FocusTraceLog, record_focus_trace};
pub(super) use form_trace::record_form_trace;
pub(super) use seed::prepare;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReleaseScenario {
    ReopenUsable,
    ReopenMissing,
    ReopenDisabled,
    SavePreservesBytes,
    /// Task 027: the same edit-and-save over a uniform-CRLF file (Rule 1).
    SavePreservesCrlfBytes,
    /// Task 027: open a CRLF file in Text Mode, make no edit, switch to
    /// Preview, wait past autosave: the bytes must not change.
    ModeSwitchPreservesBytes,
    /// Task 033: only `http(s):` and `mailto:` links ever reach an OS opener,
    /// on the release binary, with a stub opener.
    LinkClicksReachOnlyTheBrowser,
    /// RFC-046 slice 2, part A: what the WebView does with a real paste. Reports;
    /// asserts no product behaviour.
    PasteProbe,
    /// RFC-046 slice 2, part B §3.6: the paste handler end to end -- a real
    /// Ctrl+V converts and saves, a real Ctrl+Shift+V pastes plain.
    PasteConversion,
    /// Task 047 Part A, task 048 D1+D2: a Form Mode toolbar click commits
    /// the field's pending (typed, never-blurred) text, then applies the
    /// toggle, as one patch.
    ToolbarProbe,
    /// Task 048 D1 (§2.1/§2.4), isolated from the toolbar: with no toolbar
    /// click at all, a real Ctrl+S alone commits a Form Mode field's
    /// pending text.
    SavePendingField,
    /// Task 048 D1 (§2.4), via the other command path: a mode switch
    /// (claiming editor focus, `source_sync::focus`'s async arming) also
    /// commits a Form Mode field's pending text first.
    FormFieldCommitsBeforeModeSwitch,
    /// Task 050 §2.2: the same commit, via a **keyboard** mode switch
    /// (Ctrl+1) with the field still focused and never clicked away from
    /// -- `save_pending_field`'s own keyboard path, for a mode switch
    /// instead of Ctrl+S, the gap the task 049 review named.
    KeyboardModeSwitchCommitsPendingField,
    /// Task 054 §2.3/§2.4: Ctrl+B, with focus in the editor, toggles the
    /// workspace explorer -- the shortcut `shortcuts.js` has sent since
    /// RFC-020, but that no Rust code ever acted on until this task.
    CtrlBTogglesExplorer,
    /// RFC-048 slice 3 §2.4: insert a table row through the real grid
    /// UI (a trusted click on the row's actions button, then the menu),
    /// type into it, save, then delete it through the menu and save
    /// again -- the original bytes must come back exactly.
    TableRowInsertAndDelete,
    /// RFC-048 slice 4 §2.3: the column grid's own menu, end to end.
    TableColumnOperations,
    /// RFC-048 slice 5 §2.5: the grid's keyboard and Tidy, end to end.
    TableKeyboardAndTidy,
    /// Task 064: an empty heading (`# `) never crashes the index, on the
    /// Text Mode sync, the open and the Form Mode clear.
    EmptyHeadingSurvives,
    /// RFC-049 slice 2: Form Mode's Undo and Redo, by real keys and a real
    /// click, end to end.
    FormUndoRedo,
    /// RFC-050 slice 1, level 3: the app's side of the accessibility-tree
    /// observer. Needs the observer; not in the scenario loop.
    A11yTree,
}

impl ReleaseScenario {
    pub const fn name(self) -> &'static str {
        match self {
            Self::ReopenUsable => "reopen_usable",
            Self::ReopenMissing => "reopen_missing",
            Self::ReopenDisabled => "reopen_disabled",
            Self::SavePreservesBytes => "save_preserves_bytes",
            Self::SavePreservesCrlfBytes => "save_preserves_crlf_bytes",
            Self::ModeSwitchPreservesBytes => "mode_switch_preserves_bytes",
            Self::LinkClicksReachOnlyTheBrowser => link_judge::NAME,
            Self::PasteProbe => paste_probe::NAME,
            Self::PasteConversion => paste_conversion::NAME,
            Self::ToolbarProbe => toolbar_probe::NAME,
            Self::SavePendingField => save_pending_field::NAME,
            Self::FormFieldCommitsBeforeModeSwitch => form_field_commits_before_mode_switch::NAME,
            Self::KeyboardModeSwitchCommitsPendingField => {
                keyboard_mode_switch_commits_pending_field::NAME
            }
            Self::CtrlBTogglesExplorer => ctrl_b_toggles_explorer::NAME,
            Self::TableRowInsertAndDelete => table_row_insert_and_delete::NAME,
            Self::TableColumnOperations => table_column_operations::NAME,
            Self::TableKeyboardAndTidy => table_keyboard_and_tidy::NAME,
            Self::EmptyHeadingSurvives => empty_heading_survives::NAME,
            Self::FormUndoRedo => form_undo_redo::NAME,
            Self::A11yTree => a11y_tree::NAME,
        }
    }

    pub fn parse(name: &str) -> Result<Self, String> {
        [
            Self::ReopenUsable,
            Self::ReopenMissing,
            Self::ReopenDisabled,
            Self::SavePreservesBytes,
            Self::SavePreservesCrlfBytes,
            Self::ModeSwitchPreservesBytes,
            Self::LinkClicksReachOnlyTheBrowser,
            Self::PasteProbe,
            Self::PasteConversion,
            Self::ToolbarProbe,
            Self::SavePendingField,
            Self::FormFieldCommitsBeforeModeSwitch,
            Self::KeyboardModeSwitchCommitsPendingField,
            Self::CtrlBTogglesExplorer,
            Self::TableRowInsertAndDelete,
            Self::TableColumnOperations,
            Self::TableKeyboardAndTidy,
            Self::EmptyHeadingSurvives,
            Self::FormUndoRedo,
            Self::A11yTree,
        ]
        .into_iter()
        .find(|scenario| scenario.name() == name)
        .ok_or_else(|| {
            format!(
                "unknown release-checks scenario {name:?}; expected reopen_usable, \
                 reopen_missing, reopen_disabled, save_preserves_bytes, \
                 save_preserves_crlf_bytes, mode_switch_preserves_bytes link_clicks_reach_only_the_browser, \
                 paste_probe, paste_conversion, toolbar_probe, save_pending_field, \
                 form_field_commits_before_mode_switch, \
                 keyboard_mode_switch_commits_pending_field, ctrl_b_toggles_explorer or \
                 table_row_insert_and_delete, table_column_operations or \
                 table_keyboard_and_tidy, empty_heading_survives, form_undo_redo or a11y_tree"
            )
        })
    }
}

/// What a scenario's seed put on disk, so the assertions know what to expect.
#[derive(Debug, Clone)]
pub struct Expectation {
    pub workspace: std::path::PathBuf,
    pub display_name: String,
    /// `reopen_missing`: the older, still-usable recent entry that must NOT
    /// be opened in place of the missing one.
    pub older_workspace: Option<std::path::PathBuf>,
    /// `save_preserves_bytes`: the seeded file and its exact original bytes.
    pub file: Option<std::path::PathBuf>,
    pub original: Vec<u8>,
    /// `link_clicks_reach_only_the_browser`: the opener stub's log, whose path
    /// CI passes in `BEKOEDIT_LINK_OPENER_LOG`.
    pub opener_log: Option<std::path::PathBuf>,
}

#[derive(Debug)]
pub struct ReleaseChecksTerminal {
    state: AtomicU8,
    pub scenario: ReleaseScenario,
    pub expectation: Expectation,
}

impl ReleaseChecksTerminal {
    pub(super) fn new(scenario: ReleaseScenario, expectation: Expectation) -> Self {
        Self {
            state: AtomicU8::new(0),
            scenario,
            expectation,
        }
    }

    fn accept(&self) -> Result<(), String> {
        self.state
            .compare_exchange(0, 1, Ordering::SeqCst, Ordering::SeqCst)
            .map_err(|_| "release-checks result was already recorded".to_string())?;
        Ok(())
    }

    pub(super) fn succeeded(&self) -> bool {
        self.state.load(Ordering::SeqCst) == 1
    }
}

#[component]
pub fn WebViewReleaseChecksDriver() -> Element {
    let desktop: DesktopContext = consume_context();
    let state = use_context::<Signal<AppState>>();
    let toasts = use_context::<Signal<Vec<Toast>>>();
    let lang = use_context::<Signal<Lang>>();
    let mode = use_context::<Signal<EditorMode>>();
    let source_sync = use_context::<Signal<SourceSyncState>>();
    let terminal = super::launch_config()
        .release_checks
        .clone()
        .expect("release-checks driver requires terminal state");
    use_future(move || {
        let terminal = terminal.clone();
        let desktop = desktop.clone();
        async move {
            let name = terminal.scenario.name();
            println!("bekoedit task 026 release-checks run: {name}");
            let lang = *lang.peek();
            let outcome = match terminal.scenario {
                ReleaseScenario::SavePreservesBytes | ReleaseScenario::SavePreservesCrlfBytes => {
                    save::run(&terminal, &desktop, state).await
                }
                ReleaseScenario::ModeSwitchPreservesBytes => {
                    mode_switch::run(&terminal, &desktop, state).await
                }
                ReleaseScenario::LinkClicksReachOnlyTheBrowser => {
                    link_clicks::run(&terminal, &desktop, toasts, lang).await
                }
                ReleaseScenario::PasteProbe => paste_probe::run(&terminal, &desktop).await,
                ReleaseScenario::PasteConversion => {
                    paste_conversion::run(&terminal, &desktop).await
                }
                ReleaseScenario::ToolbarProbe => toolbar_probe::run(&terminal, &desktop).await,
                ReleaseScenario::SavePendingField => {
                    save_pending_field::run(&terminal, &desktop).await
                }
                ReleaseScenario::FormFieldCommitsBeforeModeSwitch => {
                    form_field_commits_before_mode_switch::run(&terminal, &desktop).await
                }
                ReleaseScenario::KeyboardModeSwitchCommitsPendingField => {
                    keyboard_mode_switch_commits_pending_field::run(&terminal, &desktop).await
                }
                ReleaseScenario::CtrlBTogglesExplorer => {
                    ctrl_b_toggles_explorer::run(&terminal, &desktop).await
                }
                ReleaseScenario::TableRowInsertAndDelete => {
                    table_row_insert_and_delete::run(&terminal, &desktop).await
                }
                ReleaseScenario::TableColumnOperations => {
                    table_column_operations::run(&terminal, &desktop).await
                }
                ReleaseScenario::TableKeyboardAndTidy => {
                    table_keyboard_and_tidy::run(&terminal, &desktop).await
                }
                ReleaseScenario::EmptyHeadingSurvives => {
                    empty_heading_survives::run(&terminal, &desktop).await
                }
                ReleaseScenario::FormUndoRedo => form_undo_redo::run(&terminal, &desktop).await,
                ReleaseScenario::A11yTree => {
                    a11y_tree::run(&terminal, state, mode, source_sync, toasts).await
                }
                _ => launch::run(&terminal, state, toasts, lang).await,
            };
            // Task 052 §2.3: the focus-claim path's own trace, on every
            // run, before the verdict line -- `keyboard_mode_switch_commits_pending_field`'s
            // own first failure was a plain timeout, with nothing to say
            // which step of claim/arm/consume it was.
            focus_trace::print_final_trace();
            // Task 056 §2.2: a refused Form edit's own trace, same
            // reasoning -- `table_row_insert_and_delete`'s own first
            // failure was a real click with no visible effect, with
            // nothing to say whether an edit was even attempted.
            form_trace::print_final_trace();
            match outcome.and_then(|checks| terminal.accept().map(|()| checks)) {
                Ok(checks) => {
                    for check in &checks {
                        println!("  ✓ {name}: {check}");
                    }
                    println!("bekoedit task 026 release-checks run PASSED: {name}");
                }
                Err(error) => {
                    eprintln!("bekoedit task 026 release-checks run FAILED: {error}");
                }
            }
            desktop.close();
        }
    });
    rsx! {}
}

#[cfg(test)]
mod layer_two_tests;
#[cfg(test)]
mod link_tests;
#[cfg(test)]
mod paste_report_tests;
#[cfg(test)]
mod tests;
