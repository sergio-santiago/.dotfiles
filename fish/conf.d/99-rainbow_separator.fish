# ~/.config/fish/conf.d/99-rainbow_separator.fish
# ==============================================================================
# 🌈 Rainbow Separator
# ------------------------------------------------------------------------------
# Purpose:
#   - Print a full-width horizontal separator line after each executed command,
#     in the prompt's colors at half intensity, so it divides without competing
#     with the output.
#
# Load scope:
#   - Interactive shells only (post-command hook).
#
# Trigger:
#   - Uses the `fish_postexec` event (fires automatically after any command).
#
# Cost:
#   - Builtins only. The line is built once per terminal width and then printed
#     from memory. It used to go through lolcat, which starts Ruby, and that was
#     a wait after every single command.
# ==============================================================================

status --is-interactive; or exit

# Prompt colors as R,G,B, left to right: blue, green, yellow, orange, aqua, mauve.
# Palette in docs/COLORS.md.
set -g rainbow_separator_stops 104,213,255 68,243,115 255,236,153 255,184,108 127,255,212 204,165,255
set -g rainbow_separator_intensity 0.5

# Fills $rainbow_separator_line with a gradient of the given width
function __rainbow_separator_build --argument-names width
    set -l spans (math (count $rainbow_separator_stops) - 1)
    set -l line ''
    set -l x 0
    while test $x -lt $width
        # Position along the stops: the one behind, the one ahead and how far between
        set -l position (math "$x / max(1, $width - 1) * $spans")
        set -l index (math "min(floor($position), $spans - 1)")
        set -l fraction (math "$position - $index")
        set -l from (string split , $rainbow_separator_stops[(math $index + 1)])
        set -l to (string split , $rainbow_separator_stops[(math $index + 2)])
        set -l rgb
        for k in 1 2 3
            set -a rgb (math "round(($from[$k] + ($to[$k] - $from[$k]) * $fraction) * $rainbow_separator_intensity)")
        end
        set line $line\e"[38;2;$rgb[1];$rgb[2];$rgb[3]m─"
        set x (math $x + 1)
    end
    set -g rainbow_separator_line $line\e'[0m'
    set -g rainbow_separator_width $width
end

function rainbow_separator --on-event fish_postexec
    test "$COLUMNS" -gt 0 2>/dev/null; or return
    test "$COLUMNS" = "$rainbow_separator_width"; or __rainbow_separator_build $COLUMNS
    echo $rainbow_separator_line
end
