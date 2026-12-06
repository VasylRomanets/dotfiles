alias lg="lazygit"

# Adds the generated theme options after the main config, which they override.
# Lazygit stops on a listed file that doesn't exist, so it's only added once a
# theme has been applied.
if [[ -e "${XDG_STATE_HOME:-$HOME/.local/state}/theme/generated/lazygit.yml" ]]; then
  export LG_CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/lazygit/config.yml,${XDG_STATE_HOME:-$HOME/.local/state}/theme/generated/lazygit.yml"
fi
