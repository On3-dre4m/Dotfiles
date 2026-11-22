#!/usr/bin/env bash
dir=~/Pictures/Test
base=$(date +%G_W%V)        # e.g. 2026_W45
file="$dir/$base.png"
i=1

# first shot of the week: 2026_W45.png, then 2026_W45-1.png, -2.png, ...
while [[ -e $file ]]; do
    file="$dir/$base-$i.png"
    ((i++))
done

exec grimshot savecopy area "$file"
