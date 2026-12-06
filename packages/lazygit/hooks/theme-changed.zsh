#!/usr/bin/env zsh

# Reacts to theme (see scripts/sync.zsh): points the file lazygit.zsh adds to
# LG_CONFIG_FILE at the theme's generated lazygit options. A running lazygit
# reloads its config when its terminal regains focus, so it picks them up then.
theme=$1

generated_dir="${XDG_STATE_HOME:-$HOME/.local/state}/theme/generated"
mkdir -p "$generated_dir"
ln -sf "${XDG_CONFIG_HOME:-$HOME/.config}/lazygit/themes/$theme.yml" "$generated_dir/lazygit.yml"
