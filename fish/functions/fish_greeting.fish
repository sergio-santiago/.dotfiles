# ~/.config/fish/functions/fish_greeting.fish
# No banner: a new shell opens straight on the prompt. Only the passive reminders
# print here, and each stays silent unless there is something to act on.

function fish_greeting
    # Passive suggestion, printed only when maintenance is overdue. What it costs a
    # login shell is measured, not guaranteed: see the brew_nudge.fish header.
    brew_nudge

    # Same kind of reminder, printed only when ~/.claude/settings.json has stopped
    # being a symlink into this repo. Builtins only, no subprocess.
    claude_settings_nudge
end
