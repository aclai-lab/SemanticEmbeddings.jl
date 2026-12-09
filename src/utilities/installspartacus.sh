#!/bin/bash
# Installs Spartacus 1.1.3 in the folder given as argument (from the root of the project:
# bash src/utilities/installspartacus.sh src/utilities/); building it needs MLton
cd "$1" || exit 1
curl https://www.ps.uni-saarland.de/spartacus/spartacus-1.1.3.tar.bz2 -o spartacus-1.1.3.tar.bz2
tar -x -f spartacus-1.1.3.tar.bz2
cd spartacus || exit 1
make spartacus
