# ~/.config/fish/functions/fish_greeting.fish
# Compact welcome banner with rainbow colors via lolcat, followed by the passive
# reminders (brew_nudge, claude_settings_nudge).

function fish_greeting
    set banner "
󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽-
    Welcome Sergi󰋙 󱑽-
󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽󱑽-"

    if type -q lolcat
        echo $banner | lolcat -t --seed=22
    else
        set_color brcyan
        echo $banner
        set_color normal
    end

    # Passive suggestion, printed only when maintenance is overdue. What it costs a
    # login shell is measured, not guaranteed: see the brew_nudge.fish header.
    brew_nudge

    # Same kind of reminder, printed only when ~/.claude/settings.json has stopped
    # being a symlink into this repo. Builtins only, no subprocess.
    claude_settings_nudge
end
