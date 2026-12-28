#!/bin/sh
# dilocc0 takes one unit. Reuse the lexer and parser routines verbatim,
# omitting their unit declarations, capabilities and standalone drivers.
set -eu
cd "$(dirname "$0")"
sed '/^entry /,$d' ast.dilo
for file in lexer.dilo parser.dilo; do
    sed -n '/^routine /,$ { /^entry /q; p; }' "$file"
done
sed -n '/^entry /,$p' ast.dilo
