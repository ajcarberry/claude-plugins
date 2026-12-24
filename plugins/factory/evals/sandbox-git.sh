# Sourced by the scaffolds whose agent runs the gate, which needs git. On macOS the eval sandbox hides the git binaries,
# so a PATH lookup finds only Apple's launcher, which cannot run there: the gate would see no branch and no commit, and
# the run would say nothing about it. Called by its full path git does run, so a script in the home of the run does that.
eval "own_home=~$(id -un)"
# By hand HOME is a real home, which is left alone.
if [ "$(uname)" = Darwin ] && [ "$HOME" != "$own_home" ]; then
  mkdir -p "$HOME/bin"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$(xcrun -f git 2>/dev/null || command -v git)" > "$HOME/bin/git"
  chmod +x "$HOME/bin/git"
  # zsh, the shell on macOS, reads this one in every shell. A run with another shell needs the script on its PATH.
  echo 'export PATH="$HOME/bin:$PATH"' > "$HOME/.zshenv"
fi
