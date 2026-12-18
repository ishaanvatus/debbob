#!/bin/sh

if [ -f "$HOME/.cargo/env" ]; then
    . "$HOME/.cargo/env"
fi
if [ -f "$HOME/.bashrc.d/user/git-completion.bash" ]; then
    . "$HOME/.bashrc.d/user/git-completion.bash"
fi
if [ -f "$HOME/.bashrc.d/user/lf.bash" ]; then
    . "$HOME/.bashrc.d/user/lf.bash"
fi
