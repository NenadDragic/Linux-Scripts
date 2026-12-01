#!/bin/bash
# Version:      1.0
# Date:         2026-09-14
# Test Run:
# Developper:   Nenad(a)dragic(.)com

# Create the folders
mkdir -p ORG MOV MP4 CR2 HEIC

# Big letters in extension
# rename 'y/a-z/A-Z/' *

# # Convert HEIC files to JPEG and rename them
# for f in *.HEIC; do
#     heif-convert -q 100 "$f" "${f%.HEIC}.JPG"
# done

# Big letters in extension
# rename 'y/a-z/A-Z/' *

# Move files to the corresponding folders
mv -n -t MOV ./*.MOV
mv -n -t MP4 ./*.MP4
mv -n -t CR2 ./*.CR2
mv -n -t HEIC ./*.HEIC

# Copy JPEG files to ORG
cp -n -t ORG ./*.JPG ./*.JPEG

# Delete empty directories
find . -type d -empty -delete

echo All tasks completed.
